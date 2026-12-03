import Foundation
import Testing
import RightHereCore
import RightHereKit

extension CLITests {
    @Test func menuExplainSaysWhatTheMenuLeavesOutAndTheMenuItselfIsUnchanged() throws {
        let rh = try RH(config: "[general]\nagents = []\n[menu]\nitems = [\"open.app.ghost\", \"agents\", \"copy-path\"]\n" + Self.ghostEditor); defer { rh.cleanUp() }
        let folder = rh.configDirectory.path
        let plain = try rh.run(["menu", "--container", folder])
        #expect(plain.status == 0 && !plain.standardOutput.contains("Left out"), "--explain is the only thing that adds the block")
        let explained = try rh.run(["menu", "--container", folder, "--explain"])
        #expect(explained.status == 0, "\(explained.standardError)")
        #expect(explained.standardOutput.hasPrefix(plain.standardOutput.trimmingCharacters(in: .newlines)), "the menu comes first, as it is")
        let text = explained.standardOutput
        #expect(text.contains("\nLeft out of this menu:\n  Open in Ghost: Ghost is not installed.\n  Agents: none is enabled; general.agents lists none."), "\(text)")
        // JSON keeps its old shape (an array of entries) unless --explain asks for the notes.
        #expect(try rh.run(["menu", "--container", folder, "--json"]).json is [Any])
        let json = try #require(try rh.run(["menu", "--container", folder, "--explain", "--json"]).json as? [String: Any])
        #expect(json["menu"] is [Any])
        let notes = try #require(json["notes"] as? [[String: Any]])
        #expect(notes.contains { $0["kind"] as? String == "leftOut" && $0["entry"] as? String == "Open in Ghost" })
    }

    @Test func anEmptyMenuIsSaidWithAHintAndExplainedWithItsReasons() throws {
        let rh = try RH(config: "[general]\nagents = []\n[copy_path]\nstyles = []\n[menu]\nitems = [\"agents\", \"presets\", \"agents-more\", \"copy-path\"]\n"); defer { rh.cleanUp() }
        let plain = try rh.run(["menu", "--container", rh.configDirectory.path])
        #expect(plain.standardOutput.contains("(empty: `rh menu --explain` says why each entry is left out)"), "\(plain.standardOutput)")
        let explained = try rh.run(["menu", "--container", rh.configDirectory.path, "--explain"]).standardOutput
        #expect(explained.contains("  Agents: none is enabled; general.agents lists none.") && explained.contains("  Copy Path: copy_path.styles lists no style."), "\(explained)")
        // And the config check says the same, as a warning that `--strict` turns into a failure.
        let validate = try rh.run(["config", "validate"])
        #expect(validate.status == 0)
        #expect(validate.standardOutput.contains("warning: config.toml [menu]: the Finder menu would be empty for a folder: Agents: none is enabled; general.agents lists none; Copy Path: copy_path.styles lists no style"), "\(validate.standardOutput)")
        #expect(try rh.run(["config", "validate", "--strict"]).status == 1)
        let json = try #require(try rh.run(["config", "validate", "--json"]).json as? [String: Any])
        #expect((json["diagnostics"] as? [[String: Any]])?.contains { $0["path"] as? String == "menu" } == true)
        // The doctor has a row for it; a healthy config has none and validates clean.
        let doctor = try #require(try rh.run(["doctor", "--json"]).json as? [String: Any])
        let row = try #require((doctor["checks"] as? [[String: Any]])?.first { $0["id"] as? String == "finder.menu" })
        #expect(row["status"] as? String == "warn")
        let healthy = try RH(config: "[general]\nterminal = \"terminal\"\n"); defer { healthy.cleanUp() }
        #expect(try healthy.run(["config", "validate", "--strict"]).status == 0)
        // An empty list of entries is a warning of the parser's already; the menu check does not say it a second time.
        let listless = try RH(config: "[menu]\nitems = []\n"); defer { listless.cleanUp() }
        let listlessJSON = try #require(try listless.run(["config", "validate", "--json"]).json as? [String: Any])
        let messages = (listlessJSON["diagnostics"] as? [[String: Any]])?.compactMap { $0["message"] as? String } ?? []
        #expect(messages.filter { $0.contains("Finder menu") }.count == 1, "\(messages)")
    }

    @Test func aFolderMenuNeedsAFolderGivenAsContainer() throws {
        // `rh menu --origin container <folder>` printed "Menu for the folder ?": the path is a selection, not the folder.
        let rh = try RH(); defer { rh.cleanUp() }
        let folder = rh.configDirectory.path
        let asPath = try rh.run(["menu", "--origin", "container", folder])
        #expect(asPath.status != 0 && asPath.standardError.contains("needs --container <folder>"), "\(asPath.standardError)")
        #expect(!asPath.standardOutput.contains("Menu for the folder ?"))
        let none = try rh.run(["menu", "--origin", "container"])
        #expect(none.status != 0 && none.standardError.contains("needs --container <folder>"), "\(none.standardError)")
        #expect(try rh.run(["menu", "--origin", "container", "--container", folder]).status == 0)
        // `--container` is the folder being viewed: a file there is refused, and the way to preview a selection is named.
        let file = rh.configDirectory.appendingPathComponent("a-file.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let asFile = try rh.run(["menu", "--container", file.path])
        #expect(asFile.status != 0 && asFile.standardError.contains("is a file") && asFile.standardError.contains("as a path"), "\(asFile.standardError)")
        #expect(try rh.run(["menu", "--", file.path]).status == 0)
    }

    @Test func underATrialHomeTheDoctorSaysSoOnStandardErrorAndItsJSONStaysADocument() throws {
        // `rh doctor` mixes this home's files (config, log, runner script) with the system-wide extension registration, which a
        // reader of the rows cannot tell apart unless the report says that RH_HOME is active.
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let json = try rh.run(["doctor", "--json"])
        #expect(json.json as? [String: Any] != nil, "standard output is not one JSON document: \(json.standardOutput.prefix(200))")
        #expect(json.standardError.contains("RH_HOME is set") && json.standardError.contains(home.path), "\(json.standardError)")
        let text = try rh.run(["doctor"])
        #expect(text.standardError.contains("RH_HOME is set") && !text.standardOutput.contains("RH_HOME"))
    }

    @Test func aFirstInstallWritesEverythingUnderTheTrialHomeAndTheServicesFollowTheNewConfig() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let install = try rh.run(["setup"])
        #expect(install.status == 0, "\(install.standardError)")
        let manager = FileManager.default
        #expect(manager.fileExists(atPath: home.appendingPathComponent(".config/right-here/config.toml").path))
        #expect(manager.fileExists(atPath: home.appendingPathComponent("Library/Application Scripts/com.boyugou.righthere.FinderExtension/rh-run").path))
        #expect((try? manager.destinationOfSymbolicLink(atPath: home.appendingPathComponent(".local/bin/rh").path)) != nil)
        let services = try manager.contentsOfDirectory(atPath: home.appendingPathComponent("Library/Services").path).filter { $0.hasPrefix("Right Here - ") }
        #expect(!services.isEmpty)
        // The doctor compares the installed Services with what the config just written asks for. If
        // they were built from the config as it was before `rh setup` created it, agents would be missing.
        let doctor = try #require(try rh.run(["doctor", "--json"]).json as? [String: Any])
        let checks = try #require(doctor["checks"] as? [[String: Any]])
        let servicesCheck = try #require(checks.first { $0["id"] as? String == "services" })
        #expect(servicesCheck["status"] as? String == "ok", "\(servicesCheck)")
    }

    @Test func uninstallUnderATrialHomeRemovesItsFilesAndLeavesTheSystemWideExtensionAlone() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        #expect(try rh.run(["setup"]).status == 0)
        let result = try rh.run(["uninstall"])
        #expect(result.status == 0)
        #expect(result.standardOutput.contains("left alone"))
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Application Scripts/com.boyugou.righthere.FinderExtension/rh-run").path))
        let remaining = (try? FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent("Library/Services").path)) ?? []
        #expect(remaining.filter { $0.hasPrefix("Right Here - ") }.isEmpty)
    }

    @Test func uninstallKeepsGoingAfterAFailedStepAndSaysWhatFailed() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        #expect(try rh.run(["setup"]).status == 0)
        // A runner script that cannot be removed (its folder is read-only) must not keep the Services installed.
        let scripts = home.appendingPathComponent("Library/Application Scripts/com.boyugou.righthere.FinderExtension")
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: scripts.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scripts.path) }
        let result = try rh.run(["uninstall"])
        #expect(result.status == 1, "status \(result.status)")
        #expect(result.standardError.contains("runner script"))
        let remaining = (try? FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent("Library/Services").path)) ?? []
        #expect(remaining.filter { $0.hasPrefix("Right Here - ") }.isEmpty, "the Services were left installed")
    }

    @Test func uninstallRemovesTheCommandLinkItMadeAndLeavesSomeoneElsesAlone() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let link = home.appendingPathComponent(".local/bin/rh")
        #expect(try rh.run(["setup"]).status == 0)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
        let ours = try rh.run(["uninstall"])
        #expect(ours.standardOutput.contains("Removed the command link"))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == nil, "its own link should be gone")

        // A link to some other program that happens to be called rh is not Right Here's to remove.
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/bin/ls")
        let foreign = try rh.run(["uninstall"])
        #expect(foreign.standardOutput.contains("Left the command link alone"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "/bin/ls")
    }

    @Test func aRealFileAtTheCommandLinkMakesSetupReportAProblemButFinishTheRest() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".local/bin"), withIntermediateDirectories: true)
        try "mine".write(to: home.appendingPathComponent(".local/bin/rh"), atomically: true, encoding: .utf8)
        let result = try rh.run(["setup"])
        #expect(result.status == 1)
        #expect(result.standardOutput.contains("Command link: failed") && result.standardOutput.contains("left alone"), "\(result.standardOutput)")
        #expect(result.standardError.contains("Finished with 1 problem(s)"), "\(result.standardError)")
        #expect(try String(contentsOf: home.appendingPathComponent(".local/bin/rh"), encoding: .utf8) == "mine")
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent(".config/right-here/config.toml").path), "the other steps still ran")
    }

    /// A terminal that cannot be installed (its bundle id does not exist), so a probe aimed at it can never start a
    /// window or send an Apple event, even if the guard that is being tested regresses.
    static let ghostTerminal = """
    [[app]]
    id = "ghost"
    name = "Ghost"
    bundle_id = "com.example.right-here-test-never-installed"
    role = "terminal"
    """

    @Test func aProbeRequestThatWasLeftBehindIsRemovedAndNothingRuns() throws {
        let rh = try RH(config: Self.ghostTerminal); defer { rh.cleanUp() }
        let marker = rh.configDirectory.appendingPathComponent(".probe")
        try "launch".write(to: marker, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3_600)], ofItemAtPath: marker.path)
        let result = try rh.run(["probe", "launch", "ghost", "--from-extension"])
        #expect(result.status == 0, "\(result.standardError)")
        #expect(result.standardOutput.isEmpty, "the probe ran: \(result.standardOutput)")
        #expect(!FileManager.default.fileExists(atPath: marker.path), "a stale request must not stay behind")
        let log = rh.configDirectory.appendingPathComponent("logs/rh.log")
        #expect(!((try? String(contentsOf: log, encoding: .utf8)) ?? "").contains("probe launch"))
        // And with no request at all there is nothing to run either.
        #expect(try rh.run(["probe", "automation", "ghost", "--from-extension"]).standardOutput.isEmpty)
    }

    @Test func aDanglingSymlinkDoesNotBlockANewFileForever() throws {
        // `then = "nothing"`: the default would reveal the new file, which opens a Finder window while the tests run.
        let rh = try RH(config: "[new_file]\nthen = \"nothing\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("untitled.txt").path, withDestinationPath: "/nowhere/at/all")
        let result = try rh.run(["run", "new-file.txt", "--container", folder.path])
        #expect(result.status == 0, "\(result.standardError)")
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("untitled 2.txt").path))
    }

    @Test func theTroubleshootingGuideIsServedByTheCommandLine() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let listing = try rh.run(["docs"]).standardOutput
        #expect(listing.contains("troubleshooting"))
        let guide = try rh.run(["docs", "troubleshooting"])
        #expect(guide.status == 0)
        #expect(guide.standardOutput.contains("rh doctor"))
        #expect(guide.standardOutput.contains("tccutil reset AppleEvents"))
        #expect(try rh.run(["docs", "nonsense"]).status != 0)
        #expect(try rh.run(["docs", "troubleshoot"]).standardError.contains("Did you mean \"troubleshooting\"?"))
    }

    @Test func probeLaunchRefusesAnUnknownTerminal() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let result = try rh.run(["probe", "launch", "no-such-terminal"])
        #expect(result.status != 0)
        #expect(result.standardError.contains("Unknown terminal"))
    }

    @Test func aProbeRequestedByTheExtensionRunsOnceAndAnythingAfterItDoesNothing() throws {
        let rh = try RH(config: Self.ghostTerminal); defer { rh.cleanUp() }
        let marker = rh.configDirectory.appendingPathComponent(".probe")
        try "launch".write(to: marker, atomically: true, encoding: .utf8)
        // The ghost terminal is never installed, so this opens nothing and sends no Apple event.
        let first = try rh.run(["probe", "launch", "ghost", "--from-extension"])
        #expect(first.status == 1)
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        let log = rh.configDirectory.appendingPathComponent("logs/rh.log")
        let logged = try String(contentsOf: log, encoding: .utf8)
        #expect(logged.contains("probe launch: "))
        let second = try rh.run(["probe", "launch", "ghost", "--from-extension"])
        #expect(second.status == 0)
        #expect(try String(contentsOf: log, encoding: .utf8) == logged)
    }

    @Test func menuJSONIsAnArrayOfNodes() throws {
        let rh = try RH(config: "[menu]\nitems = [\"copy-path\"]\n"); defer { rh.cleanUp() }
        let result = try rh.run(["menu", "--container", "/tmp", "--json"])
        let nodes = try #require(result.json as? [[String: Any]])
        #expect(nodes.count == 1)
        #expect(nodes[0]["title"] as? String == "Copy Path")
    }

    @Test func aMenuPreviewOfAPathThatIsNotThereIsRefusedLikeARun() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let result = try rh.run(["menu", "--", "/definitely/not/here"])
        #expect(result.status == 1)
        #expect(result.standardError.contains("does not exist"))
    }

    @Test func menuCanBePreviewedInAnotherLanguage() throws {
        let rh = try RH(config: "[menu]\nitems = [\"copy-path\"]\n"); defer { rh.cleanUp() }
        let text = try rh.run(["menu", "--container", "/tmp", "--language", "de"]).standardOutput
        #expect(text.contains("Pfad kopieren"))
    }

    @Test func theQuickStartIsTheFirstTopicAndTheMCPGuideNamesEveryTool() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let listing = try rh.run(["docs"]).standardOutput.split(separator: "\n").map(String.init)
        #expect(listing.first == "Topics:" && listing.dropFirst().first?.hasPrefix("  start") == true, "\(listing.prefix(3))")
        let start = try rh.run(["docs", "start"]).standardOutput
        #expect(start.contains("rh setup") && start.contains("rh doctor") && start.contains("rh menu"), Comment(rawValue: start))
        #expect(!start.contains("rh init") && !start.contains("rh install"), "the quick start names the one command: \(start)")
        let mcp = try rh.run(["docs", "mcp"])
        #expect(mcp.status == 0 && mcp.standardOutput.contains("claude mcp add right-here -- rh mcp"), Comment(rawValue: mcp.standardError))
        for tool in ["right_here_run", "right_here_docs", "right_here_bookmarks", "right_here_worktree"] {
            #expect(mcp.standardOutput.contains("`\(tool)`"), "docs mcp does not name \(tool)")
        }
        let help = try rh.run(["--help"]).standardOutput
        #expect(help.contains("rh setup") && help.contains("rh doctor") && help.contains("rh docs start"), Comment(rawValue: help))
    }
}
