import Foundation
import RightHereCore

/// What the setup window does besides reading the state: sets Right Here up, opens the config, forgets folders, looks at the
/// terminal and the Finder extension. Each is `async` and not isolated to an actor, so none holds the window's thread, and each
/// says what went wrong as a `SetupNotice`, in the words of the process or the system where there are some.
public struct SetupActions: Sendable {
    /// What setting Right Here up came to: the report of what it did, and the notice when something failed.
    public struct SetupResult: Sendable, Equatable {
        public var report: SetupReport?
        public var notice: SetupNotice?
    }

    private let facts: any SystemFacts
    let paths: RHPaths
    private let runner: any ProcessRunner
    private let helperPath: String
    private let app: URL?
    private let trialHome: URL?
    private let servicesSettings: (any ServicesSettings)?
    private let lockTimeout: Duration

    /// - Parameters:
    ///   - helperPath: The `rh` that ships in the app: what the runner script and the Quick Actions run.
    ///   - app: The app that has the Finder extension (the one that is running).
    ///   - servicesSettings: Where the Quick Actions are switched on (`SetupRunner`).
    ///   - lockTimeout: How long setup waits for another one that is running (`SetupRunner`).
    public init(facts: any SystemFacts = LiveSystemFacts(), paths: RHPaths? = nil, runner: any ProcessRunner = LiveProcessRunner(), helperPath: String,
                app: URL? = nil, trialHome: URL? = LiveSystemFacts.homeOverride, servicesSettings: (any ServicesSettings)? = nil, lockTimeout: Duration = .seconds(120)) {
        self.facts = facts
        self.paths = paths ?? RHPaths.current(facts: facts)
        self.runner = runner
        self.helperPath = helperPath
        self.app = app
        self.trialHome = trialHome
        self.servicesSettings = servicesSettings
        self.lockTimeout = lockTimeout
    }

    private func setup(lockTimeout: Duration) -> SetupRunner {
        SetupRunner(facts: facts, paths: paths, runner: runner, rhPath: helperPath, app: app, trialHome: trialHome, servicesSettings: servicesSettings, lockTimeout: lockTimeout)
    }

    /// Sets Right Here up, as `rh setup` does: the config file (made from `choices` and what is installed, only when there is none), the
    /// runner script, the command link, the Quick Actions and the Finder extension's registration, then the checks. The same code as the
    /// command line, called here and not spawned. The notice is `nil` when every step worked.
    /// - Parameter progress: Told of each phase before it starts (`SetupRunner.run`).
    public func setUp(_ choices: SetupChoices = SetupChoices(), progress: @Sendable (SetupPhase) async -> Void = { _ in }) async -> SetupResult {
        await run(.setup(choices: choices), progress: progress)
    }

    private func run(_ request: SetupRequest, lockTimeout: Duration? = nil, progress: @Sendable (SetupPhase) async -> Void) async -> SetupResult {
        var request = request
        request.isForTheWindow = true
        let setup = setup(lockTimeout: lockTimeout ?? self.lockTimeout)
        do {
            let report = try await setup.run(request, progress: progress)
            let failure = report.steps.first { $0.outcome == .failed }?.detail
            return SetupResult(report: report, notice: report.ok ? nil : .explained([failure ?? .setupDidNotFinish]))
        } catch {
            // Setup did not start: the lock's sentence, or the system's own wording in the system language.
            return SetupResult(report: nil, notice: .failure(error))
        }
    }

    /// Install or Repair: the same setup without choices, for a Mac that has a config. It makes what is missing and changes what is out of date,
    /// and never makes the config: a config made from what was found, without the choice the first run asks for, is not what the person would
    /// have chosen, and the window that is not sure yet whether there is one (it has not looked) must not make it.
    public func repair(progress: @Sendable (SetupPhase) async -> Void = { _ in }) async -> SetupResult {
        guard existingConfigFile != nil else { return SetupResult(report: nil, notice: .explained([.setupNoConfigYet])) }
        return await run(.repair(), progress: progress)
    }

    /// Writes the Quick Actions again from the config as it is now, and nothing else: what the window does after a change of the person's that makes them differ (an agent
    /// that the default list starts, their own list, the language of their names).
    public func updateQuickActions() async -> SetupResult {
        // Another setup that holds the lock writes them itself; the person's change does not wait for it.
        await run(SetupRequest(pieces: [.services], createsConfig: false), lockTimeout: .zero, progress: { _ in })
    }

    /// Switches on the Quick Actions that a version before 1.5.1 installed: they were never seen in Finder's submenu. It does so once, and only where there are some.
    public func switchOnInstalledQuickActions() async {
        let installer = Installer(home: facts.homeDirectory)
        guard trialHome == nil, let servicesSettings, !installer.installedServices().isEmpty,
              !QuickActionSwitches(installer: installer, settings: servicesSettings).haveBeenSwitchedOn else { return }
        _ = await updateQuickActions()
    }

    /// Opens the config file in the default text editor. A Mac with no config is told to choose first and press Set Up, which makes the file
    /// from the choices; this does not. `nil` when it worked.
    public func openConfig(target: ConfigTarget? = nil) async -> SetupNotice? {
        let loaded = ConfigStore.load(paths: paths)
        guard target != nil || loaded.hasConfig else { return .explained([.setupNoConfigYet]) }
        let file = ConfigService(paths: paths).file(of: target ?? loaded.recoveryTarget)
        guard FileManager.default.fileExists(atPath: file.path) || ConfigProblem.danglingTarget(of: file) != nil else {
            return .explained([.refusalPathNotFound(file.path)])
        }
        do {
            return Self.failure(of: try await runner.run(ProcessStep(executable: "/usr/bin/open", arguments: ["-t", file.path])))
        } catch {
            return .failure(error)
        }
    }

    public func configRecoveryTarget() async -> ConfigTarget {
        ConfigStore.load(paths: paths).recoveryTarget
    }

    /// The config file, or when only the per-machine overlay is there, that: what a config that exists is, for the window (`LoadedConfig.hasConfig`).
    private var existingConfigFile: URL? {
        let loaded = ConfigStore.load(paths: paths)
        guard loaded.hasConfig else { return nil }
        return loaded.localFileExists && !loaded.fileExists ? paths.localConfigFile : paths.configFile
    }

    /// What a change of the config made in the window came to: what it did, so that it can be said and taken back, or why it was refused, or the agents it would make start without
    /// their permission prompts that the person did not agree to (nothing was written; the window asks).
    public struct ConfigEditResult: Sendable, Equatable {
        public var change: ConfigChange?
        public var notice: SetupNotice?
        public var held: [PromptEffects.Entry] = []
        /// The change of the other file, for a change of both made as one.
        public var alongsideChange: ConfigChange?
    }

    /// Changes the config as the person asks in the window (`ConfigService`, as `rh config` does): in the file that decides `key` on this Mac, in the smallest way, with the
    /// text before it kept for undo. A change the config would refuse (a text that does not read, a setting it does not have) is said, and the file is left as it was.
    /// - Parameter anchor: What the file that decides `key` is also the one that holds, for a key of a table that another key makes (`ConfigService.owner(of:anchor:)`).
    /// - Parameter target: The file to change, when it is not the one a setting decides: an entry of a list (a preset) is in the file that holds it, and the same place in the other file is another entry.
    /// - Parameter agreed: The agents the person agreed would start without their permission prompts: a change that would make others do so is not made, and comes back in `held`
    ///   (`ConfigService.apply(startingWithoutAsking:)`). Every change of the window passes it, so that the question and the change are made against the same files.
    public func editConfig(_ operations: [ConfigOperation], deciding key: String, anchor: String? = nil, target: ConfigTarget? = nil,
                           startingWithoutAsking agreed: [PromptEffects.Entry] = []) async -> ConfigEditResult {
        let service = ConfigService(paths: paths)
        do {
            return ConfigEditResult(change: try service.apply(operations, target: target ?? service.owner(of: key, anchor: anchor), actor: .window, startingWithoutAsking: agreed), notice: nil)
        } catch ConfigDocument.EditError.changedMeanwhile {
            return ConfigEditResult(change: nil, notice: .listChanged)
        } catch {
            return Self.result(of: error)
        }
    }

    /// A change of both files made as one (`ConfigService.apply(shared:local:actor:)`): `operations` in the file of `target`, `alongside` in the other. The result's `change` is the change of
    /// `target`'s file and `alongsideChange` the other's.
    public func editConfig(_ operations: [ConfigOperation], in target: ConfigTarget, alongside: [ConfigOperation], startingWithoutAsking agreed: [PromptEffects.Entry] = []) async -> ConfigEditResult {
        let service = ConfigService(paths: paths)
        do {
            let both = try service.apply(shared: target == .shared ? operations : alongside, local: target == .local ? operations : alongside, actor: .window, startingWithoutAsking: agreed)
            let (mine, other) = target == .shared ? (both.shared, both.local) : (both.local, both.shared)
            return ConfigEditResult(change: mine ?? other, notice: nil, alongsideChange: mine == nil ? nil : other)
        } catch ConfigDocument.EditError.changedMeanwhile {
            return ConfigEditResult(change: nil, notice: .listChanged)
        } catch {
            return Self.result(of: error)
        }
    }

    /// A refusal as the window takes it: the agents that would start without asking are asked about, anything else is said.
    static func result(of error: any Error) -> ConfigEditResult {
        if case ConfigService.Failure.wouldStartWithoutAsking(let agents) = error { return ConfigEditResult(change: nil, notice: nil, held: agents) }
        return ConfigEditResult(change: nil, notice: .failure(error))
    }

    /// The ids that the files have for the entries of a list of tables (`ConfigService.entryIDsInUse`): a new entry takes none of them.
    public func entryIDsInUse(of table: String) async -> Set<String> {
        ConfigService(paths: paths).entryIDsInUse(of: table)
    }

    public func presetIDsInUse() async -> Set<String> {
        ConfigService(paths: paths).presetIDsInUse()
    }

    /// The file that decides `key` on this Mac (`ConfigService.owner(of:anchor:)`).
    public func owner(of key: String, anchor: String? = nil) async -> ConfigTarget {
        ConfigService(paths: paths).owner(of: key, anchor: anchor)
    }

    /// The ids of the agents that a file of the config mentions, which a new agent does not take (`ConfigService.agentIDsInUse`).
    public func agentIDsInUse() async -> Set<String> {
        ConfigService(paths: paths).agentIDsInUse()
    }

    /// The ids of the three kinds that `disabled` names, which a new app, template or agent takes none of (`ConfigService.disableableIDsInUse`).
    public func disableableIDsInUse() async -> Set<String> {
        ConfigService(paths: paths).disableableIDsInUse()
    }

    /// The apps the files offer by bundle identifier (`ConfigService.appsAvailable`), as they are now.
    public func appsAvailable() async -> [String: String] {
        ConfigService(paths: paths).appsAvailable()
    }

    /// What an error says, as a line a person reads: it may quote a value somebody else wrote.
    static func describe(_ error: Error) -> String {
        ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription).withControlCharactersEscaped
    }

    /// Pins a folder. `nil` when it was saved, or when it was pinned already.
    public func pin(_ folder: String) async -> SetupNotice? {
        edit { $0.pin(folder) }
    }

    /// Takes a folder out of the pinned ones. `nil` when it was saved, or when there was nothing to take out.
    public func unpin(_ folder: String) async -> SetupNotice? {
        edit { $0.unpin(folder) }
    }

    /// Empties the list of recent folders. `nil` when it was saved.
    public func clearRecents() async -> SetupNotice? {
        edit { $0.clearRecents(); return true }
    }

    public func revealSavedFolders() async -> SetupNotice? {
        do {
            return Self.failure(of: try await runner.run(ProcessStep(executable: "/usr/bin/open", arguments: ["-R", paths.stateFile.path])))
        } catch {
            return .failure(error)
        }
    }

    /// The git repository a folder is in, as the setup window looks it up (`nil` when there is none).
    public func repository(containing folder: URL) async -> URL? {
        facts.gitRoot(containing: folder)?.standardizedFileURL
    }

    /// The launch probe alone: the Finder extension starts a throwaway terminal session that runs a typed command, the way a menu
    /// click starts an agent. A window opens and closes; the first time, macOS asks whether Right Here may control the terminal.
    public func launchCheck() async -> DoctorCheck {
        await Doctor(facts: facts, paths: paths, loaded: ConfigStore.load(paths: paths), runner: runner, rhPath: helperPath).launchCheck()
    }

    /// Registers the running app's Finder extension again (`FinderExtensionManager.restore`) and says what macOS says of it then; `nil` when there is no app to register.
    public func restoreExtensionRegistration() async -> DoctorCheck? {
        guard let app else { return nil }
        let appex = app.appendingPathComponent("Contents/PlugIns/FinderExtension.appex")
        guard FileManager.default.fileExists(atPath: appex.path) else { return nil }
        try? await FinderExtensionManager(runner: runner).restore(appexPath: appex.path)
        // Finder needs a moment to start it.
        return await extensionCheck(patience: .seconds(3))
    }

    /// Registers the running app's action panel again and says whether macOS knows it then; `nil` when the app has none.
    public func restorePanelRegistration() async -> DoctorCheck? {
        guard let app else { return nil }
        try? await PanelRegistration(facts: facts, runner: runner).register(in: app)
        return Doctor(facts: facts, paths: paths, loaded: ConfigStore.load(paths: paths), runner: runner, rhPath: helperPath).panelCheck()
    }

    /// The first thing a new version does after it took the place of the old one: it writes the runner script and the Quick Actions as this version has them, and has Finder load
    /// this version's extension. macOS forgets the extension of an app that was replaced, and its process goes on with the old version's code until it ends. Whether the
    /// person uses the extension stays their choice.
    /// - Parameter pause: How long the extension is off between the two.
    public func finishUpdate(pause: Duration = .seconds(1)) async {
        _ = await run(SetupRequest(pieces: [.runnerScript, .services], createsConfig: false), progress: { _ in })
        guard let app else { return }
        try? await PanelRegistration(facts: facts, runner: runner).register(in: app)
        let manager = FinderExtensionManager(runner: runner)
        try? await manager.restore(appexPath: HostApp.extensionURL(in: app).path)
        if await manager.status().state == .enabled { await manager.restart(pause: pause) }
    }

    /// Registers the Finder extension again when it is switched on and Finder does not run it. Opening the app registers the extension anew, and
    /// on macOS 15 that can end the process in the moment in which Finder starts it, which Finder does not try again (docs/decisions/0049). Like `restoreExtensionRegistration`,
    /// it leaves the person's choice as it is.
    /// - Parameter patience: How long the process may be gone before that counts: it is, for a moment, whenever the extension is registered or switched.
    /// - Returns: Whether it registered it again.
    @discardableResult
    public func startExtensionIfStopped(patience: Duration = .seconds(3)) async -> Bool {
        guard trialHome == nil, let app, FinderExtensionManager.isStopped(facts) else { return false }
        try? await Task.sleep(for: patience)
        let manager = FinderExtensionManager(runner: runner)
        guard !Task.isCancelled, FinderExtensionManager.isStopped(facts), await manager.status().state == .enabled else { return false }
        try? await manager.restore(appexPath: HostApp.extensionURL(in: app).path)
        return true
    }

    /// The Finder extension's check alone, one `pluginkit` call and a look for crash reports: what the window looks at while it waits for the person to switch
    /// the extension on. It says all that the doctor's own says: a look that knew less put "ok" in the place of a warning.
    public func extensionCheck(patience: Duration = .seconds(1)) async -> DoctorCheck {
        await Doctor.extensionCheck(runner: runner, crashReports: ExtensionCrashes.reportsFolder(home: facts.homeDirectory), facts: facts, patience: patience)
    }

    /// What a finished process says about itself: nothing when it worked, else why in its own words, else its exit status.
    static func failure(of result: ProcessResult) -> SetupNotice? {
        guard result.status != 0 else { return nil }
        let text = result.standardError.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .stopped(status: result.status) : .failed(text)
    }

    private func edit(_ change: (inout StateStore) -> Bool) -> SetupNotice? {
        do {
            try StateStore.update(paths: paths) { _ = change(&$0) }
            return nil
        } catch {
            return .failure(error)
        }
    }
}
