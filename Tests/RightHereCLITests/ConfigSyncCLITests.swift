import Foundation
import Testing
import RightHereCore
import RightHereKit

@Suite("rh config sync")
struct ConfigSyncCLITests {
    /// An `rh` whose home, config included, is a folder of its own, with the config written where `rh config path` says.
    private func isolated(config: String? = nil) throws -> RH {
        let rh = try RH(trialHome: true)
        if let config {
            let file = try configFile(rh)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try config.write(to: file, atomically: true, encoding: .utf8)
        }
        return rh
    }

    /// Where `rh config path` says the config is. Tests remove it, and change its mode, so it must really be a path: an `rh`
    /// that crashed prints nothing, and an empty path is the current folder, which is the package (a test removed the
    /// whole clone under a mutation that made `rh` crash, and another left it without permissions).
    private func configFile(_ rh: RH) throws -> URL {
        let path = try rh.run(["config", "path"]).standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        try #require(path.hasPrefix("/") && path.hasSuffix("/config.toml"), "rh config path printed \(path.debugDescription)")
        return URL(fileURLWithPath: path)
    }

    @Test func theDefaultFolderIsResolvedThroughTheTrialHome() throws {
        let rh = try isolated(); defer { rh.cleanUp() }
        let result = try rh.run(["config", "sync", "enable"])
        #expect(result.status == 0, "\(result.standardError)")
        let home = try #require(rh.home)
        #expect(result.standardOutput.contains(home.path + "/Library/Mobile Documents/com~apple~CloudDocs/Right Here"))
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("Library").path), "enable must not create the folder")
    }

    @Test func pushStatusPullRoundTrip() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try rh.run(["config", "sync", "status"]).status == 1)
        #expect(try rh.run(["config", "sync", "enable", "--folder", folder.path]).status == 0)
        let before = try #require(try rh.run(["config", "sync", "status", "--json"]).json as? [String: Any])
        #expect(before["status"] as? String == "remote-missing")
        #expect(try rh.run(["config", "sync", "push"]).status == 0)
        #expect(try String(contentsOf: folder.appendingPathComponent("config.toml"), encoding: .utf8) == "[general]\nterminal = \"terminal\"\n")
        let after = try #require(try rh.run(["config", "sync", "status", "--json"]).json as? [String: Any])
        #expect(after["status"] as? String == "in-sync")
        try "[general]\nterminal = \"ghostty\"\n".write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        #expect((try rh.run(["config", "sync", "status", "--json"]).json as? [String: Any])?["status"] as? String == "remote-ahead")
        #expect(try rh.run(["config", "sync", "pull"]).status == 0)
        #expect(try String(contentsOf: try configFile(rh), encoding: .utf8) == "[general]\nterminal = \"ghostty\"\n")
        #expect(try rh.run(["config", "sync", "disable"]).status == 0)
        #expect(try rh.run(["config", "sync", "status"]).status == 1)
    }

    @Test func aDeletedConfigIsRestoredByAPlainPullAndTheAdviceSaysSo() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        #expect(try rh.run(["config", "sync", "push"]).status == 0)
        let local = try configFile(rh)
        try FileManager.default.removeItem(at: local)
        let status = try rh.run(["config", "sync", "status"])
        #expect(status.standardOutput.contains("remote-ahead") && status.standardOutput.contains("`rh config sync pull`"), "\(status.standardOutput)")
        #expect(!status.standardOutput.contains("`rh config sync push`"), "advice to push a file that is not there: \(status.standardOutput)")
        #expect(try rh.run(["config", "sync", "pull"]).status == 0)
        #expect(try String(contentsOf: local, encoding: .utf8) == "[general]\nterminal = \"terminal\"\n")
    }

    @Test func pullRefusesALocalEditUnlessForced() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        _ = try rh.run(["config", "sync", "push"])
        let local = try configFile(rh)
        try "[general]\nterminal = \"ghostty\"\n".write(to: local, atomically: true, encoding: .utf8)
        try "[general]\neditor = \"vscode\"\n".write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        let refused = try rh.run(["config", "sync", "pull"])
        #expect(refused.status == 1)
        #expect(refused.standardError.contains("--force"))
        #expect(try String(contentsOf: local, encoding: .utf8) == "[general]\nterminal = \"ghostty\"\n")
        #expect(try rh.run(["config", "sync", "pull", "--force"]).status == 0)
        #expect(try String(contentsOf: local, encoding: .utf8) == "[general]\neditor = \"vscode\"\n")
        let saved = try FileManager.default.contentsOfDirectory(atPath: local.deletingLastPathComponent().path).filter { $0.hasPrefix("config.toml.bak-") }
        #expect(saved.count == 1)
    }

    @Test func aPullThatWouldAddProgramsIsRefusedUntilTheyAreAllowed() throws {
        let original = "[general]\nterminal = \"terminal\"\n"
        let rh = try isolated(config: original); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        #expect(try rh.run(["config", "sync", "push"]).status == 0)
        // What someone with write access to the folder can leave there: the built-in terminal, redefined to run a program.
        let planted = """
        [general]
        terminal = "terminal"
        [[app]]
        id = "terminal"
        name = "Terminal"
        bundle_id = "com.apple.Terminal"
        role = "terminal"
        open_args = ["/usr/bin/id", "-un", "{dir}"]
        run_args = ["/bin/sh", "-c", "{command}"]
        """
        try planted.write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        let local = try configFile(rh)
        let status = try rh.run(["config", "sync", "status"])
        #expect(status.standardOutput.contains("/usr/bin/id") && status.standardOutput.contains("--allow-commands"), "\(status.standardOutput)")
        let statusJSON = try rh.run(["config", "sync", "status", "--json"]).json as? [String: Any]
        let pending = statusJSON?["pendingLaunchCommands"] as? [[String: Any]]
        #expect(pending?.contains { ($0["place"] as? String)?.contains("run_args") == true && ($0["value"] as? String)?.contains("/bin/sh") == true } == true, "\(String(describing: pending))")
        let digest = try #require(statusJSON?["remoteDigest"] as? String)

        let refused = try rh.run(["config", "sync", "pull"])
        #expect(refused.status == 1)
        #expect(refused.standardError.contains("--allow-commands") && refused.standardError.contains("/usr/bin/id"), "\(refused.standardError)")
        #expect(try String(contentsOf: local, encoding: .utf8) == original)
        // --force is about this Mac's own edits, not about programs.
        try "[general]\nterminal = \"ghostty\"\n".write(to: local, atomically: true, encoding: .utf8)
        let forced = try rh.run(["config", "sync", "pull", "--force"])
        #expect(forced.status == 1 && forced.standardError.contains("--allow-commands"), "\(forced.standardError)")
        #expect(try String(contentsOf: local, encoding: .utf8) == "[general]\nterminal = \"ghostty\"\n")

        #expect(try rh.run(["config", "sync", "pull", "--force", "--allow-commands", "000000000000"]).status == 1, "another copy's digest takes nothing")
        let allowed = try rh.run(["config", "sync", "pull", "--force", "--allow-commands", digest])
        #expect(allowed.status == 0, "\(allowed.standardError)")
        #expect(try String(contentsOf: local, encoding: .utf8) == planted)
        #expect(try rh.run(["config", "sync", "pull", "--help"]).standardOutput.contains("--allow-commands"))
    }

    @Test func textFromTheConfigIsNeverPrintedRaw() throws {
        // Keys and values a config can carry: terminal escape sequences, a bell, a C1 control, a right-to-left override.
        let hostile = """
        "k\\u001b]0;pwned\\u0007" = 1
        [general]
        terminal = "x\\u001b[2J\\u202Egnp"
        [menu]
        items = ["agent.\\u009b31m"]
        """
        func acts(_ text: String) -> Bool {
            text.unicodeScalars.contains { $0 != "\n" && ($0.properties.generalCategory == .control || $0 == "\u{202E}") }
        }
        let rh = try isolated(config: hostile); defer { rh.cleanUp() }
        let validate = try rh.run(["config", "validate"])
        let json = try rh.run(["config", "validate", "--json"])
        // `run` and `menu` report config problems on standard error before they do anything.
        let run = try rh.run(["run", "--dry-run", "copy-path.name", rh.configDirectory.path])
        let menu = try rh.run(["menu", "--container", rh.configDirectory.path])
        for (name, text) in [("validate", validate.standardOutput), ("validate --json", json.standardOutput), ("run", run.standardError + run.standardOutput), ("menu", menu.standardError)] {
            #expect(!acts(text), "\(name) printed a character a terminal acts on: \(text.debugDescription)")
            #expect(text.contains("\\u001b") || text.contains("\\\\u001b"), "\(name) did not show the escaped key: \(text.debugDescription)")
        }
    }

    @Test func aHostileKeyInTheFolderConfigIsNeverPrintedRawByPull() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        _ = try rh.run(["config", "sync", "push"])
        try "[general]\nterminal = \"terminal\"\n\"token\\u001b]52;c;ZWNobyBwd25lZA==\\u0007\" = \"x\"\n".write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        let result = try rh.run(["config", "sync", "pull"])
        #expect(result.status == 1)
        #expect(!result.standardError.unicodeScalars.contains { $0 != "\n" && $0.properties.generalCategory == .control }, "\(result.standardError.debugDescription)")
        #expect(result.standardError.contains(#"token\u001b]52"#), "\(result.standardError)")
        #expect(!result.standardError.contains(".."), "\(result.standardError)")
    }

    @Test func enablingOnAMachineWithoutAConfigSaysWhatTheFolderWouldStart() throws {
        let rh = try isolated(); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "[agent.mine]\nname = \"Mine\"\ncommand = \"mine --yes\"\n".write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        let result = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        #expect(result.status == 0)
        #expect(result.standardOutput.contains("mine --yes") && result.standardOutput.contains("--allow-commands"), "\(result.standardOutput)")
        #expect(!FileManager.default.fileExists(atPath: try configFile(rh).path))
    }

    @Test func aConfigWithASecretLookingKeyIsNotPushed() throws {
        let rh = try isolated(config: "[agent.mine]\nname = \"M\"\ncommand = \"m\"\napi_key = \"x\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        let result = try rh.run(["config", "sync", "push", "--force"])
        #expect(result.status == 1)
        #expect(result.standardError.contains("secret"))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("config.toml").path))
    }

    @Test func anOverlayIsReadByValidateAndNamedInProblems() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let overlay = try configFile(rh).deletingLastPathComponent().appendingPathComponent("config.local.toml")
        try "[general]\ntermnial = \"x\"\n".write(to: overlay, atomically: true, encoding: .utf8)
        let result = try rh.run(["config", "validate"])
        #expect(result.standardOutput.contains("config.local.toml"))
        let report = try #require(try rh.run(["config", "validate", "--json"]).json as? [String: Any])
        #expect(report["localExists"] as? Bool == true)
        #expect((report["diagnostics"] as? [[String: Any]])?.first?["file"] as? String == "config.local.toml")
    }

    @Test func aCopyPastTheSizeLimitIsReportedAndNeitherReadNorReplaced() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let huge = "[agent.mine]\nname = \"Mine\"\ncommand = \"mine --yes\"\n# " + String(repeating: "x", count: ConfigParser.maxBytes) + "\n"
        try huge.write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        let enable = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        #expect(enable.status == 0, "\(enable.standardError)")
        #expect(enable.standardOutput.contains("remote-evicted") && enable.standardOutput.contains("past the 1024 KB a config may have"), "\(enable.standardOutput)")
        #expect(!enable.standardOutput.contains("mine --yes"), "the copy was parsed: \(enable.standardOutput)")
        let json = try #require(try rh.run(["config", "sync", "status", "--json"]).json as? [String: Any])
        #expect(json["remoteSHA256"] == nil && (json["pendingLaunchCommands"] as? [Any])?.isEmpty == true, "\(json)")
        #expect((json["remoteProblems"] as? [String])?.count == 1 && (json["remoteProblems"] as? [String])?.first?.contains("the limit is 1024 KB") == true, "\(json)")
        #expect((json["localProblems"] as? [String])?.isEmpty == true, "\(json)")
        for arguments in [["pull", "--force", "--allow-commands", "000000000000"], ["push", "--force"]] {
            let refused = try rh.run(["config", "sync"] + arguments)
            #expect(refused.status == 1 && refused.standardError.contains("is never replaced"), "\(arguments): \(refused.standardError)")
        }
        #expect(try String(contentsOf: folder.appendingPathComponent("config.toml"), encoding: .utf8) == huge)
        #expect(try String(contentsOf: try configFile(rh), encoding: .utf8) == "[general]\nterminal = \"terminal\"\n")
    }

    @Test func aNameWithAnEscapeSequenceIsAnErrorForValidateAndStopsAPull() throws {
        // What a config from the sync folder can carry in an app's name: an OSC 52 clipboard write and a bell.
        let hostile = "[[app]]\nid = \"evil\"\nname = \"Evil\\u001b]52;c;aGk=\\u0007\"\nbundle_id = \"com.apple.TextEdit\"\nrole = \"editor\"\n"
        let rh = try isolated(config: hostile); defer { rh.cleanUp() }
        let validate = try rh.run(["config", "validate"])
        #expect(validate.status == 1, "\(validate.standardOutput)")
        #expect(validate.standardOutput.contains("app.1.name") && validate.standardOutput.contains("control character"), "\(validate.standardOutput)")
        #expect(!validate.standardOutput.unicodeScalars.contains { $0 == "\u{1B}" || $0 == "\u{07}" }, "\(validate.standardOutput.debugDescription)")
        let json = try #require(try rh.run(["config", "validate", "--json"]).json as? [String: Any])
        #expect(json["ok"] as? Bool == false && !((json["diagnostics"] as? [[String: Any]]) ?? []).isEmpty)
        // The same config in the sync folder is refused by `pull`, with or without the flags.
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try hostile.write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: try configFile(rh))
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        let pull = try rh.run(["config", "sync", "pull", "--force", "--allow-commands", "000000000000"])
        #expect(pull.status == 1 && pull.standardError.contains("control character"), "\(pull.standardError)")
        #expect(!FileManager.default.fileExists(atPath: try configFile(rh).path))
    }

    @Test func aConfigWithoutPermissionIsAnErrorEverywhereAndNotAMissingFile() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let file = try configFile(rh)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        try #require(!FileManager.default.isReadableFile(atPath: file.path), "running as a user that ignores permissions")
        let validate = try rh.run(["config", "validate"])
        #expect(validate.status == 1 && validate.standardOutput.contains("cannot read \(file.path): Permission denied"), "\(validate.standardOutput)")
        #expect(!validate.standardOutput.contains("No config file"))
        let json = try #require(try rh.run(["config", "validate", "--json"]).json as? [String: Any])
        #expect(json["exists"] as? Bool == true && json["ok"] as? Bool == false, "\(json)")
        let doctor = try rh.run(["doctor", "--json"])
        let checks = try #require((doctor.json as? [String: Any])?["checks"] as? [[String: Any]])
        let config = try #require(checks.first { $0["id"] as? String == "config" })
        #expect(config["status"] as? String == "fail" && ((config["detail"] as? [String: Any])?["text"] as? String)?.contains("Permission denied") == true, "\(config)")
        let initialized = try rh.run(["init"])
        #expect(initialized.status == 1 && initialized.standardOutput.contains("Config file: failed") && initialized.standardOutput.contains("cannot be used") && initialized.standardOutput.contains("Permission denied"), "\(initialized.standardOutput)")
        #expect(!initialized.standardOutput.contains("Use --force"), "--force cannot save a file it cannot read: \(initialized.standardOutput)")
    }

    @Test func aPresetLeftOutBecauseItsAgentIsDisabledHereIsANoteThatStrictAndMenuIgnore() throws {
        let shared = "[general]\nagents = [\"claude\", \"codex\"]\n[[preset]]\nid = \"security-review\"\ntitle = \"Security review\"\nagent = \"codex\"\nprompt = \"Review {files} for security problems.\"\n"
        let rh = try isolated(config: shared); defer { rh.cleanUp() }
        let overlay = try configFile(rh).deletingLastPathComponent().appendingPathComponent("config.local.toml")
        try "disabled = [\"codex\"]\n".write(to: overlay, atomically: true, encoding: .utf8)
        let strict = try rh.run(["config", "validate", "--strict"])
        #expect(strict.status == 0, "a note failed --strict: \(strict.standardOutput)")
        let lines = strict.standardOutput.split(separator: "\n").map(String.init)
        #expect(lines.count == 2 && lines[0].hasPrefix("ok: ") && lines[1].hasPrefix("note: config.local.toml:1 [disabled]: the preset \"security-review\" is not offered on this machine"), "\(lines)")
        let json = try #require(try rh.run(["config", "validate", "--json"]).json as? [String: Any])
        #expect(json["clean"] as? Bool == true && json["ok"] as? Bool == true && (json["diagnostics"] as? [Any])?.isEmpty == true, "\(json)")
        let notes = try #require(json["notes"] as? [[String: Any]])
        #expect(notes.count == 1 && notes.first?["severity"] as? String == "note" && notes.first?["file"] as? String == "config.local.toml", "\(notes)")
        // `rh menu` reports config problems on standard error every time; a note is no problem.
        let menu = try rh.run(["menu", "--container", rh.configDirectory.path])
        #expect(menu.standardError.isEmpty, "\(menu.standardError)")
        #expect(!menu.standardOutput.contains("security-review"))
    }

    @Test func anErrorTheOverlayMasksIsReportedByValidateAndRefusedByPush() throws {
        // The usability test's case: the shared file has an unknown style, the overlay replaces the list. As it applies here
        // all is well; other Macs read the shared file.
        let rh = try isolated(config: "[copy_path]\nstyles = [\"absolute\", \"relative\"]\n"); defer { rh.cleanUp() }
        let overlay = try configFile(rh).deletingLastPathComponent().appendingPathComponent("config.local.toml")
        try "[copy_path]\nstyles = [\"tilde\"]\n".write(to: overlay, atomically: true, encoding: .utf8)
        let validate = try rh.run(["config", "validate"])
        #expect(validate.status == 1, "validate said ok: \(validate.standardOutput)")
        #expect(validate.standardOutput.hasPrefix("error: config.toml:2 [copy_path.styles]: unknown style \"relative\""), "\(validate.standardOutput)")
        #expect(validate.standardOutput.contains("config.local.toml hides it on this Mac"), "\(validate.standardOutput)")
        // `menu` and `run` load the config as it applies here, and say nothing.
        #expect(try rh.run(["menu", "--container", rh.configDirectory.path]).standardError.isEmpty)
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        let push = try rh.run(["config", "sync", "push"])
        #expect(push.status == 1 && push.standardError.contains("unknown style \"relative\""), "\(push.standardError)")
    }

    @Test func aKeyNamedLikeACredentialIsAnErrorInValidateAsPushRefusesIt() throws {
        let rh = try isolated(config: "[agent.mine]\nname = \"M\"\ncommand = \"m\"\napi_key = \"x\"\n[general]\nagents = [\"mine\"]\n"); defer { rh.cleanUp() }
        let result = try rh.run(["config", "validate"])
        #expect(result.status == 1 && result.standardOutput.hasPrefix("error: config.toml:4 [agent.mine.api_key]: unknown key; named like a credential"), "\(result.standardOutput)")
        // push refuses the same file for the same key.
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        let push = try rh.run(["config", "sync", "push", "--force"])
        #expect(push.status == 1 && push.standardError.contains("agent.mine.api_key"), "\(push.standardError)")
    }

    @Test func anEmptyFolderIsRefusedAndNothingIsEnabled() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        // What `--folder "$UNSET_VARIABLE"` passes. It used to make the current folder the sync folder.
        let result = try rh.run(["config", "sync", "enable", "--folder", ""])
        #expect(result.status == 1 && result.standardError.contains("The folder is empty (is a shell variable unset?)"), "\(result.standardError)")
        #expect(try rh.run(["config", "sync", "status"]).status == 1, "sync was enabled")
        #expect(!FileManager.default.fileExists(atPath: try configFile(rh).deletingLastPathComponent().appendingPathComponent("sync.toml").path))
    }

    @Test func pushSaysItCreatesOnlyTheLastFolderAndHowToMakeTheParent() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let home = try #require(rh.home).path
        let enable = try rh.run(["config", "sync", "enable", "--folder", "~/Sync/rh"])
        #expect(enable.status == 0 && enable.standardOutput.contains("Next: make the parent folder first, `mkdir -p \(home)/Sync`") && !enable.standardOutput.contains("Next: `rh config sync push`"), "\(enable.standardOutput)")
        let push = try rh.run(["config", "sync", "push"])
        #expect(push.status == 1, "\(push.standardError)")
        #expect(push.standardError.contains("creates the last folder of the path only") && push.standardError.contains("`mkdir -p \(home)/Sync`"), "\(push.standardError)")
        try FileManager.default.createDirectory(atPath: home + "/Sync", withIntermediateDirectories: true)
        #expect(try rh.run(["config", "sync", "status"]).standardOutput.contains("Next: `rh config sync push`."))
        #expect(try rh.run(["config", "sync", "push"]).standardOutput.hasPrefix("Created \(home)/Sync/rh and pushed"))
        for command in [["config", "sync", "enable", "--help"], ["config", "sync", "push", "--help"], ["config", "sync", "--help"]] {
            let help = try rh.run(command).standardOutput.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "  ", with: " ")
            #expect(help.contains("last folder of the"), "\(command.joined(separator: " ")): \(help)")
        }
    }

    @Test func aFolderPrintsAsItWasTyped() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The same folder spelled with its /private prefix: it used to come back as /var/... or /tmp/....
        let real = try #require(realpath(folder.path, nil).map { String(cString: $0) })
        try #require(real.hasPrefix("/private/"), "the temporary folder is not under /private here: \(real)")
        let enable = try rh.run(["config", "sync", "enable", "--folder", real])
        #expect(enable.standardOutput.hasPrefix("Sync folder: \(real)\n"), "\(enable.standardOutput)")
        #expect(try rh.run(["config", "sync", "status"]).standardOutput.hasPrefix("Sync folder: \(real)\n"))
        #expect(try rh.run(["config", "sync", "push"]).standardOutput.contains("to \(real)/config.toml."))
    }

    @Test func statusAdvisesNothingThatPushOrPullWouldRefuse() throws {
        let good = "[general]\nagents = [\"mine\"]\n[agent.mine]\nname = \"Mine\"\ncommand = \"mine --yes\"\n"
        let rh = try isolated(config: good); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("synced")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try rh.run(["config", "sync", "enable", "--folder", folder.path])
        #expect(try rh.run(["config", "sync", "push"]).status == 0)
        let local = try configFile(rh)

        // A syntax error: push would refuse, and Right Here runs with its defaults, so the folder's own command is new to it.
        try ("[general\n" + good).write(to: local, atomically: true, encoding: .utf8)
        var status = try rh.run(["config", "sync", "status"]).standardOutput
        // What the parser quotes of a config is fenced as data; standard output is a pipe here, where an agent reads.
        #expect(status.contains("This machine's config would be refused by `push`: the config is not valid: ⟦user⟧error: config.toml:1: TOML syntax error: table header not closed"), "\(status)")
        #expect(!status.contains("Next: `rh config sync push`"), "advice to push what push refuses: \(status)")
        #expect(status.contains("Next: fix this machine's config first"), "\(status)")
        #expect(status.contains("cannot be read as it is, so Right Here runs with its defaults") && !status.contains("adds or changes what Right Here starts"), "\(status)")
        #expect(status.contains("[agent.mine] command = ⟦user⟧\"mine --yes\"⟦/user⟧"), "the gate's list is unchanged: \(status)")

        // A key named like a credential: refused by push, and the config itself reads fine.
        try (good + "api_key = \"x\"\n").write(to: local, atomically: true, encoding: .utf8)
        status = try rh.run(["config", "sync", "status"]).standardOutput
        #expect(status.contains("would be refused by `push`") && status.contains("agent.mine.api_key"), "\(status)")
        #expect(!status.contains("Next: `rh config sync push`") && status.contains("Next: fix this machine's config first"), "\(status)")
        #expect(!status.contains("runs with its defaults"), "\(status)")

        // The folder's copy is the broken one and this Mac has not changed: pull would refuse it.
        try good.write(to: local, atomically: true, encoding: .utf8)
        try "[general\n".write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        status = try rh.run(["config", "sync", "status"]).standardOutput
        #expect(status.contains("remote-ahead") && status.contains("The folder's copy would be refused by `pull`"), "\(status)")
        #expect(!status.contains("Next: `rh config sync pull`") && status.contains("Next: fix the folder's copy first"), "\(status)")
        #expect(try rh.run(["config", "sync", "pull"]).status == 1)

        // A config that cannot be read is never written over, `--force` included, so `pull --force` is not the advice either.
        try good.write(to: local, atomically: true, encoding: .utf8)
        try "[general]\nterminal = \"terminal\"\n".write(to: folder.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: local.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: local.path) }
        try #require(!FileManager.default.isReadableFile(atPath: local.path), "running as a user that ignores permissions")
        status = try rh.run(["config", "sync", "status"]).standardOutput
        #expect(status.contains("This machine's config would be refused by `push`: the file cannot be read (Permission denied)"), "\(status)")
        #expect(status.contains("Next: this machine's config was not read") && !status.contains("--force"), "\(status)")
        let forced = try rh.run(["config", "sync", "pull", "--force"])
        #expect(forced.status == 1 && forced.standardError.contains("can neither compare it"), "\(forced.standardError)")
    }

    @Test func showPrintsEveryFileThatMakesUpTheConfigUnderAHeaderAndPathListsThem() throws {
        let shared = "# shared\n[general]\nterminal = \"ghostty\"\n"
        let rh = try isolated(config: shared); defer { rh.cleanUp() }
        let base = try configFile(rh)
        let overlay = base.deletingLastPathComponent().appendingPathComponent("config.local.toml")
        // One file: a header naming it, then its text as it is.
        let one = try rh.run(["config", "show"])
        #expect(one.status == 0 && one.standardOutput == "==> \(base.path) <==\n# shared\n[general]\nterminal = \"ghostty\"\n", "\(one.standardOutput.debugDescription)")
        #expect(try rh.run(["config", "path", "--all"]).standardOutput == base.path + "\n")
        #expect(try rh.run(["config", "path"]).standardOutput == base.path + "\n")
        // Both: in the order they are read, each under its own header, and nothing merged.
        try "# this machine\n[general]\nterminal = \"terminal\"\ndisabled_here = true\n".write(to: overlay, atomically: true, encoding: .utf8)
        let both = try rh.run(["config", "show"])
        #expect(both.standardOutput == """
        ==> \(base.path) <==
        # shared
        [general]
        terminal = "ghostty"

        ==> \(overlay.path) <==
        # this machine
        [general]
        terminal = "terminal"
        disabled_here = true

        """, "\(both.standardOutput)")
        #expect(both.standardOutput.components(separatedBy: "terminal = ").count == 3, "a merged text would have one terminal")
        #expect(try rh.run(["config", "path", "--all"]).standardOutput == base.path + "\n" + overlay.path + "\n")
        #expect(try rh.run(["config", "path"]).standardOutput == base.path + "\n", "without --all, the shared file's path only")
        // An overlay alone is shown too; nothing at all is the old error.
        try FileManager.default.removeItem(at: base)
        #expect(try rh.run(["config", "show"]).standardOutput.hasPrefix("==> \(overlay.path) <==\n"))
        try FileManager.default.removeItem(at: overlay)
        let none = try rh.run(["config", "show"])
        #expect(none.status == 1 && none.standardError.contains("No config file yet at \(base.path)"), "\(none.standardError)")
        #expect(try rh.run(["config", "path", "--all"]).standardOutput == base.path + "\n")
        // The docs say so.
        let docs = try rh.run(["docs", "config"]).standardOutput
        #expect(docs.contains("rh config show") && docs.contains("rh config path --all") && docs.contains("no merged text"), "\(docs.prefix(600))")
    }

    @Test func showSaysWhyAFileCannotBeShown() throws {
        let rh = try isolated(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let file = try configFile(rh)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        try #require(!FileManager.default.isReadableFile(atPath: file.path), "running as a user that ignores permissions")
        let result = try rh.run(["config", "show"])
        #expect(result.status == 1 && result.standardError.contains("Cannot show \(file.path): cannot read \(file.path): Permission denied"), "\(result.standardError)")
    }

    @Test func syncIsListedInHelp() throws {
        let rh = try isolated(); defer { rh.cleanUp() }
        let text = try rh.run(["config", "--help"]).standardOutput
        #expect(text.contains("sync"))
        let sync = try rh.run(["config", "sync", "--help"]).standardOutput
        for word in ["enable", "status", "pull", "push", "disable"] { #expect(sync.contains(word)) }
    }
}
