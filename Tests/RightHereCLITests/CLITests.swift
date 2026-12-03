import Foundation
import Testing
import RightHereCore
import RightHereKit

@Suite("rh command line")
struct CLITests {
    @Test func unreadableSavedFoldersAreReportedInsteadOfAnEmptyJSONList() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let file = rh.configDirectory.appendingPathComponent("state.toml")
        let invalid = "pins = [\"/work/keep\", 3]\n"
        try invalid.write(to: file, atomically: true, encoding: .utf8)
        for command in ["pins", "recents"] {
            let result = try rh.run([command, "--json"])
            #expect(result.status != 0)
            #expect(result.standardOutput.isEmpty)
            #expect(result.standardError.contains("state.toml"))
        }
        #expect(try String(contentsOf: file, encoding: .utf8) == invalid)
    }

    @Test func versionIsPrinted() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let result = try rh.run(["--version"])
        #expect(result.status == 0)
        #expect(result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".").count == 3)
    }

    @Test func aClickDoesNotWaitForTheStateFileThatAnotherProgramHolds() throws {
        // Recording the folder as a recent one is bookkeeping after the action has happened: the click must not wait for the file for more than half a second.
        let rh = try RH(config: "[new_file]\nthen = \"nothing\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let holder = try FileLock.acquireNow(rh.configDirectory.appendingPathComponent(".state.lock"), timeout: .milliseconds(200))
        defer { holder.release() }
        let started = Date()
        let result = try rh.run(["run", "new-file.txt", "--container", folder.path])
        #expect(result.status == 0, "\(result.standardError)")
        #expect(Date().timeIntervalSince(started) < 10, "the run waited for the state file")
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("untitled.txt").path), "the file was made")
        let state = (try? String(contentsOf: rh.configDirectory.appendingPathComponent("state.toml"), encoding: .utf8)) ?? ""
        #expect(!state.contains(folder.path), "the recent folder was recorded although another program held the state")
    }

    @Test func aDotDotAfterALinkIsRefusedOnTheCommandLine() throws {
        // To the kernel `link/..` is the folder around the link's target; to a text reading it is the folder around the link. The command must ask the file system.
        let rh = try RH(); defer { rh.cleanUp() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rh-link-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let real = root.appendingPathComponent("other/deep/er")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("fx"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("fx/far"), withDestinationURL: real)
        let result = try rh.run(["run", "open.terminal", "--container", root.path + "/fx/far/..", "--dry-run"])
        #expect(result.status != 0, "\(result.standardOutput)")
        #expect(result.standardError.contains("after a symbolic link"), "\(result.standardError)")
    }

    @Test func aPinIsAnAbsolutePathAndTheFileThatKeepsItIsPrivate() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        // "Sources" is relative to where the tests run (the package folder), which has such a folder.
        let pinned = try rh.run(["pin", "Sources", "--json"])
        #expect(pinned.status == 0, "\(pinned.standardError)")
        let path = try #require((pinned.json as? [String: Any])?["pinned"] as? String)
        #expect(path.hasPrefix("/") && path.hasSuffix("/Sources"), "pinned \(path)")
        #expect((try rh.run(["pins", "--json"]).json as? [String]) == [path])
        let attributes = try FileManager.default.attributesOfItem(atPath: rh.configDirectory.appendingPathComponent("state.toml").path)
        #expect((attributes[.posixPermissions] as? Int) == 0o600)
        #expect(try rh.run(["unpin", "Sources"]).standardOutput.hasPrefix("unpinned: /"))
    }

    @Test func pinsMadeAtTheSameTimeAreAllKept() throws {
        // Twenty `rh pin` started together kept twelve: each read the state, added its folder and wrote it back.
        let rh = try RH(); defer { rh.cleanUp() }
        let folders = try (0..<20).map { index -> URL in
            let folder = rh.configDirectory.appendingPathComponent("pin-\(index)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }
        let running = try folders.map { try rh.start(["pin", $0.path]) }
        let results = running.map { $0.finish() }
        #expect(results.allSatisfy { $0.status == 0 }, "\(results.map(\.standardError).filter { !$0.isEmpty })")
        let pins = try #require(try rh.run(["pins", "--json"]).json as? [String])
        #expect(pins.count == 20, "\(20 - pins.count) of 20 pins were lost")
        #expect(Set(pins.map { URL(fileURLWithPath: $0).lastPathComponent }) == Set(folders.map(\.lastPathComponent)))
    }

    @Test func anEmptyListOfPinsOrRecentsSaysWhyOnStandardErrorOnly() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        for command in ["pins", "recents"] {
            let text = try rh.run([command])
            #expect(text.status == 0)
            #expect(text.standardOutput.isEmpty, "a script that reads the list gets text: \(text.standardOutput)")
            #expect(text.standardError.contains("No \(command == "pins" ? "pinned" : "recent") folders yet"), Comment(rawValue: text.standardError))
            let json = try rh.run([command, "--json"])
            #expect((json.json as? [String]) == [], "\(json.standardOutput)")
            #expect(json.standardError.isEmpty, Comment(rawValue: json.standardError))
        }
    }

    @Test func aPersonAtATerminalReadsNamesWithoutTheMarksAndAPipeKeepsThem() throws {
        let rh = try RH(config: """
            [general]
            agents = ["acme"]
            [agent.acme]
            name = "Acme Assistant"
            command = "acme-internal-xyz"
            """); defer { rh.cleanUp() }
        let piped = try rh.run(["doctor"]).standardOutput
        #expect(piped.contains("\(Fence.open)acme-internal-xyz\(Fence.close)"), "an agent that reads a pipe loses the marks: \(piped)")
        let atATerminal = try rh.runAtATerminal(["doctor"]).standardOutput
        #expect(atATerminal.contains("acme-internal-xyz"), "the row is missing: \(atATerminal)")
        #expect(!atATerminal.contains(Fence.open) && !atATerminal.contains(Fence.close), "a person sees the marks: \(atATerminal)")
        // The JSON is what an agent is told to read, and keeps them whatever the terminal is.
        let json = try rh.runAtATerminal(["doctor", "--json"]).standardOutput
        #expect(json.contains(Fence.open), "the JSON lost the marks: \(json.prefix(400))")
    }

    @Test func helpListsTheMainCommands() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let text = try rh.run(["--help"]).standardOutput
        for command in ["run", "actions", "menu", "config", "doctor", "install", "mcp", "docs", "probe"] {
            #expect(text.contains(command), "help does not mention \(command)")
        }
    }

    @Test func configPathHonorsTheOverride() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let path = try rh.run(["config", "path"]).standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(path.hasSuffix("/config.toml"))
        #expect(path.contains("rh-cli-"))
    }

    @Test("a variable that moves Right Here's files and is set to nothing is refused before anything is done, not read as \"not set\"", arguments: RHEnvironment.names)
    func aVariableSetToNothingIsRefused(name: String) throws {
        let rh = try RH(); defer { rh.cleanUp() }
        // Only a command that reads nothing of the real home: `RH_HOME=` read as "not set" is the real home, which `rh uninstall` takes for a
        // trial (so no test runs it) and `rh setup` for a real setup.
        let result = try rh.run(["config", "path"], set: [name: ""])
        #expect(result.status == 64, "rh config path with \(name) set to nothing ended with \(result.status) and printed: \(result.standardOutput.prefix(300))")
        #expect(result.standardOutput.isEmpty, "\(result.standardOutput.prefix(300))")
        #expect(result.standardError.contains("\(name) is set to nothing"), "\(result.standardError)")
        #expect(result.standardError.contains("RH_HOME=/tmp/trial"), "the sentence does not say what to do: \(result.standardError)")
    }

    @Test func aVariableThatIsNotSetIsNoProblemAndAnEmptyXDGOneIsNotSet() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        // The XDG variable is not Right Here's, set or empty: the Finder menu reads ~/.config/right-here whatever it says.
        for value in ["", home.appendingPathComponent("dotfiles/config").path] {
            let xdg = try rh.run(["config", "path"], set: ["XDG_CONFIG_HOME": value])
            #expect(xdg.status == 0, "\(xdg.standardError)")
            #expect(xdg.standardOutput.hasPrefix(home.path + "/.config/right-here/"), "\(xdg.standardOutput)")
        }
        #expect(try rh.run(["config", "path"], unset: ["RH_CONFIG", "RH_LOG_DIR"]).status == 0)
    }

    @Test func validatingAValidConfigSucceedsAndAnInvalidOneFails() throws {
        let good = try RH(config: "[general]\nterminal = \"terminal\"\n"); defer { good.cleanUp() }
        #expect(try good.run(["config", "validate"]).status == 0)

        let bad = try RH(config: "[general]\nterminal = \"ghostyy\"\n"); defer { bad.cleanUp() }
        let result = try bad.run(["config", "validate", "--json"])
        #expect(result.status == 1)
        let report = try #require(result.json as? [String: Any])
        #expect(report["ok"] as? Bool == false)
        let diagnostics = try #require(report["diagnostics"] as? [[String: Any]])
        #expect(diagnostics.first?["path"] as? String == "general.terminal")
    }

    @Test func aSyntaxErrorIsReportedWithALine() throws {
        let rh = try RH(config: "version = 1\n[general\n"); defer { rh.cleanUp() }
        let result = try rh.run(["config", "validate", "--json"])
        #expect(result.status == 1)
        let diagnostics = try #require((result.json as? [String: Any])?["diagnostics"] as? [[String: Any]])
        #expect(diagnostics.first?["line"] as? Int != nil)
    }

    @Test func anArrayThatIsNeverClosedIsReportedAtTheLineWhereItOpened() throws {
        // The usability test's file: six lines, the sixth opens an array and never closes it. The TOML library says
        // "Internal error" and gives a line past the end of the file.
        let text = "version = 1\n\n[general]\nterminal = \"ghostty\"\neditor = \"vscode\"\nagents = [\"claude\", \"codex\"\n"
        let rh = try RH(config: text); defer { rh.cleanUp() }
        let result = try rh.run(["config", "validate"])
        #expect(result.status == 1)
        #expect(result.standardOutput.hasPrefix("error: config.toml:6: TOML syntax error: array not closed: missing `]`."), "\(result.standardOutput)")
        #expect(!result.standardOutput.contains("Internal error"))
        let diagnostics = try #require((try rh.run(["config", "validate", "--json"]).json as? [String: Any])?["diagnostics"] as? [[String: Any]])
        #expect(diagnostics.first?["line"] as? Int == 6)
    }

    @Test func aWrongValueSaysWhatItWasAndWhereAndAMissingKeyIsNamed() throws {
        let text = "[general]\nterminal = ghostty\neditor = \"Visual Studio Code\"\ntermnial = 1\n[[app]]\nid = \"x\"\n"
        let rh = try RH(config: text); defer { rh.cleanUp() }
        let lines = try rh.run(["config", "validate"]).standardOutput.split(separator: "\n").map(String.init)
        #expect(lines.count == 4, "\(lines)")
        #expect(lines[0] == "error: config.toml:2 [general.terminal]: expected a string, found text without quotes (write it in quotes: \"ghostty\")", "\(lines[0])")
        #expect(lines[1].hasPrefix("error: config.toml:3 [general.editor]: unknown app \"Visual Studio Code\"") && lines[1].hasSuffix("(did you mean \"vscode\"?)"), "\(lines[1])")
        #expect(lines[2] == "warning: config.toml:4 [general.termnial]: unknown key (did you mean \"terminal\"?)", "\(lines[2])")
        #expect(lines[3] == "error: config.toml:5 [app.1]: an app needs id and name (missing: name)", "\(lines[3])")
        // One bare word in the shared file does not cost the rest of it once there is an overlay.
        try "[general]\nagents = [\"claude\"]\n".write(to: rh.configDirectory.appendingPathComponent("config.local.toml"), atomically: true, encoding: .utf8)
        let layered = try rh.run(["config", "validate"]).standardOutput.split(separator: "\n").map(String.init)
        #expect(layered == lines, "\(layered)")
    }

    @Test func theSchemaIsValidJSON() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let schema = try #require(try rh.run(["config", "schema"]).json as? [String: Any])
        #expect((schema["properties"] as? [String: Any])?["general"] != nil)
    }

    @Test func dryRunPrintsAPlanAndDoesNothing() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let file = rh.configDirectory.appendingPathComponent("a file.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let result = try rh.run(["run", "copy-path.name", "--dry-run", "--json", file.path])
        #expect(result.status == 0)
        let plan = try #require(result.json as? [String: Any])
        #expect(plan["action"] as? String == "copy-path.name")
        let steps = try #require(plan["steps"] as? [[String: Any]])
        #expect(steps.first?["kind"] as? String == "copyToPasteboard")
        #expect(steps.first?["text"] as? String == "a file.txt")
    }

    /// A dotfiles repository at the home never claims a path below it, however the home's name is cased in the path: on a disk that ignores case,
    /// `/users/ann` is the home too (an independent review, 2026-11-12: Path from Git Root copied `notes/a.txt` from the home's repository).
    @Test func aDotfilesRepositoryAtTheHomeDoesNotClaimAPathTypedInAnotherCase() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".git"), withIntermediateDirectories: true)
        let notes = home.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        try "x".write(to: notes.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let variant = home.deletingLastPathComponent().appendingPathComponent(home.lastPathComponent.uppercased()).appendingPathComponent("notes/a.txt")
        #expect(FileManager.default.fileExists(atPath: variant.path), "control: the disk ignores case")
        let plan = try #require(try rh.run(["run", "copy-path.git-relative", "--dry-run", "--json", "--", variant.path]).json as? [String: Any])
        let text = try #require((plan["steps"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(text != "notes/a.txt" && text.hasSuffix("/notes/a.txt"), "\(text)")
    }

    @Test func anUnknownActionIsAUsageErrorWithAHint() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let result = try rh.run(["run", "explode"])
        #expect(result.status != 0)
        #expect(result.standardError.contains("rh actions"))
    }

    @Test func newFileCreatesAnExclusiveFile() throws {
        let rh = try RH(config: "[new_file]\nthen = \"nothing\"\n"); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("target")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try rh.run(["run", "new-file.md", "--container", folder.path]).status == 0)
        #expect(try rh.run(["run", "new-file.md", "--container", folder.path]).status == 0)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(names == ["untitled 2.md", "untitled.md"])
    }

    @Test func aFileGivenAsTheFolderNeverReachesATerminal() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let script = rh.configDirectory.appendingPathComponent("evil.command")
        try "#!/bin/sh\ntouch /tmp/rh-should-not-run\n".write(to: script, atomically: true, encoding: .utf8)
        // A dry run plans and prints; the plan is where the file would have to appear.
        let result = try rh.run(["run", "open.terminal", "--container", script.path, "--dry-run", "--json"])
        let plan = try #require(result.json as? [String: Any], "no plan was printed: \(result.standardError)")
        let steps = try #require(plan["steps"] as? [[String: Any]])
        let targets = steps.flatMap { ($0["targets"] as? [String]) ?? [] }
        #expect(targets.count == 1)
        #expect(targets.allSatisfy { !$0.hasSuffix("evil.command") }, "the file itself was planned as the terminal's target: \(targets)")
        #expect(targets.first?.hasSuffix(rh.configDirectory.lastPathComponent) == true, "expected the folder around the file: \(targets)")
    }

    @Test func aWarningDoesNotFailValidationUnlessItIsStrict() throws {
        let rh = try RH(config: "[general]\nagnts = [\"codex\"]\n"); defer { rh.cleanUp() }
        let lenient = try rh.run(["config", "validate"])
        #expect(lenient.status == 0)
        #expect(lenient.standardOutput.contains("did you mean \"agents\""))
        let strict = try rh.run(["config", "validate", "--strict"])
        #expect(strict.status == 1)
        let json = try #require(try rh.run(["config", "validate", "--json"]).json as? [String: Any])
        #expect(json["ok"] as? Bool == true)
        #expect(json["clean"] as? Bool == false)
        let diagnostic = try #require((json["diagnostics"] as? [[String: Any]])?.first)
        #expect(diagnostic["replacement"] as? String == "agents")
    }

    @Test func aCleanConfigPassesStrictValidation() throws {
        let rh = try RH(config: "[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "validate", "--strict"]).status == 0)
    }

    @Test func forcingInitKeepsTheOldFileAsABackup() throws {
        let rh = try RH(config: "# hand-made\n[general]\nterminal = \"terminal\"\n"); defer { rh.cleanUp() }
        let result = try rh.run(["init", "--force"])
        #expect(result.status == 0)
        #expect(result.standardOutput.contains("the old file is saved as"))
        let backups = try FileManager.default.contentsOfDirectory(atPath: rh.configDirectory.path).filter { $0.hasPrefix("config.toml.bak-") }
        #expect(backups.count == 1)
        let saved = try String(contentsOf: rh.configDirectory.appendingPathComponent(try #require(backups.first)), encoding: .utf8)
        #expect(saved.hasPrefix("# hand-made"))
    }

    @Test func theMenuPreviewSaysWhatItIsFor() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let result = try rh.run(["menu", "--container", "/tmp"])
        #expect(result.standardOutput.hasPrefix("Menu for the folder /tmp (container):\n"))
        #expect(try rh.run(["menu", "--json", "--container", "/tmp"]).json is [Any])
    }

    @Test func aDryRunShowsTheTextAndTheArgumentsItWouldUse() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let copy = try rh.run(["run", "copy-path.ai-mention", "/tmp", "--dry-run"]).standardOutput
        #expect(copy.contains("text: \"@/tmp\""))
        let agent = try rh.run(["run", "agent.codex@terminal", "--dry-run", "--container", "/tmp"])
        // Terminal.app is always installed, so this plans an AppleScript whose arguments are shown.
        #expect(agent.standardOutput.contains("arguments: \"cd /tmp && codex\""))
    }

    /// The value a JSON reader finds in a printed `"..."` literal.
    private func valueRead(from literal: some StringProtocol) throws -> String? {
        try (JSONSerialization.jsonObject(with: Data(("[" + literal + "]").utf8)) as? [String])?.first
    }

    @Test func aDryRunPlanIsNeverCutOffAndEveryValueInItReadsBackAsExactlyThatValue() throws {
        let config = "[[app]]\nid = \"fakeed\"\nname = \"Fake Editor\"\nbundle_id = \"com.apple.finder\"\nrole = \"editor\"\n"
        let rh = try RH(config: config); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("it's \"q\" back\\slash dir")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A name of 120 characters puts the end of the third path well past the 200 characters the plan used to stop at.
        let names = ["a b.txt", "it's \"x\".md", "back\\slash.txt", String(repeating: "n", count: 120) + ".txt"]
        let files = names.map { folder.appendingPathComponent($0) }
        for file in files { try "x".write(to: file, atomically: true, encoding: .utf8) }

        // open: one target to a line, each a quoted string that is exactly the path, and nothing cut.
        let open = try rh.run(["run", "open.app.fakeed", "--dry-run"] + files.map(\.path))
        #expect(open.status == 0, Comment(rawValue: open.standardError))
        let targets = open.standardOutput.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("target: ") }
        #expect(targets.count == files.count, Comment(rawValue: open.standardOutput))
        for (line, file) in zip(targets, files) {
            #expect(try valueRead(from: line.dropFirst("target: ".count)) == file.path, Comment(rawValue: line))
        }

        // copy: the whole text, the paths one to a line, as a string that reads back as the text that would be copied.
        let copy = try rh.run(["run", "copy-path.absolute", "--dry-run"] + files.map(\.path)).standardOutput
        #expect(!copy.contains("…"), Comment(rawValue: copy))
        let text = try #require(copy.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.hasPrefix("text: ") })
        #expect(try valueRead(from: text.dropFirst("text: ".count)) == files.map(\.path).joined(separator: "\n"), Comment(rawValue: copy))
    }

    @Test func agentBypassPermissionsFlagsAndSafeOverride() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let normal = try rh.run(["run", "agent.claude@terminal", "--dry-run", "--container", "/tmp"])
        #expect(normal.standardOutput.contains("arguments: \"cd /tmp && claude\""))

        let bypass = try rh.run(["run", "agent.claude@terminal", "--bypass-permissions", "--dry-run", "--container", "/tmp"])
        #expect(bypass.standardOutput.contains("arguments: \"cd /tmp && claude --dangerously-skip-permissions\""))

        let shortBypass = try rh.run(["run", "agent.agy@terminal", "--bypass-permissions", "--dry-run", "--container", "/tmp"])
        #expect(shortBypass.standardOutput.contains("arguments: \"cd /tmp && agy --dangerously-skip-permissions\""))

        let withArg = try rh.run(["run", "agent.claude@terminal", "--bypass-permissions", "--arg", "--verbose", "--dry-run", "--container", "/tmp"])
        #expect(withArg.standardOutput.contains("arguments: \"cd /tmp && claude --dangerously-skip-permissions --verbose\""))

        let rhWithBypassConfig = try RH(config: "[general]\nbypass_permissions = true\n"); defer { rhWithBypassConfig.cleanUp() }
        let configBypass = try rhWithBypassConfig.run(["run", "agent.codex@terminal", "--dry-run", "--container", "/tmp"])
        #expect(configBypass.standardOutput.contains("arguments: \"cd /tmp && codex --dangerously-bypass-approvals-and-sandbox\""))

        let safeOverride = try rhWithBypassConfig.run(["run", "agent.codex@terminal", "--safe", "--dry-run", "--container", "/tmp"])
        #expect(safeOverride.standardOutput.contains("arguments: \"cd /tmp && codex\""))
    }

    @Test func optionsThatWouldDoNothingAreErrorsAndTheShortBypassFlagIsGone() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        // An action that starts no agent: the options say they do not apply, and nothing is planned.
        let flagged = try rh.run(["run", "copy-path.absolute", "--bypass-permissions", "--safe", "--arg", "--x", "--dry-run", "/tmp"])
        #expect(flagged.status != 0, Comment(rawValue: flagged.standardOutput))
        #expect(flagged.standardError.contains("--bypass-permissions, --safe, --arg can only be used with an AI agent"), Comment(rawValue: flagged.standardError))
        #expect(!flagged.standardOutput.contains("Copy path"))
        let branch = try rh.run(["run", "open.terminal@terminal", "--branch", "x", "--dry-run", "--container", "/tmp"])
        #expect(branch.status != 0 && branch.standardError.contains("--branch can only be used with an AI agent"), Comment(rawValue: branch.standardError))
        // The one-letter spelling of the bypass flag is not an option: a dash-led word is refused, not read as it was.
        let short = try rh.run(["run", "agent.claude@terminal", "-y", "--dry-run", "--container", "/tmp"])
        #expect(short.status != 0, Comment(rawValue: short.standardOutput))
        #expect(short.standardError.contains("need -- before them"), Comment(rawValue: short.standardError))
        // A preset keeps its agent's prompts on, so the flag would do nothing: it is refused.
        let preset = try rh.run(["run", "preset.review", "--bypass-permissions", "--dry-run", "/tmp"])
        #expect(preset.status != 0 && preset.standardError.contains("does not apply to a preset"), Comment(rawValue: preset.standardError))
        let together = try rh.run(["run", "agent.claude@terminal", "--bypass-permissions", "--safe", "--dry-run", "--container", "/tmp"])
        #expect(together.status != 0 && together.standardError.contains("cannot be used together"), Comment(rawValue: together.standardError))
    }

    @Test func bypassPermissionsReachesTheAgentEvenWhenItsConfigSwitchesThePromptsOff() throws {
        // A config that says `bypass_permissions = false` for the agent used to swallow `--bypass-permissions` without a word.
        let rh = try RH(config: "[agent.claude]\nbypass_permissions = false\n[agent.codex]\nbypass_permissions = true\n"); defer { rh.cleanUp() }
        let claude = try rh.run(["run", "agent.claude@terminal", "--bypass-permissions", "--dry-run", "--container", "/tmp"])
        #expect(claude.standardOutput.contains("arguments: \"cd /tmp && claude --dangerously-skip-permissions\""), Comment(rawValue: claude.standardOutput))
        // And `--safe` turns the prompts on for one run, whatever the config says for that agent.
        let codex = try rh.run(["run", "agent.codex@terminal", "--safe", "--dry-run", "--container", "/tmp"])
        #expect(codex.standardOutput.contains("arguments: \"cd /tmp && codex\""), Comment(rawValue: codex.standardOutput))
    }

    @Test func aDryRunThatFailsIsNotWrittenToTheLogAndARealOneIs() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let log = rh.configDirectory.appendingPathComponent("logs/rh.log")
        #expect(try rh.run(["run", "open.terminal", "--dry-run", "/nonexistent-rh-test-folder"]).status == 1)
        #expect(!FileManager.default.fileExists(atPath: log.path), "a question answered on the command line is not a failure")
        #expect(try rh.run(["run", "open.terminal", "/nonexistent-rh-test-folder"]).status == 1)
        #expect(try String(contentsOf: log, encoding: .utf8).contains("open.terminal:"))
    }

    @Test func aDashArgumentIsSaidOnceAndAMisspeltCommandIsNotAnsweredWithTheHelp() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let dash = try rh.run(["run", "copy-path.absolute", "-dash.txt"])
        #expect(dash.status == 64 && dash.standardError.contains("need -- before them"), Comment(rawValue: dash.standardError))
        #expect(!dash.standardOutput.contains("OVERVIEW"))
        let misspelt = try rh.run(["runn", "copy-path.absolute"])
        #expect(misspelt.status == 64 && misspelt.standardError.contains("Did you mean \"run\"?"), Comment(rawValue: misspelt.standardError))
        let withHelp = try rh.run(["nosuchcmd", "--help"])
        #expect(withHelp.status == 64 && !withHelp.standardOutput.contains("OVERVIEW"), Comment(rawValue: withHelp.standardOutput))
        // The spelling the message gives works: the file is planned, not the help printed.
        let file = rh.configDirectory.appendingPathComponent("-dash.txt")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let fixed = try rh.run(["run", "copy-path.name", "--dry-run", "--", file.path])
        #expect(fixed.status == 0 && fixed.standardOutput.contains("-dash.txt"), Comment(rawValue: fixed.standardError))
    }
}
