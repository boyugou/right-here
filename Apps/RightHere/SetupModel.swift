import AppKit
import FinderSync
import Observation
import RightHereCore
import RightHereKit

@MainActor
@Observable
final class SetupModel {
    var selectedTab: SetupTab = .overview

    var snapshot: SetupSnapshot?
    var checks: [DoctorCheck] = []
    var folders = FolderSnapshot()
    /// A window-local search survives reads, folder edits and visits to another section.
    var folderQuery = ""
    private(set) var folderSearchRequest = 0
    private(set) var isRefreshing = false
    /// An install, a repair, a launch test or a change to the folders is running: the buttons that would start another are off.
    var isWorking = false
    /// What is running is a change of the config (`edit`, `undoEdit`) and not an install or a launch test: the fields of a page may stay on, since the change is short and the person may be on
    /// the next field already, which a field that goes off would take the focus from.
    var isEditingConfig = false
    private(set) var isTestingLaunch = false
    /// What happened last: a confirmation, or why an action did not work. The next action replaces it.
    private(set) var notice: SetupNotice?
    var worktrees: WorktreeListing = .idle
    /// The repository the worktrees tab lists when the person chose one; otherwise the first repository of the folders.
    var chosenRepository: URL?
    /// Choices in this window remain available without adding them to pinned or recent folders.
    var chosenRepositories: [URL] = []
    var isRemovingWorktree = false
    private var selectedMenuSample: MenuPreviewSample = .folder
    /// The page of the Finder menu section that is open in place of its list; `nil` is the list.
    var menuPage: MenuSubpage?
    /// The agent whose own options the Agents page shows in place of the list; `nil` is the list.
    var agentDetail: String?
    /// The prompt preset that the Agents page shows in place of the list; `nil` is the list.
    var presetDetail: String?
    /// The new-file template whose page is open in place of the New File page.
    var templateDetail: String?
    /// The start option of an agent whose page is open in place of the page of its agent.
    var variantDetail: VariantRef?
    /// The app of the config whose page is open in place of the Open With page.
    var appDetail: String?
    /// A change waits for the person's yes because it would make agents start without their permission prompts.
    var pendingLoosening: PendingLoosening?
    /// The extension's registration was restored once at this launch (`restoreExtensionIfMissing`), or found not missing.
    private var extensionRestoreTried = false
    /// How often Finder was made to start the extension at this launch (`watchExtension`). One that does not stay is not registered again without end.
    private var extensionStarts = 0
    private var panelRestoreTried = false
    /// A worktree's removal waits for the person's yes to losing the files git ignores in it.
    var pendingIgnoredRemoval: PendingIgnoredRemoval?
    /// Counts the answers to a held change: a no, and a yes that was made. The field that raised the question takes its text from the config when this changes (`FieldDraft.answered`): what was
    /// typed is not what the file says after a no, and after a yes it would ask the same question again, or add the same argument a second time, when the field is left or the page is.
    var fieldAnswerToken = 0
    /// What VoiceOver was last told by a change, announced or not; a test reads it, as there is no VoiceOver to listen.
    private(set) var lastAnnouncement: String?
    /// What the last change in an editor did; it stays, with a button that takes it back, until the next change or until the page is left.
    var configEdit: ConfigEdit?
    /// The window's own undo stack, which Undo in the Edit menu (⌘Z) takes from: each change made in the window is put on it (`offerUndo`).
    @ObservationIgnored weak var undoManager: UndoManager?
    /// The changes that are on the undo stack, oldest first. The stack does not keep its targets alive.
    @ObservationIgnored var undoable: [UndoableEdit] = []
    /// Why the last change in an editor was refused; it stays until the next change or until the page is left.
    var editRefusal: EditRefusal?
    /// The row (from 1) that is being dragged, in whichever list is edited, and the text the drag carries: only a drop of that text moves anything. A drag that was cancelled leaves
    /// this behind, and text dropped from another app then is not what it holds.
    @ObservationIgnored var drag: (row: Int, token: String, scope: String)?
    /// When the config was last changed through the window, which a read that began before it knows nothing of.
    @ObservationIgnored var editedAt: ContinuousClock.Instant?
    /// What the checks of the draft said about a text, so that the page that asks twice for each keystroke does not run them twice.
    @ObservationIgnored let draftChecks = DraftChecks()
    /// What the Config page shows for the file it is on; `nil` until it has been read.
    var configPage: ConfigPageState?
    /// The file the Config page is on: the shared one, or this Mac's own.
    var configTarget: ConfigTarget = .shared
    /// The text in the Config page's editor: what the person typed, or the file's text until they type.
    var draftText = ""
    /// What a person with no config file can choose before writing it.
    private(set) var offer: SetupOffer?
    var selectedTerminal: String?
    var selectedEditor: String?
    private(set) var selectedAgents: Set<String> = []
    @ObservationIgnored private var manuallyChosenAgents: Set<String> = []
    var canSubmitFirstRun: Bool { offer != nil && canSetUp && !isWorking && !isRefreshing }
    /// Setting up (the first-run button) is running.
    private(set) var isSettingUp = false
    /// What a setup or a repair that is running does now; `nil` when none runs. It takes seconds, and a button that only greys out for that long looks stuck.
    private(set) var setupPhase: SetupPhase?
    /// Install or Repair runs: its button shows a spinner from the press to the end, also before the first phase is said.
    private(set) var isRepairing = false
    /// A newer copy of the app that is installed while this older one runs: the window says so before anything else, since nothing this copy shows is what the person
    /// has (a person opened 0.3.2 from `~/Applications` and looked for what 0.3.7 in `/Applications` added). `nil` when this is the newest.
    private(set) var newerCopy: AppCopy?
    /// Whether this copy may set Right Here up: not from a disk image or a download (`locationProblem`), and not while a newer copy is installed. An older
    /// copy would point the runner script, the Quick Actions and the Finder extension at itself, and every click would run the old `rh`: a person who
    /// opened an old copy by mistake and pressed Install or Repair did that.
    var canSetUp: Bool { locationProblem == nil && newerCopy == nil }

    /// Whether a check's fix is what Install or Repair does: then its button is the window's main one, and otherwise an ordinary one, so that it does not
    /// compete with the step that is next (switching on the Finder extension is in System Settings, which Install or Repair does not do).
    var repairIsWanted: Bool {
        !needsFirstRunChoice && checks.contains { $0.fix.flatMap { SetupFixAction(fix: $0, firstRun: false) } == .repair }
    }
    /// The installed copies of the app other than the newest, which the check of the copies says to move to the Trash.
    private(set) var otherCopies: [AppCopy] = []

    /// This copy, the one that runs.
    private(set) var runningCopy: AppCopy
    /// How the last Install or Repair came out, said under the header of whichever page it was pressed on. It goes when the page is left or something else is said.
    private(set) var repairOutcome: SetupNotice?
    /// What the last setup did, for the list "What Right Here set up".
    private(set) var setupReport: SetupReport?
    /// How many times a setup or a repair has come back with an answer: the page scrolls to the answer when this changes.
    private(set) var setupAttempt = 0
    /// The answer of the last launch test: it is kept through refreshes, which read the checks and do not run the probe.
    @ObservationIgnored private var launchResult: DoctorCheck?
    /// Each listing of the worktrees gets a number; only the newest one is shown, so a listing that ends late cannot overwrite it.
    @ObservationIgnored var worktreeRequest = 0

    let loader: SetupLoader
    let actions: SetupActions
    /// A newer version of the app, and its installation.
    let updates: UpdateModel
    /// Quits the app, after an update took its place.
    @ObservationIgnored let quit: @MainActor () -> Void
    let browser: WorktreeBrowser
    private let home: URL
    private let pollInterval: Duration
    private let idleInterval: Duration
    private let windowIsVisible: @MainActor () -> Bool
    private let activationQuietPeriod: Duration
    /// How long a change waits for the change that is being written before it is refused (`settled()`).
    let patience: Duration
    /// How long the window's change waits for the one that is being written: a write of the config, with its lock and its history, takes a moment on a busy Mac, and a click
    /// that came during it would be refused for nothing.
    static let defaultPatience: Duration = .seconds(2)
    /// When the whole state was last read; an unchanged config does not run the doctor again within `activationQuietPeriod`.
    @ObservationIgnored private var lastRead: ContinuousClock.Instant?
    @ObservationIgnored private var activationConfigRequest: SetupConfigState?
    @ObservationIgnored private var icons: IconProvider
    @ObservationIgnored private var loop: RefreshLoop<SetupSnapshot>?

    /// The `rh` that ships inside this app.
    private static let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/rh").path

    /// - Parameters:
    ///   - helper: The `rh` inside the app, which tells where the app runs from (`InstallError.problem(runningFrom:)`).
    ///   - pollInterval: How often the Finder extension is looked at while it is not switched on.
    ///   - idleInterval: How often it is looked at once it is on.
    ///   - windowIsVisible: Whether the window can be seen; the look is skipped while it cannot.
    /// Everything it asks of the Mac comes through these, so that a test gives it a temporary home, a made-up Mac and a runner that answers as scripted.
    ///   - activationQuietPeriod: Coming back to the app reads the state again only when it was last read longer ago than this: each read starts the person's login
    ///     shell, which runs their startup files, and a person who switches between windows must not have those run at every switch.
    ///   - patience: How long a change waits for the one that is being written before it is refused and says so.
    init(loader: SetupLoader, actions: SetupActions, updates: UpdateModel, facts: any SystemFacts, helper: String, pollInterval: Duration = .seconds(2), idleInterval: Duration = .seconds(30),
         activationQuietPeriod: Duration = .seconds(20), patience: Duration = SetupModel.defaultPatience, worktreeBrowser: WorktreeBrowser = WorktreeBrowser(),
         windowIsVisible: @escaping @MainActor () -> Bool = SetupModel.liveWindowIsVisible, quit: @escaping @MainActor () -> Void = { NSApplication.shared.terminate(nil) }) {
        self.loader = loader
        self.actions = actions
        self.updates = updates
        self.quit = quit
        browser = worktreeBrowser
        icons = IconProvider(facts: facts)
        home = facts.homeDirectory
        locationProblem = InstallError.problem(runningFrom: helper)
        // The helper is Right Here.app/Contents/Helpers/rh.
        let app = URL(fileURLWithPath: helper).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let running = AppCopy(path: app.path, version: AppIdentity.version)
        runningCopy = running
        self.pollInterval = pollInterval
        self.idleInterval = idleInterval
        self.activationQuietPeriod = activationQuietPeriod
        self.patience = patience
        self.windowIsVisible = windowIsVisible
        take(installedCopies: AppCopies.installed(facts.applicationCopies(bundleID: AppIdentity.hostBundleID), home: facts.homeDirectory.path))
    }

    /// Which copy of the app is the one to keep, from the copies a read found: a person trashes or installs one while the window is open (it is what the
    /// window asks them to do), and a window that looked only when it opened stayed blocked, or showed a copy that is gone.
    private func take(installedCopies installed: [AppCopy]) {
        newerCopy = AppCopies.toKeep(instead: runningCopy, among: installed)
        otherCopies = Array(installed.dropFirst())
    }

    /// The window of the app: this Mac, and the `rh` that ships inside the app.
    convenience init() {
        let facts = LiveSystemFacts()
        self.init(loader: SetupLoader(facts: facts, runner: LiveProcessRunner(), helperPath: Self.helper),
                  actions: SetupActions(facts: facts, runner: LiveProcessRunner(), helperPath: Self.helper, app: Bundle.main.bundleURL,
                                        servicesSettings: LiveServicesSettings()),
                  updates: .ofThisApp(paths: RHPaths.current(facts: facts)),
                  facts: facts, helper: Self.helper)
    }

    /// The checks as a summary: whether anything is known yet, what is open, whether the first-run card is due.
    var summary: SetupSummary { SetupSummary(checks: checks) }

    /// There is no config file yet, so the window offers the choice of terminal, editor and agents before anything is written. False
    /// while nothing is known: a window that has not looked yet must not claim a first run.
    var needsFirstRunChoice: Bool { snapshot.map { !$0.configExists } ?? false }

    /// Why the app cannot set anything up from where it runs (a disk image, another volume, the temporary copy macOS makes of a downloaded
    /// app), or `nil`. Said on the first page before anything is tried; what a setup writes would point into a folder that goes away.
    private(set) var locationProblem: InstallError?

    /// The first look has ended and found a config file: what Install or Repair and Open Config act on. Before that the window does not know
    /// whether this is a first run (the look starts the login shell, which takes seconds), and on a first run the config is made from the
    /// person's choices, not from what was found.
    var configIsThere: Bool { snapshot?.configExists ?? false }

    func check(_ id: CheckID) -> DoctorCheck? {
        checks.first { $0.id == id }
    }

    /// The key that opens the action panel in Finder; `nil` when macOS does not know the panel or the person switched it off.
    var panelKey: String? {
        guard let detail = check(.panel)?.detail, detail.key == .doctorPanelReady else { return nil }
        return detail.arguments.first
    }

    /// Whether the panel can ask an agent: "Ask an Agent…" is in the menu, or could be added.
    var panelAsks: Bool {
        guard let menuEditor else { return false }
        return menuEditor.choices.contains { $0.entry == ActionRef.ask.id } || menuEditor.rows.contains { $0.entry == ActionRef.ask.id && !$0.nodes.isEmpty }
    }

    private var menuExample: MenuExample? { snapshot?.menuExamples[menuSample] }
    var canPreviewMenuSamples: Bool { menuExample != nil }

    var firstFinderHints: [LocalizedMessage] {
        guard configIsThere, let nodes = snapshot?.menuExamples[.folder]?.nodes else { return [] }
        let local: LocalizedMessage
        if let terminal = nodes.first(where: { $0.actionID == ActionRef.openTerminal(nil).id }) {
            local = .appFirstFinderAction(terminal.title)
        } else {
            local = nodes.isEmpty ? .appNoFolderMenuItems : .appAllSetHint
        }
        if let panelKey { return [local, .appCloudFolderPanel(panelKey)] }
        guard let quickActions else { return [local] }
        if quickActions.hasFolderAction { return [local, .appCloudFolderQuickActions] }
        return nodes.isEmpty ? [local] : [local, .appCloudFolderLocalHint]
    }

    var menuSample: MenuPreviewSample {
        get { selectedMenuSample }
        set {
            guard snapshot?.menuExamples[newValue] != nil else { return }
            selectedMenuSample = newValue
        }
    }

    /// The entries Finder would show for the selected example.
    var menuNodes: [MenuNode] { menuExample?.nodes ?? [] }

    /// The menu as rows to edit, and what can be added to it; `nil` while the config cannot be edited (it has an error, or there is none).
    var menuEditor: MenuEditorState? { menuExample?.editor }

    /// This Mac's own config file lists the menu, so a change is made there and not in the shared one.
    var menuIsMachineOwn: Bool { snapshot?.menuTarget == .local }

    /// The terminal, the editor, the agents and the permission prompts as settings to change; `nil` while the config cannot be edited (it has an error, or there is none).
    var general: GeneralSettingsState? { snapshot?.general }

    /// This Mac's own config file lists the agents, so a change is made there and not in the shared one.
    var agentsAreMachineOwn: Bool { snapshot?.agentsTarget == .local }

    /// The home folder the paths of the window are written from `~` against: the snapshot's, which is the demo's in a preview.
    var homePath: String { snapshot?.home.path ?? home.path }

    /// The language the window is written in: the one the config names (`general.language`), or the system's.
    var localizer: Localizer { .preferring(snapshot?.language) }

    /// The program an MCP client starts (`SetupSnippets.mcpCommand`).
    var mcpCommand: String { snapshot?.mcpCommand ?? AppIdentity.cliName }

    /// The repository the worktrees tab lists now, if there is one.
    var repository: URL? { chosenRepository ?? folders.repositories.first }

    var repositories: [URL] {
        var seen = Set<String>()
        return (folders.repositories + chosenRepositories).filter { seen.insert($0.path).inserted }
    }

    var isLoadingWorktrees: Bool { worktrees == .loading }

    /// The icon of a line of the window's lists. A new file's line has the New File glyph, as the lines around it have glyphs and apps' icons: the file type's
    /// own icon, a white page, drew as a faint sliver there (a design review of 0.3.21). The Finder menu's picture keeps the file type's icon, as Finder shows it.
    nonisolated static func listIcon(_ icon: Icon?) -> Icon? {
        guard let icon, icon.kind == .fileType else { return icon }
        return .symbol("doc.badge.plus")
    }

    func listImage(for icon: Icon?) -> NSImage? { image(for: Self.listIcon(icon)) }

    #if PREVIEW
    /// What a picture for the website draws in place of an app's or a document's own icon (`preview_setup.sh` sets it for its canned data).
    nonisolated(unsafe) static var drawIcon: ((Icon) -> NSImage?)?
    #endif

    func image(for icon: Icon?) -> NSImage? {
        #if PREVIEW
        if let icon, let drawn = Self.drawIcon?(icon) { return drawn }
        #endif
        let image = icons.image(for: icon)
        #if PREVIEW
        return image.map(Self.drawnInTheRenderer)
        #else
        return image
        #endif
    }

    var showsFolderSearch: Bool { !folders.pins.isEmpty || !folders.recents.isEmpty || !folderQuery.isEmpty }

    var canFindFolders: Bool { selectedTab == .folders && snapshot != nil && folders.problem == nil && showsFolderSearch }

    func findFolders() {
        guard canFindFolders else { return }
        folderSearchRequest += 1
    }

    func select(_ tab: SetupTab) {
        if tab != selectedTab, configEdit?.tab != tab { configEdit = nil }
        if tab != selectedTab {
            editRefusal = nil
            repairOutcome = nil
            // "Copied" belongs to the button of the AI Assistants page it is under; it is not news on the next page.
            if [.promptCopied, .mcpConfigurationCopied, .pluginCommandsCopied].contains(notice) { notice = nil }
        }
        // A click on the section that is open goes back to its first page, as the sidebar of System Settings does.
        closeEveryDetail()
        selectedTab = tab
        if tab == .worktrees { Task { await refreshWorktrees() } }
        if tab == .config { Task { await openConfigPage(keepingDraft: true) } }
    }

    /// What a sidebar row shows beside its title: the checks that need attention, and for Config the changes an AI assistant proposed that wait for the person.
    func badge(for tab: SetupTab) -> SetupBadge? {
        // Before the first setup the checks find what setting up makes; a badge would say something is wrong with what the person has not made yet.
        if needsFirstRunChoice { return nil }
        if tab == .config, let waiting = snapshot?.proposals.count, waiting > 0 { return .attention(waiting) }
        return summary.badge(for: tab)
    }

    /// Changes proposed by an AI assistant that wait for the person.
    var proposalsWaiting: Int { snapshot?.proposals.count ?? 0 }

    /// Reads the whole state again. A call while a read runs waits for it and is answered by one read after it.
    func refresh() async {
        #if PREVIEW
        if simulated { return }
        #endif
        await refreshLoop().refresh()
    }

    /// Whether the window can be seen: not minimized, hidden or covered. A window beside System Settings is on screen while the app is not the active one,
    /// which is where the person is when they switch the extension on.
    static func liveWindowIsVisible() -> Bool {
        NSApplication.shared.windows.contains { $0.isVisible && $0.occlusionState.contains(.visible) }
    }

    /// Reads the state again when the app comes to the front: the person may be back from System Settings, from the editor of the config or from a
    /// terminal where an AI assistant ran `rh setup`, and what the window shows is old. Not while the first look runs, or while something the
    /// person started does; each ends with a read of its own.
    func refreshOnActivation() async {
        guard snapshot != nil, !isWorking else { return }
        #if PREVIEW
        if simulated { return }
        #endif
        let state = await loader.configState()
        guard !isWorking else { return }
        if let previous = snapshot?.configState, state != previous {
            guard activationConfigRequest != state else { return }
            activationConfigRequest = state
            if state.changesSettings(from: previous) {
                await refresh()
            } else {
                await refreshEditable(updatingServices: false)
                if configPage != nil { await openConfigPage(keepingDraft: true) }
            }
            if activationConfigRequest == state { activationConfigRequest = nil }
            return
        }
        guard !isRefreshing else { return }
        if let lastRead, ContinuousClock.now - lastRead < activationQuietPeriod { return }
        await refresh()
    }

    /// Looks at the Finder extension for as long as the window is there: every two seconds while it is not switched on, so that the first-run card turns into the
    /// status by itself once the person flips the switch in System Settings, and every half minute once it is on, so that switching it off again (or a repair that
    /// macOS did not keep) is noticed. A look is one `pluginkit` call, not the whole doctor; when the extension has just come on, one full refresh follows. It skips
    /// a look while the window cannot be seen, and while work the person started runs. It ends when the window is closed (the task is cancelled).
    ///
    /// The first five looks come soon: opening the app can be what stopped the extension (`SetupActions.startExtensionIfStopped`), and one look can come before that
    /// happens, or be given up for a refresh. Only a look that got its answer counts.
    func watchExtension() async {
        var earlyLooks = 5
        while !Task.isCancelled {
            let waiting = summary.extensionNeedsSetup
            try? await Task.sleep(for: waiting || earlyLooks > 0 ? pollInterval : idleInterval)
            #if PREVIEW
            if simulated { return }
            #endif
            guard !Task.isCancelled, !isWorking, !isRefreshing, windowIsVisible() else { continue }
            // Before the first look has ended nothing is known, and the first look reads the extension itself.
            guard snapshot != nil else { continue }
            let check = await actions.extensionCheck()
            // A refresh that is running, or that the person started meanwhile, has a newer look at the extension than this one.
            guard !Task.isCancelled, !isWorking, !isRefreshing else { continue }
            earlyLooks -= 1
            checks = checks.replacing(check)
            if waiting, !summary.extensionNeedsSetup { await refresh() }
            // A warning too: that Finder does not run it is one.
            if !summary.extensionNeedsSetup, check.detail?.key != .doctorExtensionMultiple, extensionStarts < 3, canSetUp, configIsThere {
                if await actions.startExtensionIfStopped(patience: pollInterval) { extensionStarts += 1 }
            }
        }
    }

    /// After an update that replaced the app, macOS no longer knows the Finder extension and the Finder menu is gone, with nothing to say so
    /// (`FinderExtensionManager.restore`). A Mac that was set up, seen from the copy that may set it up, gets the registration back at the window's first look, once,
    /// with the person's own choice to use the extension or not.
    func restoreExtensionIfMissing() async {
        guard !extensionRestoreTried, canSetUp, configIsThere, check(.finderExtension)?.detail?.key == .doctorExtensionNotRegistered else { return }
        extensionRestoreTried = true
        if let check = await actions.restoreExtensionRegistration() { checks = checks.replacing(check) }
    }

    /// The action panel after a new version was put in the place of an old one by hand, or an old one that had no panel: macOS does not know its service yet. Or macOS
    /// knows that of another copy as well, which has the same key.
    func restorePanelIfMissing() async {
        guard !panelRestoreTried, canSetUp, configIsThere, let detail = check(.panel)?.detail?.key,
              [.doctorPanelNotRegistered, .doctorExtensionMultiple].contains(detail) else { return }
        panelRestoreTried = true
        if let check = await actions.restorePanelRegistration() { checks = checks.replacing(check) }
    }

    /// Quick Actions that a version before 1.5.1 installed are not in Finder's submenu, since nothing switched them on. An update from the window or with `rh update` does it
    /// at its end; an app that was replaced by hand or by Homebrew does it at the window's first look.
    func switchOnInstalledQuickActions() async {
        guard canSetUp, configIsThere, !isWorking else { return }
        await actions.switchOnInstalledQuickActions()
    }

    /// Sets Right Here up as `rh setup` does, with what the person chose: the config file (made from the choices, only because there is
    /// none), the runner script, the command link, the Quick Actions and the Finder extension's registration. The same code as the
    /// command line, called here. Then the state is read again, and the first-run card waits for the extension to be switched on.
    func setUp() async {
        guard canSubmitFirstRun, let offer else { return }
        isWorking = true
        isSettingUp = true
        say(nil)
        let result = await actions.setUp(offer.choices(terminal: selectedTerminal, editor: selectedEditor, agents: selectedAgents), progress: phaseReporter)
        setupPhase = nil
        setupReport = result.report
        setupAttempt += 1
        say(result.notice)
        isSettingUp = false
        // Still working while the state is read again: the chooser is drawn until that read says there is a config, and its button must not
        // start the whole setup a second time.
        await refresh(after: result.report)
        isWorking = false
        announceState(unless: result.notice)
    }

    /// Hands each phase of a setup to the window, on the main actor.
    private var phaseReporter: @Sendable (SetupPhase) async -> Void {
        { [weak self] phase in await MainActor.run { self?.setupPhase = phase } }
    }

    /// Reads the state again after a setup or a repair. The checks the setup ran at its end were made after everything it changed, so they are shown and
    /// not run again: the doctor starts the login shell and takes seconds, which the person would wait through twice.
    private func refresh(after report: SetupReport?) async {
        // A trial leaves the Finder extension's row out of its checks (`SetupRunner`); the window's own read has it.
        guard let checks = report?.checks, let shell = report?.shell, checks.contains(where: { $0.id == .finderExtension }) else { return await refresh() }
        #if PREVIEW
        if simulated { return }
        #endif
        await refreshLoop().refresh(using: { [loader] in await loader.load(reusing: (checks, shell)) })
    }

    /// Install or Repair: the same setup without choices, for a Mac that has a config. It makes what is missing, changes what is out of
    /// date and leaves the config alone.
    func repair() async {
        guard !isWorking, canSetUp else { return }
        isWorking = true
        isRepairing = true
        defer { isRepairing = false }
        say(nil)
        repairOutcome = nil
        let pressedOn = selectedTab
        let result = await actions.repair(progress: phaseReporter)
        setupPhase = .checkup
        setupReport = result.report ?? setupReport
        setupAttempt += 1
        await refresh(after: result.report)
        setupPhase = nil
        isWorking = false
        // A check that still asks for Install or Repair after one ran is one it cannot put right (a copy of the app that macOS registers again, say):
        // said by name, since the button stays the window's main one and a press that changed nothing looked like a press that did nothing.
        let left = checks.filter { $0.fix.flatMap { SetupFixAction(fix: $0, firstRun: false) } == .repair }.map { $0.title(in: localizer) }
        let outcome = result.notice ?? (left.isEmpty ? result.report.map { .repaired(changed: Self.changedPieces($0).count) } : .repairLeft(left))
        // Why it failed stays in the sidebar, as every action's notice does, also after the page is left; the line under the header is for the page the button
        // was pressed on, and a person who went to another page meanwhile does not get it there.
        notice = result.notice
        if selectedTab == pressedOn { repairOutcome = outcome }
        if let outcome {
            let state = outcome.isProblem || summary.state == .checking ? nil : localizer.string(summary.state.titleKey)
            announce([outcome.text(in: localizer, isolatingValues: false), state].compactMap(\.self).joined(separator: " "))
        }
    }

    /// The parts that a setup made or changed, in its order.
    static func changedPieces(_ report: SetupReport) -> [SetupStep] {
        report.steps.filter { $0.outcome == .created || $0.outcome == .updated }
    }

    /// Has the Finder extension start a throwaway terminal session that runs a typed command, the way a menu click starts an
    /// agent, and puts the answer in the list of checks. A window opens and closes; the first time, macOS asks whether Right Here
    /// may control the terminal. Only that one check is asked again, not the whole doctor.
    func testLaunch() async {
        guard !isWorking, !isRefreshing else { return }
        isWorking = true
        isTestingLaunch = true
        say(nil)
        let check = await actions.launchCheck()
        launchResult = check
        checks = checks.replacingOrAppending(check)
        isTestingLaunch = false
        isWorking = false
        if let detail = check.detail { announce(localizer.render(detail)) }
    }

    /// Opens the config file. It does not make one: a Mac without a config chooses first.
    func openConfig() async {
        guard !isWorking else { return }
        isWorking = true
        say(await actions.openConfig(target: selectedTab == .config ? configTarget : nil))
        isWorking = false
    }

    func showExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    func copySetupPrompt() {
        copy(SetupSnippets.setupPrompt(command: mcpCommand), confirmed: .promptCopied)
    }

    func copyMCPConfiguration() {
        copy(SetupSnippets.mcpConfiguration(command: mcpCommand), confirmed: .mcpConfigurationCopied)
    }

    func copyPluginCommands() {
        copy(SetupSnippets.pluginCommands, confirmed: .pluginCommandsCopied)
    }

    private func refreshLoop() -> RefreshLoop<SetupSnapshot> {
        if let loop { return loop }
        let made = RefreshLoop<SetupSnapshot>(
            load: { [loader] in await loader.load() },
            apply: { [weak self] loaded in self?.apply(loaded) },
            busyChanged: { [weak self] busy in self?.isRefreshing = busy })
        loop = made
        return made
    }

    /// What a read found, shown. A test hands it a snapshot of its own.
    func apply(_ loaded: SetupSnapshot) {
        if let installed = loaded.installedCopies { take(installedCopies: installed) }
        var loaded = loaded
        if let editedAt, loaded.readAt < editedAt, let current = snapshot {
            // This read began before the config was last changed through the window, and the doctor made it take seconds: what it says of the config is older than what is shown.
            loaded.take(current.configPart)
            loaded.configState = current.configState
            loaded.proposals = current.proposals
            // The check of the Quick Actions that a change of their list made says they differ (`refreshEditable`): an older read does not know of the change, and would say they are as the config asks.
            if let services = checks.first(where: { $0.id == .services }) { loaded.checks = loaded.checks.replacing(services) }
        }
        snapshot = loaded
        closeLostDetails(in: loaded.configPart)
        lastRead = .now
        checks = loaded.checks + (launchResult.map { [$0] } ?? [])
        // A setup that failed is shown until the next read that is not the one it ends with: the Checks say the same, and somebody else (an AI assistant, `rh setup` in a
        // terminal) may have put it right meanwhile.
        if let report = setupReport, !report.ok, !isWorking { setupReport = nil }
        applyWorktreeFolders(loaded.folders)
        offer = loaded.offer
        updateChoices(from: loaded.offer)
        warmMenuIcons(in: loaded)
        if selectedTab == .worktrees { Task { await refreshWorktrees() } }
        if selectedTab == .config { Task { await openConfigPage(keepingDraft: true) } }
    }

    func warmMenuIcons(in current: SetupSnapshot) {
        let nodes = MenuPreviewSample.allCases.flatMap { current.menuExamples[$0]?.nodes ?? [] }
        warmIcons(nodes, editor: menuEditor, general: current.general, apps: current.openWith, offer: current.offer)
    }

    func chooseAgent(_ id: String, selected: Bool) {
        manuallyChosenAgents.insert(id)
        if selected { selectedAgents.insert(id) } else { selectedAgents.remove(id) }
    }

    /// An incomplete shell answer can establish that a command was found, but never that a previously found command is gone.
    private func updateChoices(from offer: SetupOffer?) {
        guard let offer else {
            selectedTerminal = nil
            selectedEditor = nil
            selectedAgents.removeAll()
            manuallyChosenAgents.removeAll()
            return
        }
        func available(_ selected: String?, detected: String?, among options: [SetupOffer.Option]) -> String? {
            if let selected, options.contains(where: { $0.id == selected }) { return selected }
            if let detected, options.contains(where: { $0.id == detected }) { return detected }
            return options.first?.id
        }
        selectedTerminal = available(selectedTerminal, detected: offer.detected.terminal, among: offer.terminals)
        selectedEditor = available(selectedEditor, detected: offer.detected.editor, among: offer.editors)
        if offer.loginShellAnswered { selectedAgents.formIntersection(manuallyChosenAgents) }
        selectedAgents.formUnion(Set(offer.detected.agents).subtracting(manuallyChosenAgents))
    }

    func refreshFolders() async {
        #if PREVIEW
        if simulated { return }
        #endif
        applyWorktreeFolders(await loader.folders())
        if selectedTab == .worktrees { await refreshWorktrees() }
    }

    private func copy(_ text: String, confirmed: SetupNotice) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        say(confirmed)
    }

    func copyNotice(_ shown: SetupNotice) -> Bool {
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(shown.text(in: localizer, isolatingValues: false), forType: .string)
    }

    func dismissNotice(_ shown: SetupNotice) {
        if notice == shown { notice = nil }
    }

    /// Shows what happened, and says it to VoiceOver: the notice is a line in the corner of the sidebar, which a person who cannot see it would never find.
    func say(_ new: SetupNotice?) {
        notice = new
        if new != nil { repairOutcome = nil }
        if let new { announce(new.text(in: localizer, isolatingValues: false)) }
    }

    /// How the setup stands after a setup or a repair that raised no notice of its own, said aloud: "Everything is set up." or "Some checks need your attention."
    private func announceState(unless notice: SetupNotice?) {
        guard notice == nil, summary.state != .checking else { return }
        announce(localizer.string(summary.state.titleKey))
    }

    func announce(_ text: String) {
        lastAnnouncement = text
        #if !PREVIEW
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        #endif
    }

    /// The icons of the menu are read from the apps on disk, which takes a moment for each; they are read off the main actor so
    /// that opening the menu does not wait for them.
    private func warmIcons(_ menu: [MenuNode], editor: MenuEditorState? = nil, general: GeneralSettingsState? = nil, apps: OpenWithState? = nil, offer: SetupOffer? = nil) {
        let provider = icons
        let wanted = Self.iconsToWarm(menu, editor: editor, general: general, apps: apps, offer: offer)
        Task.detached { provider.prewarm(wanted) }
    }

    /// Every icon a page of the window can draw from what was read: the menu, its editor, the Overview's apps and agents, the apps of Open With, and the
    /// first run's terminals and editors.
    nonisolated static func iconsToWarm(_ menu: [MenuNode], editor: MenuEditorState? = nil, general: GeneralSettingsState? = nil, apps: OpenWithState? = nil, offer: SetupOffer? = nil) -> [Icon] {
        var wanted = icons(in: menu)
        if let editor {
            let rowNodes = editor.rows.flatMap(\.nodes)
            wanted.append(contentsOf: icons(in: rowNodes))
            wanted.append(contentsOf: editor.choices.compactMap(\.icon))
        }
        if let general {
            wanted.append(contentsOf: general.agents.compactMap(\.icon))
            wanted.append(contentsOf: general.terminals.compactMap(\.icon))
            wanted.append(contentsOf: general.editors.compactMap(\.icon))
        }
        if let apps {
            wanted.append(contentsOf: apps.rows.compactMap(\.icon))
        }
        if let offer {
            wanted.append(contentsOf: offer.terminals.compactMap(\.icon))
            wanted.append(contentsOf: offer.editors.compactMap(\.icon))
        }
        return wanted
    }

    private nonisolated static func icons(in nodes: [MenuNode]) -> [Icon] {
        nodes.flatMap { node in (node.icon.map { [$0] } ?? []) + icons(in: node.children) }
    }

    #if PREVIEW
    /// For `script/preview_setup.sh`: the window shows what it is given and nothing this Mac says, now or later (a refresh is
    /// ignored from here on).
    @ObservationIgnored private var simulated = false
    var previewIsSimulated: Bool { simulated }

    func simulate(_ demo: SetupSnapshot, tab: SetupTab, icons provider: IconProvider? = nil, worktrees listing: WorktreeListing = .idle,
                  repository: URL? = nil) {
        simulated = true
        if let provider { icons = provider }
        apply(demo)
        folders = demo.folders
        chosenRepository = repository
        worktrees = listing
        selectedTab = tab
    }

    /// For `--set-up`: the list of what the first setup did, as it is just after it ran.
    func simulate(setupReport report: SetupReport) {
        setupReport = report
    }

    /// For `--older-copy`: this copy is older than one that is installed.
    func simulate(running: AppCopy, newer: AppCopy) {
        runningCopy = running
        newerCopy = newer
    }

    /// For `--repairing`: Install or Repair runs, and is at this phase.
    func simulate(phase: SetupPhase) {
        isWorking = true
        isRepairing = true
        setupPhase = phase
    }

    /// For `--repaired`: Install or Repair has ended, with this report.
    func simulate(repaired report: SetupReport) {
        setupReport = report
        repairOutcome = .repaired(changed: Self.changedPieces(report).count)
    }

    /// For `--location`: the app runs from a disk image.
    func simulateLocationProblem() {
        locationProblem = .onAnotherVolume(path: "/Volumes/Right Here/Right Here.app/Contents/Helpers/rh")
    }

    /// For `--onboarding`: the first-run card, as it is when the Finder extension is off.
    func simulateExtensionOff() {
        checks = checks.map { check in
            var copy = check
            if check.id == .finderExtension {
                copy.status = .needsUser
                copy.detail = .doctorExtensionDisabled
                copy.fix = .doctorFixExtensionEnable
            }
            return copy
        }
    }

    /// For `--tab config`: the Config page with a text, a proposal that waits and recent changes.
    func simulate(configPage page: ConfigPageState) {
        configPage = page
        configTarget = page.target
        draftText = page.text?.text ?? ""
        if var current = snapshot { current.proposals = page.proposals.map(\.proposal); snapshot = current }
        selectedTab = .config
    }

    /// For `--edited`: the page with the note of a change that was just made.
    func simulate(edit: ConfigEdit?) {
        configEdit = edit
    }

    /// An app's icon comes as a 16-bit extended-range image, and `ImageRenderer` renders the whole picture in extended range as soon
    /// as it meets one, which washes out every color in it. An icon drawn into the renderer's own context keeps the picture as it is
    /// on screen.
    private static func drawnInTheRenderer(_ image: NSImage) -> NSImage {
        guard !image.isTemplate else { return image }
        return NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            return true
        }
    }
    #endif
}
