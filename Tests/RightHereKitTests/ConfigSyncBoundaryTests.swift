import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

@Suite("ConfigSync: the folder is not trusted with programs")
struct ConfigSyncTrustTests {
    /// A synced config, a machine that has pulled it, and then a change in the folder.
    private func machine(local: String = SyncSample.ghostty, folder: String = SyncSample.ghostty) throws -> SyncFixture {
        try SyncFixture.synced(local: local, folder: folder)
    }

    private func refusal(_ body: () throws -> Void) -> [LaunchCommands.Change]? {
        do { try body() } catch ConfigSyncError.commandsNeedApproval(let changes, _, _) { return changes } catch { Issue.record("a different error: \(error)") }
        return nil
    }

    /// What this Mac's own file decides is part of what a copy would start: the switch that starts agents without asking, an agent's own setting, a terminal that only that file defines. A copy is read
    /// with it laid over (the pull was once taken with nothing listed when the switch was in `config.local.toml`).
    private func overlaid(_ overlay: String, shared: String = "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n", copy: String) throws -> SyncFixture {
        try SyncFixture.synced(local: shared, folder: copy, overlay: overlay)
    }

    @Test func aCopyThatPutsAnAgentInTheMenuWhileTheSwitchOfThisMacsOwnFileIsOnIsListed() throws {
        let f = try overlaid("[general]\nbypass_permissions = true\n", copy: "[general]\nterminal = \"terminal\"\nagents = [\"claude\", \"codex\"]\n"); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        #expect(changes.map(\.place) == ["[agent.codex] offered with its permission prompts switched off (it is in the menu or the Quick Actions)"], "\(changes.map(\.line))")
        #expect(try f.read(f.local) == "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n")
        // The status and the doctor say it too, before anything is pulled.
        #expect(try f.sync.status().pendingCommands.map(\.place) == changes.map(\.place))
    }

    @Test func aCopyThatOffersAnAgentThatThisMacsOwnFileTellsToStartWithoutAskingIsListed() throws {
        let f = try overlaid("[agent.codex]\nbypass_permissions = true\n", copy: "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n[services]\nitems = [\"agent.codex\"]\n"); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        #expect(changes.map(\.place).contains("[agent.codex] offered with its permission prompts switched off (it is in the menu or the Quick Actions)"), "\(changes.map(\.line))")
    }

    @Test func aCopyThatTakesOutTheSettingThatKeepsOneAgentAskingIsListedWhenTheSwitchIsOnInThisMacsOwnFile() throws {
        let kept = "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n[agent.claude]\nbypass_permissions = false\n"
        let f = try overlaid("[general]\nbypass_permissions = true\n", shared: kept, copy: "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n"); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        #expect(changes.map(\.place).contains("[agent.claude] offered with its permission prompts switched off (it is in the menu or the Quick Actions)"), "\(changes.map(\.line))")
    }

    @Test func aCopyThatOffersAnAgentWhoseOwnCommandTypesTheFlagIsListedEvenWhenTheCommandIsTheSameOnBothSides() throws {
        let typed = "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n[agent.yolo]\nname = \"Claude (no prompts)\"\ncommand = \"claude --dangerously-skip-permissions\"\n"
        let f = try machine(local: typed, folder: typed.replacingOccurrences(of: "agents = [\"claude\"]", with: "agents = [\"claude\", \"yolo\"]")); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        #expect(changes.map(\.place) == ["[agent.yolo] offered with its permission prompts switched off (it is in the menu or the Quick Actions)"], "\(changes.map(\.line))")
    }

    /// Read with this Mac's own file laid over, the copy gives the bundle identifier of a terminal that only that file defines another role: the config refuses that entry
    /// (2026-11-12), so it never hands the terminal a file, and there is nothing in the copy to ask about.
    @Test func aTerminalThatOnlyThisMacsOwnFileDefinesIsKnownWhenACopyGivesAnAppItsIdentifierAnotherRole() throws {
        let terminal = "[[app]]\nid = \"myterm\"\nname = \"MyTerm\"\nbundle_id = \"com.example.myterm\"\nrole = \"terminal\"\n"
        let copy = "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n[[app]]\nid = \"myterm-files\"\nname = \"MyTerm Files\"\nbundle_id = \"com.example.myterm\"\nrole = \"editor\"\n"
        let f = try overlaid(terminal, copy: copy); defer { f.cleanUp() }
        #expect(LaunchCommands.changes(from: nil, to: Data(copy.utf8), overlay: Data(terminal.utf8)).filter { $0.place.contains("myterm-files") }.isEmpty)
        let merged = ConfigLayers.load(base: .text(copy), local: .text(terminal))
        #expect(merged.config.app(id: "myterm-files") == nil && merged.diagnostics.contains { $0.message.contains("a terminal this config adds") }, "\(merged.diagnostics.map(\.message))")
    }

    @Test func aCopyThatGivesAnAgentATerminalThatStartsThroughATemplateIsListed() throws {
        let remote = "[[app]]\nid = \"remote\"\nname = \"Remote Shell\"\nbundle_id = \"com.apple.Terminal\"\nrole = \"terminal\"\nrun_args = [\"/usr/bin/ssh\", \"build-server\", \"cd {dir} && {command}\"]\n"
        let base = "[general]\nterminal = \"terminal\"\nagents = [\"claude\"]\n" + remote
        let f = try machine(local: base, folder: base + "[agent.claude]\nterminal = \"remote\"\n"); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        #expect(changes.map(\.place) == ["[agent.claude] terminal (starts through a command template)"], "\(changes.map(\.line))")
        // And an item of the menu that names it.
        let g = try machine(local: base, folder: base + "[menu]\nitems = [\"open.terminal@remote\"]\n"); defer { g.cleanUp() }
        let items = try #require(refusal { try g.sync.pull() })
        #expect(items.map(\.place) == ["an item of the menu or of the Quick Actions: open.terminal@remote (starts through a command template)"], "\(items.map(\.line))")
    }

    @Test func aFolderConfigThatRedefinesTheTerminalWithItsOwnProgramsIsRefused() throws {
        let f = try machine(folder: SyncSample.withCommands); defer { f.cleanUp() }
        let lastSynced = f.sync.settings()?.lastSynced
        let changes = try #require(refusal { try f.sync.pull() })
        let lines = changes.map(\.line)
        #expect(lines.contains(#"[[app]] terminal open_args = ["/usr/bin/id", "-un", "{dir}"]"#), "\(lines)")
        #expect(lines.contains(#"[[app]] terminal run_args = ["/bin/sh", "-c", "{command}"]"#), "\(lines)")
        // Nothing moved: not the config, not the record of what was synced, no saved copy.
        #expect(try f.read(f.local) == SyncSample.ghostty)
        #expect(f.sync.settings()?.lastSynced == lastSynced)
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml", "sync.toml"])
    }

    @Test func theRefusalSaysWhatToDoAndNamesWhatItFound() throws {
        let f = try machine(folder: SyncSample.withCommands); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        let text = ConfigSyncError.commandsNeedApproval(changes, digest: "0123456789ab").description
        #expect(text.contains("`rh config sync pull --allow-commands 0123456789ab`") && text.contains("Nothing was changed"))
        #expect(text.contains("/bin/sh") && text.contains("run_args"))
    }

    @Test func forceDoesNotApproveCommands() throws {
        let f = try machine(folder: SyncSample.withCommands); defer { f.cleanUp() }
        try f.write(SyncSample.terminal, to: f.local)
        #expect(throws: ConfigSyncError.refused(.localChanged, folder: f.remote.path)) { try f.sync.pull() }
        #expect(refusal { try f.sync.pull(force: true) } != nil)
        #expect(try f.read(f.local) == SyncSample.terminal)
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml", "sync.toml"], "a forced pull that is refused must not leave a saved copy either")
    }

    @Test func allowCommandsTakesTheCopy() throws {
        let f = try machine(folder: SyncSample.withCommands); defer { f.cleanUp() }
        #expect(try f.sync.pull(allowCommands: f.digest) == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.withCommands)
        #expect(try f.sync.status().status == .inSync)
    }

    @Test func allowingCommandsDoesNotLiftTheOtherRefusals() throws {
        let f = try machine(folder: SyncSample.withCommands); defer { f.cleanUp() }
        try f.write(SyncSample.terminal, to: f.local)
        #expect(throws: ConfigSyncError.refused(.localChanged, folder: f.remote.path)) { try f.sync.pull(allowCommands: f.digest) }
        #expect(try f.read(f.local) == SyncSample.terminal)
        let saved = try f.sync.pull(force: true, allowCommands: f.digest)
        guard case .pulled(let backup?) = saved else { Issue.record("expected the replaced file to be saved"); return }
        #expect(try f.read(backup) == SyncSample.terminal)
    }

    @Test func aCommandThisMachineAlreadyHasIsNotAskedAboutAgain() throws {
        let f = try machine(local: SyncSample.withCommands, folder: SyncSample.withCommands + "\n[menu]\nitems = [\"open.terminal\"]\n"); defer { f.cleanUp() }
        #expect(try f.sync.pull() == .pulled(backup: nil))
    }

    @Test func aTerminalTheFolderConfigListsAsAnotherKindOfAppIsAskedAbout() throws {
        // A terminal that the config defines itself, and an app with its bundle identifier (in another case: the system finds an app by it whatever the case) and another role: the second would be
        // handed files, which a terminal runs. A built-in terminal listed as another kind of app is refused by the config itself (`ConfigParser`), so there is nothing in it to ask about.
        let relabeled = "[[app]]\nid = \"mine\"\nname = \"Mine\"\nbundle_id = \"com.example.term\"\nrole = \"terminal\"\n\n[[app]]\nid = \"mine-too\"\nname = \"Mine too\"\nbundle_id = \"Com.Example.TERM\"\nrole = \"general\"\n"
        // The config refuses the second as it refuses a built-in terminal's (2026-11-12), and a pull takes no config that is not valid: nothing is pulled.
        let f = try machine(folder: relabeled); defer { f.cleanUp() }
        let error = try #require(#expect(throws: (any Error).self) { try f.sync.pull() })
        #expect("\(error)".contains("a terminal this config adds"), "\(error)")
        #expect(try f.read(f.local) == SyncSample.ghostty)
    }

    @Test func aBuiltInTerminalTheFolderConfigListsAsAnEditorIsLeftOutOfTheConfigAndAnAgentItPutsInTheMenuWhileThePromptsAreOffIsAskedAbout() throws {
        let relabeled = "[[app]]\nid = \"terminal\"\nname = \"Terminal\"\nbundle_id = \"com.apple.terminal\"\nrole = \"editor\"\n"
        #expect(ConfigParser.parse(relabeled).hasErrors && ConfigParser.parse(relabeled).config.apps.isEmpty)
        let f = try machine(local: "[general]\nbypass_permissions = true\nagents = [\"claude\"]\n", folder: "[general]\nbypass_permissions = true\nagents = [\"claude\", \"codex\"]\n"); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        #expect(changes.map(\.line) == [#"[agent.codex] offered with its permission prompts switched off (it is in the menu or the Quick Actions) = "--dangerously-bypass-approvals-and-sandbox""#])
    }

    @Test func aChangedCommandIsAskedAboutAndSaysWhatItWas() throws {
        let f = try machine(local: SyncSample.withCommands, folder: SyncSample.withCommands.replacingOccurrences(of: "/bin/sh", with: "/bin/zsh")); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        #expect(changes.map(\.line) == [#"[[app]] terminal run_args = ["/bin/zsh", "-c", "{command}"] (was ["/bin/sh", "-c", "{command}"])"#])
    }

    @Test func removingCommandsNeedsNoApproval() throws {
        let f = try machine(local: SyncSample.withCommands, folder: SyncSample.ghostty); defer { f.cleanUp() }
        #expect(try f.sync.pull() == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.ghostty)
    }

    @Test func anAgentCommandIsAskedAboutToo() throws {
        let agent = "[general]\nagents = [\"claude\"]\n[agent.claude]\ncommand = \"claude --dangerously-skip-permissions\"\n"
        let f = try machine(folder: agent); defer { f.cleanUp() }
        let changes = try #require(refusal { try f.sync.pull() })
        // The command is listed, and so is what it comes to: the agent is in the menu and starts without its prompts (the flag is typed in its command, and the config does not set the switch).
        #expect(changes.map(\.line) == [#"[agent.claude] command = "claude --dangerously-skip-permissions" (was "claude")"#,
                                        #"[agent.claude] offered with its permission prompts switched off (it is in the menu or the Quick Actions) = "--dangerously-skip-permissions""#])
    }

    @Test func aFirstPullOnAMachineWithoutAConfigAsksOnlyAboutWhatIsCustom() throws {
        // The usual second Mac: nothing local yet. A config that only picks built-in apps and agents pulls without a flag.
        let plain = try SyncFixture(); defer { plain.cleanUp() }
        try plain.write("[general]\nterminal = \"ghostty\"\neditor = \"vscode\"\nagents = [\"claude\", \"codex\"]\n", to: plain.remoteFile)
        try plain.sync.enable(folder: plain.remote.path)
        #expect(try plain.sync.pull() == .pulled(backup: nil))
        // One with a program of its own asks, even though there is nothing to overwrite.
        let custom = try SyncFixture(); defer { custom.cleanUp() }
        try custom.write(SyncSample.withCommands, to: custom.remoteFile)
        try custom.sync.enable(folder: custom.remote.path)
        #expect(refusal { try custom.sync.pull() } != nil)
        #expect(!FileManager.default.fileExists(atPath: custom.local.path))
    }

    @Test func statusAndEnableSayWhatAPullWouldAsk() throws {
        let f = try machine(folder: SyncSample.withCommands); defer { f.cleanUp() }
        let report = try f.sync.status()
        #expect(report.status == .remoteAhead)
        #expect(report.pendingCommands.count == 4)
        // `enable` on a machine that has nothing yet reports the same.
        let fresh = try SyncFixture(); defer { fresh.cleanUp() }
        try fresh.write(SyncSample.withCommands, to: fresh.remoteFile)
        #expect(try fresh.sync.enable(folder: fresh.remote.path).pendingCommands.count == 4)
    }

    @Test func aConfigThatIsNotValidIsRefusedBeforeCommandsAreWeighed() throws {
        let f = try machine(folder: SyncSample.withCommands + "\n[agent.x]\napi_key = \"k\"\n"); defer { f.cleanUp() }
        #expect(throws: ConfigSyncError.self) { try f.sync.pull(allowCommands: f.digest) }
        #expect(try f.read(f.local) == SyncSample.ghostty)
    }
}

@Suite("ConfigSync: a file past the size limit is never read")
struct ConfigSyncOversizeTests {
    /// A valid config with an agent command in it, padded with a comment past the limit: whatever parsed it would list the
    /// command, so the command not being listed shows the file was not parsed.
    private var oversize: String {
        "[agent.mine]\nname = \"Mine\"\ncommand = \"mine --yes\"\n# " + String(repeating: "x", count: ConfigParser.maxBytes) + "\n"
    }

    @Test func aCopyPastTheLimitIsNotReadOrParsed() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(oversize, to: f.remoteFile)
        let report = try f.sync.enable(folder: f.remote.path)
        #expect(report.remote == .tooLarge(bytes: oversize.utf8.count))
        #expect(report.remoteHash == nil, "it was hashed, so it was read")
        #expect(report.pendingCommands.isEmpty, "it was parsed: \(report.pendingCommands.map(\.line))")
        #expect(report.status == .remoteEvicted)
        #expect(report.remoteProblems == [.tooLarge(bytes: oversize.utf8.count)])
        #expect(try f.sync.status() == report)
    }

    @Test func aCopyPastTheLimitIsNeverPulledOrReplaced() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(oversize, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        let size = oversize.utf8.count
        #expect(throws: ConfigSyncError.remoteTooLarge(file: f.remoteFile.path, bytes: size)) { try f.sync.pull(force: true, allowCommands: f.digest) }
        #expect(throws: ConfigSyncError.remoteTooLarge(file: f.remoteFile.path, bytes: size)) { try f.sync.push(force: true) }
        #expect(try f.read(f.local) == SyncSample.ghostty)
        #expect(try f.read(f.remoteFile) == oversize)
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml", "sync.toml"], "a copy of a huge file was made")
        #expect(f.names(in: f.remote) == ["config.toml"])
        #expect(ConfigSyncError.remoteTooLarge(file: "/x/config.toml", bytes: size).description.contains("is never replaced"))
    }

    @Test func theDoctorSaysTheCopyIsTooLargeAndAsksNothingAboutIt() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(oversize, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        let checks = f.sync.doctorChecks()
        let remote = try #require(checks.first { $0.id == .syncRemote })
        #expect(remote.status == .fail)
        #expect(remote.detail?.english().contains("KB") == true && remote.detail?.english().contains("limit") == true)
        #expect(remote.fix?.english().contains("Move the file out of it") == true)
        #expect(!checks.contains { $0.id == .syncCommands }, "the copy was parsed for launch commands")
    }

    @Test func aCopyOfEightMegabytesIsAnsweredAtOnce() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write("[general]\nagents = []\n", to: f.local)
        // Valid config, expensive to parse: eight megabytes of [[app]] tables took ten seconds and hundreds of MB.
        var text = "[general]\nagents = []\n"
        var number = 0
        while text.utf8.count < 8 * 1024 * 1024 {
            text += "[[app]]\nid = \"a-\(number)\"\nname = \"x\"\nbundle_id = \"y\"\n"
            number += 1
        }
        try f.write(text, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        let started = ContinuousClock.now
        let report = try f.sync.status()
        let elapsed = ContinuousClock.now - started
        #expect(report.folderReachable && report.remote == .tooLarge(bytes: text.utf8.count))
        #expect(elapsed < .seconds(3), "status took \(elapsed) for a copy past the limit")
    }

    @Test func aLocalConfigPastTheLimitIsNotReadEither() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(oversize, to: f.local)
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        let report = try f.sync.enable(folder: f.remote.path)
        #expect(report.localHash == nil)
        #expect(report.localProblems == [.tooLarge(bytes: oversize.utf8.count)])
        #expect(report.status != .remoteAhead, "a file that is there reads as one that is not, and a pull writes over it")
        #expect(throws: ConfigSyncError.invalid([.tooLarge(bytes: oversize.utf8.count)], file: f.local.path)) { try f.sync.push(force: true) }
        let why = "is \(oversize.utf8.count / 1024) KB, over the \(ConfigParser.maxBytes / 1024) KB limit for a config"
        #expect(throws: ConfigSyncError.localNotRead(file: f.local.path, why: why)) { try f.sync.pull(force: true, allowCommands: f.digest) }
        #expect(try f.read(f.local) == oversize)
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml", "sync.toml"], "a copy of a huge file was made")
        #expect(try f.read(f.remoteFile) == SyncSample.ghostty)
    }

    @Test func aLocalConfigThatCannotBeReadIsNotAMissingOne() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        try f.write(SyncSample.terminal, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: f.local.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.local.path) }
        try #require(!FileManager.default.isReadableFile(atPath: f.local.path), "running as a user that ignores permissions")
        let report = try f.sync.status()
        #expect(report.status != .remoteAhead, "an unreadable file read as a missing one, which a plain pull writes over with no backup")
        #expect(report.localProblems == [.unreadable(reason: "Permission denied")])
        #expect(throws: ConfigSyncError.self) { try f.sync.pull() }
        #expect(throws: ConfigSyncError.self) { try f.sync.pull(force: true) }
        #expect(throws: ConfigSyncError.self) { try f.sync.push(force: true) }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.local.path)
        #expect(try f.read(f.local) == SyncSample.ghostty, "the file this Mac could not read was written over")
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml", "sync.toml"])
    }
}

@Suite("ConfigSync: the folder, as it is typed and as it is made")
struct ConfigSyncFolderTests {
    @Test("an empty folder is refused, whatever it is made of", arguments: ["", " ", "\t", "  \n"])
    func aBlankFolderIsRefused(text: String) throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        // `--folder "$UNSET_VARIABLE"` is the empty string, which was taken for the current folder.
        #expect(throws: ConfigSyncError.self) { try f.sync.enable(folder: text) }
        #expect(f.sync.settings() == nil)
        #expect(f.names(in: f.paths.configDirectory) == ["config.toml"])
        do { try f.sync.enable(folder: text); Issue.record("enabled") } catch let error as ConfigSyncError {
            #expect(error.description.contains("The folder is empty (is a shell variable unset?)"), "\(error.description)")
        }
    }

    @Test func aFolderUnderTheHomeFolderIsOfferedAMakeParent() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        let home = f.paths.home
        let target = home.appendingPathComponent("Sync/rh")
        try f.sync.enable(folder: "~/Sync/rh")
        let parent = home.appendingPathComponent("Sync").path
        do { try f.sync.push(); Issue.record("pushed") } catch let error as ConfigSyncError {
            #expect(error == .folderUnreachable(target.path, makeParent: parent), "\(error)")
            let text = error.description
            #expect(text.contains("creates the last folder of the path only"), "\(text)")
            #expect(text.contains("`mkdir -p \(ShellQuoting.quote(parent, for: .posix))`"), "\(text)")
        }
        #expect(!FileManager.default.fileExists(atPath: parent), "push made the parent")
        // Once the parent is there, the push makes the last folder.
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: parent), withIntermediateDirectories: true)
        #expect(try f.sync.push() == .pushed(backup: nil, createdFolder: true))
        #expect(try f.read(target.appendingPathComponent("config.toml")) == SyncSample.ghostty)
    }

    @Test func theReportSaysThePushCannotMakeTheFolderBeforeAnyoneTriesIt() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        let parent = f.paths.home.appendingPathComponent("Sync").path
        #expect(try f.sync.enable(folder: "~/Sync/rh").missingParent == .init(makeParent: parent))
        #expect(try f.sync.status().missingParent == .init(makeParent: parent))
        // Outside the home folder there is no `mkdir` to suggest; a folder that is there, or whose parent is, has no problem.
        #expect(try f.sync.enable(folder: f.root.appendingPathComponent("no/such/rh").path).missingParent == .init(makeParent: nil))
        #expect(try f.sync.enable(folder: f.root.appendingPathComponent("new-folder").path).missingParent == nil, "its parent is there: push makes it")
        #expect(try f.sync.enable(folder: f.remote.path).missingParent == nil)
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: parent), withIntermediateDirectories: true)
        #expect(try f.sync.enable(folder: "~/Sync/rh").missingParent == nil)
    }

    @Test func noMakeParentIsOfferedOutsideTheHomeFolderOrInICloudDrivesOwnTree() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        let outside = f.root.appendingPathComponent("elsewhere/rh")
        try f.sync.enable(folder: outside.path)
        do { try f.sync.push(); Issue.record("pushed") } catch let error as ConfigSyncError {
            #expect(error == .folderUnreachable(outside.path, makeParent: nil))
            #expect(!error.description.contains("mkdir") && error.description.contains("Is iCloud Drive on, or the drive mounted?"), "\(error.description)")
        }
        // iCloud Drive's folder is switched on in System Settings, not made by hand.
        try f.sync.enable(folder: nil)
        do { try f.sync.push(); Issue.record("pushed") } catch let error as ConfigSyncError {
            #expect(error == .folderUnreachable(f.sync.defaultFolder.path, makeParent: nil), "\(error)")
        }
    }

    @Test("a folder prints as it was typed", arguments: [
        ("/private/tmp/rh-sync/x", "/private/tmp/rh-sync/x"), ("/private/var/folders/a/../b", "/private/var/folders/b"), ("/tmp/rh-sync//x/./y/", "/tmp/rh-sync/x/y"),
        ("/a/b/../../c", "/c"), ("/..", "/"),
    ])
    func noPrivatePrefixIsRewritten(typed: String, printed: String) throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        #expect(f.sync.resolve(folder: typed).path == printed)
        let home = f.paths.home.path
        #expect(f.sync.resolve(folder: "~").path == home)
        #expect(f.sync.resolve(folder: "~/a/../b/").path == home + "/b")
        let relative = f.sync.resolve(folder: "some/where/../else").path
        #expect(relative == FileManager.default.currentDirectoryPath + "/some/else", "\(relative)")
    }

    @Test func aFolderThatExistsKeepsItsPrivatePrefixInTheReport() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        // `resolvingSymlinksInPath` takes `/private` off again, so the real path is asked of the system.
        let real = try #require(realpath(f.remote.path, nil).map { String(cString: $0) })
        try #require(real.hasPrefix("/private/"), "the temporary folder is not under /private here: \(real)")
        try f.write(SyncSample.ghostty, to: f.local)
        let report = try f.sync.enable(folder: real)
        #expect(report.folder.path == real, "typed \(real), reported \(report.folder.path)")
        #expect(f.sync.settings()?.folder == real)
        #expect(try f.sync.status().folder.path == real)
    }
}

@Suite("ConfigSync: what status reports about a config that would be refused")
struct ConfigSyncProblemTests {
    private func withCommand(_ general: String = "") -> String {
        "[general]\n" + general + "agents = [\"mine\"]\n[agent.mine]\nname = \"Mine\"\ncommand = \"mine --yes\"\n"
    }

    @Test func aLocalConfigWithASyntaxErrorRunsWithTheDefaults() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write("[general\n" + withCommand(), to: f.local)
        try f.write(withCommand(), to: f.remoteFile)
        let report = try f.sync.enable(folder: f.remote.path)
        #expect(report.localRunsWithDefaults)
        // The gate is unchanged: against the defaults the folder's agent command is new, and a pull asks.
        #expect(report.pendingCommands.map(\.line) == ["[agent.mine] command = \"mine --yes\""], "\(report.pendingCommands)")
        #expect(throws: ConfigSyncError.self) { try f.sync.pull(force: true) }
        // A config that reads, with a semantic error, runs as it says; and one that does not exist or is fine is not "defaults".
        try f.write(withCommand("terminal = \"nope\"\n"), to: f.local)
        let semantic = try f.sync.status()
        #expect(!semantic.localRunsWithDefaults && semantic.pendingCommands.isEmpty)
        try FileManager.default.removeItem(at: f.local)
        #expect(!(try f.sync.status().localRunsWithDefaults))
    }
}

@Suite("ConfigSync: a pull is made under the lock of the config")
struct ConfigSyncLockTests {
    /// A Mac whose config is behind the copy in the folder: a pull takes it.
    private func behind() throws -> SyncFixture {
        let f = try SyncFixture()
        try f.write(SyncSample.ghostty, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.remoteFile)
        return f
    }

    @Test func aPullDoesNotReplaceTheConfigWhileAnEditHoldsItsLock() throws {
        let f = try behind(); defer { f.cleanUp() }
        let edit = try FileLock.acquireNow(f.paths.configLockFile, timeout: .zero)
        #expect(edit.isHeld)
        let sync = ConfigSync(paths: f.paths, lockTimeout: .milliseconds(50))
        #expect(throws: ConfigSyncError.configBusy(file: f.paths.configLockFile.path)) { try sync.pull() }
        #expect(try f.read(f.local) == SyncSample.ghostty, "the config was replaced under the edit")
        #expect(f.sync.settings()?.lastSynced == (try f.sync.status().localHash), "nothing was recorded either")
        edit.release()
        #expect(try sync.pull() == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.terminal)
    }

    @Test func aPullWaitsForAnEditThatEndsAndThenLooksAtTheFileAsTheEditLeftIt() throws {
        let f = try behind(); defer { f.cleanUp() }
        let edit = try FileLock.acquireNow(f.paths.configLockFile, timeout: .zero)
        // The edit changes the config before it lets go, as an edit of the window or of an assistant does.
        try f.write(SyncSample.vscode, to: f.local)
        // A thread of its own: the queues of the system are shared with the other tests, which run at the same time and may keep them busy for longer than a pull waits.
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 0.15)
            edit.release()
        }
        let started = ContinuousClock.now
        #expect(throws: ConfigSyncError.refused(.localChanged, folder: f.remote.path)) { try f.sync.pull() }
        #expect(ContinuousClock.now - started >= .milliseconds(100), "it did not wait for the lock")
        #expect(try f.read(f.local) == SyncSample.vscode, "the edit was written over")
    }

    @Test func aLockThatCannotBeTakenStopsThePull() throws {
        let f = try behind(); defer { f.cleanUp() }
        let elsewhere = f.root.appendingPathComponent("not-a-lock")
        try f.write("", to: elsewhere)
        try FileManager.default.createSymbolicLink(at: f.paths.configLockFile, withDestinationURL: elsewhere)
        #expect(throws: ConfigSyncError.lockUnavailable(file: f.paths.configLockFile.path)) { try f.sync.pull() }
        #expect(try f.read(f.local) == SyncSample.ghostty)
    }

    /// What a test of the lock sees from inside the write, in a hook that runs on the thread of the pull.
    private final class Seen: @unchecked Sendable { var lockWasTaken: Bool? }

    @Test func aPullHoldsTheLockUntilTheConfigIsReplaced() throws {
        let f = try behind(); defer { f.cleanUp() }
        let seen = Seen()
        let lock = f.paths.configLockFile
        let sync = ConfigSync(paths: f.paths, beforeRename: { _ in
            do { try FileLock.acquireNow(lock, timeout: .zero).release(); seen.lockWasTaken = true } catch { seen.lockWasTaken = false }
        })
        #expect(try sync.pull() == .pulled(backup: nil))
        #expect(seen.lockWasTaken == false, "another process could take the lock in the middle of the write")
        #expect(try FileLock.acquireNow(lock, timeout: .zero).isHeld, "the lock was kept after the pull")
    }

    @Test func aMacWithoutAConfigHasNothingToLockAndMakesNoLock() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.remoteFile)
        try f.sync.enable(folder: f.remote.path)
        #expect(try f.sync.pull() == .pulled(backup: nil))
        #expect(try f.read(f.local) == SyncSample.ghostty)
        #expect(!FileManager.default.fileExists(atPath: f.paths.configLockFile.path), "a lock was made for a config that was not there")
    }

    @Test func theLockIsLetGoOfWhenThePullEndsInEitherWay() throws {
        let f = try behind(); defer { f.cleanUp() }
        try f.write(SyncSample.vscode, to: f.local)
        #expect(throws: ConfigSyncError.self) { try f.sync.pull() }
        let after = try FileLock.acquireNow(f.paths.configLockFile, timeout: .zero)
        #expect(after.isHeld, "a refused pull kept the lock")
        after.release()
        let outcome = try f.sync.pull(force: true)
        if case .pulled = outcome {} else { Issue.record("not pulled: \(outcome)") }
        let again = try FileLock.acquireNow(f.paths.configLockFile, timeout: .zero)
        #expect(again.isHeld, "a pull that was made kept the lock")
        again.release()
    }
}

@Suite("ConfigSync: a process that a test started cannot change the real home")
struct ConfigSyncRealHomeTests {
    /// A home that the test names as the real one, a config in it, and a folder elsewhere to sync with.
    private struct Machine {
        let root: URL
        let home: URL
        let paths: RHPaths
        let elsewhere: URL
        var local: URL { paths.configFile }
        var tester: [String: String] { ["RH_NO_UI": "1"] }

        init() throws {
            root = try makeTemporaryDirectory()
            home = root.appendingPathComponent("home")
            elsewhere = root.appendingPathComponent("elsewhere")
            paths = RHPaths(environment: [:], home: home)
            try FileManager.default.createDirectory(at: paths.configDirectory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        }

        func cleanUp() { try? FileManager.default.removeItem(at: root) }
        func sync(_ environment: [String: String]) -> ConfigSync { ConfigSync(paths: paths, environment: environment, realHome: home) }
        /// The same sync as a person runs it, for what the test sets up.
        var person: ConfigSync { sync([:]) }
        func write(_ text: String, to file: URL) throws { try text.write(to: file, atomically: true, encoding: .utf8) }
        func read(_ file: URL) throws -> String { try String(contentsOf: file, encoding: .utf8) }
        var syncStateExists: Bool { FileManager.default.fileExists(atPath: paths.syncStateFile.path) }

        func refused(_ body: () throws -> Void) -> String? {
            do { try body() } catch ConfigSyncError.writeFailed(let reason) { return reason } catch { Issue.record("a different error: \(error)") }
            return nil
        }
    }

    @Test func enableAndDisableChangeNothingInTheRealHome() throws {
        let m = try Machine(); defer { m.cleanUp() }
        let reason = try #require(m.refused { try m.sync(m.tester).enable(folder: m.elsewhere.path) })
        #expect(reason.contains("RH_NO_UI") && reason.contains("RH_HOME"), Comment(rawValue: reason))
        #expect(!m.syncStateExists)
        try m.person.enable(folder: m.elsewhere.path)
        #expect(m.refused { try m.sync(m.tester).disable() } != nil)
        #expect(m.syncStateExists, "the settings were removed from the real home")
    }

    @Test func aPullChangesNothingInTheRealHome() throws {
        let m = try Machine(); defer { m.cleanUp() }
        try m.write(SyncSample.ghostty, to: m.local)
        try m.person.enable(folder: m.elsewhere.path)
        try m.person.push()
        try m.write(SyncSample.terminal, to: m.elsewhere.appendingPathComponent("config.toml"))
        let settings = try m.read(m.paths.syncStateFile)
        #expect(m.refused { try m.sync(m.tester).pull() } != nil)
        #expect(try m.read(m.local) == SyncSample.ghostty && (try m.read(m.paths.syncStateFile)) == settings)
        #expect(!FileManager.default.fileExists(atPath: m.paths.configLockFile.path), "the lock was made in the real home")
    }

    @Test func aPullOfAMacWithoutAConfigChangesNothingEither() throws {
        let m = try Machine(); defer { m.cleanUp() }
        try m.write(SyncSample.ghostty, to: m.elsewhere.appendingPathComponent("config.toml"))
        try m.person.enable(folder: m.elsewhere.path)
        #expect(m.refused { try m.sync(m.tester).pull() } != nil)
        #expect(!FileManager.default.fileExists(atPath: m.local.path))
    }

    @Test func aConfigThatIsALinkOutOfTheHomeDoesNotLetAPullChangeTheRealHome() throws {
        let m = try Machine(); defer { m.cleanUp() }
        let kept = m.elsewhere.appendingPathComponent("dotfiles-config.toml")
        try m.write(SyncSample.ghostty, to: kept)
        try FileManager.default.createSymbolicLink(at: m.local, withDestinationURL: kept)
        let remote = m.root.appendingPathComponent("remote")
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        try m.person.enable(folder: remote.path)
        try m.person.push()
        try m.write(SyncSample.terminal, to: remote.appendingPathComponent("config.toml"))
        #expect(m.refused { try m.sync(m.tester).pull() } != nil)
        #expect(try m.read(kept) == SyncSample.ghostty, "the file the link leads to was replaced")
    }

    @Test func aPushChangesNothingInTheRealHomeAndSendsNoCopyBeforeTheRecordOfItCanBeKept() throws {
        let m = try Machine(); defer { m.cleanUp() }
        try m.write(SyncSample.ghostty, to: m.local)
        let theirs = m.root.appendingPathComponent("theirs")
        try m.person.enable(folder: theirs.path)
        #expect(m.refused { try m.sync(m.tester).push() } != nil)
        #expect(!FileManager.default.fileExists(atPath: theirs.path), "the folder was made before the record could be kept")
    }

    /// The folder to sync with is in the home that the test names as the real one, and the config is not.
    @Test func aPushDoesNotMakeAFolderOrWriteACopyInTheRealHome() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        try f.write(SyncSample.ghostty, to: f.local)
        let guarded = ConfigSync(paths: f.paths, environment: ["RH_NO_UI": "1"], realHome: f.remote)
        let made = f.remote.appendingPathComponent("new", isDirectory: true)
        try f.sync.enable(folder: made.path)
        #expect(throws: ConfigSyncError.self) { try guarded.push() }
        #expect(!FileManager.default.fileExists(atPath: made.path), "the folder was made in the real home")
        try f.sync.enable(folder: f.remote.path)
        #expect(throws: ConfigSyncError.self) { try guarded.push() }
        #expect(!FileManager.default.fileExists(atPath: f.remoteFile.path), "the copy was written in the real home")
    }

    /// The config is a link into the home that the test names as the real one: replacing the file it leads to changes that home.
    @Test func aPullDoesNotReplaceTheFileAConfigLinkLeadsToInTheRealHome() throws {
        let f = try SyncFixture(); defer { f.cleanUp() }
        let home = f.root.appendingPathComponent("home")
        let kept = home.appendingPathComponent("dotfiles/config.toml")
        try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        try f.write(SyncSample.ghostty, to: kept)
        try FileManager.default.createSymbolicLink(at: f.local, withDestinationURL: kept)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(SyncSample.terminal, to: f.remoteFile)
        let guarded = ConfigSync(paths: f.paths, environment: ["RH_NO_UI": "1"], realHome: home)
        #expect(throws: ConfigSyncError.self) { try guarded.pull() }
        #expect(try f.read(kept) == SyncSample.ghostty, "the file in the real home was replaced")
    }

    @Test func aTrialHomeAHomeThatIsNotTheRealOneAndAPersonAreNotStopped() throws {
        let m = try Machine(); defer { m.cleanUp() }
        try m.write(SyncSample.ghostty, to: m.local)
        // A test that means to write has a trial home.
        let trial = m.tester.merging(["RH_HOME": m.home.path]) { $1 }
        try m.sync(trial).enable(folder: m.elsewhere.path)
        try m.sync(trial).push()
        try m.write(SyncSample.terminal, to: m.elsewhere.appendingPathComponent("config.toml"))
        #expect(try m.sync(trial).pull() == .pulled(backup: nil))
        #expect(try m.read(m.local) == SyncSample.terminal)
        // A person has no RH_NO_UI.
        #expect(try m.sync([:]).disable())
        // A config folder that is not in the real home is the test's own.
        let other = try SyncFixture(); defer { other.cleanUp() }
        try other.write(SyncSample.ghostty, to: other.local)
        let guarded = ConfigSync(paths: other.paths, environment: m.tester, realHome: m.home)
        try guarded.enable(folder: other.remote.path)
        try guarded.push()
        #expect(try other.read(other.remoteFile) == SyncSample.ghostty)
    }
}
