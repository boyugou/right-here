import Foundation
import Testing
import RightHereCore
import RightHereKit

@Suite("rh setup")
struct SetupCommandTests {
    private func steps(_ output: RH.Output) throws -> [String: String] {
        let report = try #require(output.json as? [String: Any], "not one JSON document: \(output.standardOutput.prefix(200))")
        let steps = try #require(report["steps"] as? [[String: Any]])
        return Dictionary(uniqueKeysWithValues: steps.compactMap { step in
            (step["id"] as? String).flatMap { id in (step["outcome"] as? String).map { (id, $0) } }
        })
    }

    @Test func aFirstRunMakesEveryPieceUnderTheTrialHomeAndASecondRunChangesNothing() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let first = try rh.run(["setup", "--json"])
        #expect(first.status == 0, "\(first.standardError)")
        #expect(try steps(first) == ["config": "created", "runnerScript": "created", "cliLink": "created", "services": "created", "panel": "skipped", "finderExtension": "skipped"])
        let second = try rh.run(["setup", "--json"])
        #expect(second.status == 0, "\(second.standardError)")
        #expect(try steps(second) == ["config": "unchanged", "runnerScript": "unchanged", "cliLink": "unchanged", "services": "unchanged", "panel": "skipped", "finderExtension": "skipped"])
    }

    @Test func theTextSaysWhatWasDoneAndWhatToRunNext() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let result = try rh.run(["setup"])
        #expect(result.status == 0, "\(result.standardError)")
        let lines = result.standardOutput.split(separator: "\n").map(String.init)
        #expect(lines.first == "Right Here setup")
        #expect(lines.contains { $0.hasPrefix("  Config file: created (") })
        #expect(lines.contains { $0.hasPrefix("  Quick Actions: created (") })
        #expect(lines.contains { $0.hasPrefix("  Finder extension: skipped (RH_HOME is set") })
        #expect(lines.contains("  rh menu --container ~"))
        #expect(lines.contains { $0.hasPrefix("note: RH_HOME is set, so this is a trial") })
    }

    @Test func whatThePersonSaysIsWrittenToTheNewConfigAndItValidatesClean() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let result = try rh.run(["setup", "--terminal", "terminal", "--editor", "zed", "--agents", "claude,codex"])
        #expect(result.status == 0, "\(result.standardError)")
        let shown = try rh.run(["config", "show"]).standardOutput
        #expect(shown.contains("terminal = \"terminal\"") && shown.contains("editor = \"zed\"") && shown.contains("agents = [\"claude\", \"codex\"]"), "\(shown)")
        #expect(try rh.run(["config", "validate", "--strict"]).status == 0)
        #expect(result.standardOutput.contains("terminal: Terminal (terminal, you chose it)"))
    }

    @Test func noAgentsIsSaidWithNone() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        #expect(try rh.run(["setup", "--agents", "none"]).status == 0)
        let agents = try #require(try rh.run(["agents", "--json"]).json as? [[String: Any]])
        #expect(agents.allSatisfy { $0["enabled"] as? Bool == false })
    }

    @Test func aMisspeltChoiceIsRefusedWithTheClosestIdAndNothingIsWritten() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let result = try rh.run(["setup", "--terminal", "ghosty"])
        #expect(result.status == 64, "status \(result.status)")
        #expect(result.standardError.contains("Unknown terminal \"ghosty\" (did you mean \"ghostty\"?)"), "\(result.standardError)")
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".config/right-here").path))
        #expect(try rh.run(["setup", "--editor", "ghostty"]).standardError.contains("is a terminal, not an editor"))
        #expect(try rh.run(["setup", "--agents", "claude,codx"]).standardError.contains("did you mean \"codex\"?"))
    }

    private static let mine = "# My notes.\n[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"

    @Test func anExistingConfigIsKeptByteForByteAndTheEditToMakeIsPrinted() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let file = home.appendingPathComponent(".config/right-here/config.toml")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.mine.write(to: file, atomically: true, encoding: .utf8)
        let result = try rh.run(["setup", "--agents", "claude,codex"])
        #expect(result.status == 0, "\(result.standardError)")
        #expect(try String(contentsOf: file, encoding: .utf8) == Self.mine, "setup rewrote a config that was there")
        #expect(result.standardOutput.contains("In config.toml on line 4, change agents = ⟦user⟧[\"claude\"]⟦/user⟧ to agents = [\"claude\", \"codex\"]."), "\(result.standardOutput)")
        let json = try #require(try rh.run(["setup", "--json", "--agents", "claude,codex"]).json as? [String: Any])
        let edits = try #require(json["configEdits"] as? [[String: Any]])
        #expect(edits.count == 1 && edits.first?["line"] as? Int == 4 && edits.first?["file"] as? String == "config.toml")
        #expect(try String(contentsOf: file, encoding: .utf8) == Self.mine)
    }

    /// Makes the edits of a report to the config file as they say, one after the other and to the letter.
    private func applyEdits(of report: [String: Any], to file: URL) throws {
        var text = try String(contentsOf: file, encoding: .utf8)
        let edits = try #require(report["configEdits"] as? [[String: Any]])
        for edit in edits {
            let value = try #require(edit["value"] as? String)
            if edit["kind"] as? String == "add", edit["line"] == nil {
                text += "\n" + value + "\n"
            } else if edit["kind"] as? String == "change", let line = edit["line"] as? Int, let current = edit["current"] as? String, let key = (edit["key"] as? String)?.split(separator: ".").last {
                var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                let from = try #require(lines[line - 1].range(of: String(key))).upperBound
                let range = try #require(lines[line - 1].range(of: current, range: from..<lines[line - 1].endIndex))
                lines[line - 1].replaceSubrange(range, with: value)
                text = lines.joined(separator: "\n")
            } else if edit["kind"] as? String == "add", let line = edit["line"] as? Int, let key = (edit["key"] as? String)?.split(separator: ".").last {
                // "Add the line under [general]", or "replace the commented example".
                var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                let assignment = "\(key) = \(edit["value"] as? String ?? "")"
                if lines[line - 1].trimmingCharacters(in: .whitespaces).hasPrefix("#") { lines[line - 1] = assignment } else { lines.insert(assignment, at: line) }
                text = lines.joined(separator: "\n")
            } else {
                Issue.record("an edit this test does not know how to make: \(edit)")
            }
        }
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    @Test("the edits a dry run lists, made to the letter, leave a config that validate accepts and that says what was asked", arguments: [
        "[menu]\nitems = [\"open.terminal\", \"-\", \"copy-path.absolute\"]\n",
        "general = { terminal = \"ghostty\", editor = \"vscode\", agents = [\"claude\"] }\n",
        "[general]\nterminal = \"ghostty\"\n\n[menu]\nitems = [\"open.terminal\"]\n",
    ])
    func theEditsADryRunListsAreOnesThatWorkWhenMadeToTheLetter(config: String) throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let file = home.appendingPathComponent(".config/right-here/config.toml")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try config.write(to: file, atomically: true, encoding: .utf8)
        let flags = ["--terminal", "terminal", "--editor", "zed", "--agents", "claude,codex"]
        let before = try #require(try rh.run(["setup", "--dry-run", "--json"] + flags).json as? [String: Any])
        #expect((before["configEdits"] as? [Any])?.isEmpty == false)
        try applyEdits(of: before, to: file)
        let validated = try rh.run(["config", "validate", "--strict"])
        #expect(validated.status == 0, "\(validated.standardOutput)\n--- the file:\n\((try? String(contentsOf: file, encoding: .utf8)) ?? "")")
        let after = try #require(try rh.run(["setup", "--dry-run", "--json"] + flags).json as? [String: Any])
        #expect((after["configEdits"] as? [Any])?.isEmpty == true, "\(String(describing: after["configEdits"]))")
        let agents = try #require(try rh.run(["agents", "--json"]).json as? [[String: Any]])
        #expect(agents.filter { $0["enabled"] as? Bool == true }.compactMap { $0["id"] as? String }.sorted() == ["claude", "codex"])
    }

    @Test func aDryRunShowsThePlanAndWritesNothing() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let result = try rh.run(["setup", "--dry-run", "--terminal", "terminal"])
        #expect(result.status == 0, "\(result.standardError)")
        #expect(result.standardOutput.hasPrefix("Right Here setup (a dry run: nothing was changed)\n"), "\(result.standardOutput)")
        #expect(result.standardOutput.contains("Config file: would be created"))
        #expect(result.standardOutput.contains("rh setup --terminal terminal"))
        let written = try FileManager.default.contentsOfDirectory(atPath: home.path)
        #expect(written.isEmpty, "a dry run wrote \(written)")
    }

    /// A config that does not parse, on line 2.
    private static let notToml = "# mine\n[general\nterminal = \"ghostty\"\n"

    @Test func aConfigThatDoesNotParseIsAFailureOfSetupAndNothingIsListedOrMadeFromIt() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let file = home.appendingPathComponent(".config/right-here/config.toml")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.notToml.write(to: file, atomically: true, encoding: .utf8)
        for arguments in [["setup", "--dry-run", "--json", "--terminal", "terminal", "--editor", "zed", "--agents", "claude"], ["setup", "--json", "--terminal", "terminal", "--editor", "zed", "--agents", "claude"]] {
            let result = try rh.run(arguments)
            let dry = arguments.contains("--dry-run")
            #expect(result.status == 1, "\(arguments): \(result.standardError)")
            let report = try #require(result.json as? [String: Any])
            #expect(report["ok"] as? Bool == false, "\(arguments)")
            let words = try steps(result)
            #expect(words["config"] == (dry ? "would-fail" : "failed") && words["services"] == "skipped", "\(words)")
            #expect(words["runnerScript"] == (dry ? "would-create" : "created"), "the steps that do not depend on the config still run: \(words)")
            #expect((report["configEdits"] as? [Any])?.isEmpty == true, "edits for text that is not TOML: \(String(describing: report["configEdits"]))")
            let needs = try #require(report["needsUser"] as? [[String: Any]])
            #expect(needs.first?["id"] as? String == "config", "\(needs)")
            #expect((needs.first?["text"] as? String)?.contains("line 2") == true && (needs.first?["text"] as? String)?.contains("left it as it is") == true)
            #expect(try String(contentsOf: file, encoding: .utf8) == Self.notToml, "a config was rewritten")
            #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Services").path), "Quick Actions were made from the defaults")
        }
    }

    @Test func theStepsOfADryRunSayInTheJSONWhatWouldBeDoneNotThatItWasDone() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let result = try rh.run(["setup", "--dry-run", "--json", "--terminal", "terminal", "--editor", "textedit", "--agents", "none"])
        #expect(result.status == 0, "\(result.standardError)")
        let report = try #require(result.json as? [String: Any])
        #expect(report["dryRun"] as? Bool == true)
        let listed = try #require(report["steps"] as? [[String: Any]])
        let words = try steps(result)
        #expect(words == ["config": "would-create", "runnerScript": "would-create", "cliLink": "would-create", "services": "would-create", "panel": "skipped", "finderExtension": "skipped"], "\(words)")
        for step in listed {
            let text = step["text"] as? String ?? ""
            #expect(text.contains("would") == (step["outcome"] as? String ?? "").hasPrefix("would-"), "a dry run changed nothing, but a step says: \(text)")
        }
        let real = try rh.run(["setup", "--json", "--terminal", "terminal", "--editor", "textedit", "--agents", "none"])
        #expect(try steps(real).values.sorted() == ["created", "created", "created", "created", "skipped", "skipped"])
    }

    @Test func aDryRunThatWouldFailSaysSoWithStatusOneAndDoesNotCallItFinished() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".local/bin"), withIntermediateDirectories: true)
        try "mine".write(to: home.appendingPathComponent(".local/bin/rh"), atomically: true, encoding: .utf8)
        let result = try rh.run(["setup", "--dry-run", "--json"])
        #expect(result.status == 1, "\(result.standardError)")
        #expect((result.json as? [String: Any])?["ok"] as? Bool == false)
        #expect(try steps(result)["cliLink"] == "would-fail")
        #expect(result.standardError.contains("The dry run found 1 problem(s)") && !result.standardError.contains("Finished"), "\(result.standardError)")
        #expect(try String(contentsOf: home.appendingPathComponent(".local/bin/rh"), encoding: .utf8) == "mine")
    }

    @Test func aStepThatFailsIsReportedInTheJSONAndTheStatusIsOne() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".local/bin"), withIntermediateDirectories: true)
        try "mine".write(to: home.appendingPathComponent(".local/bin/rh"), atomically: true, encoding: .utf8)
        let result = try rh.run(["setup", "--json"])
        #expect(result.status == 1)
        let report = try #require(result.json as? [String: Any])
        #expect(report["ok"] as? Bool == false)
        #expect(try steps(result)["cliLink"] == "failed")
        #expect(try steps(result)["config"] == "created")
    }

    @Test func twoSetupsAtOnceBothSucceedAndLeaveEveryQuickAction() throws {
        // The setup window and `rh setup` in a terminal (or an agent's) at the same moment: one of them failed ("couldn't be moved to
        // Services"), and Quick Actions were left missing. Several rounds, since whether they met is a matter of timing.
        for round in 0..<6 {
            let rh = try RH(trialHome: true); defer { rh.cleanUp() }
            let flags = ["setup", "--json", "--terminal", "terminal", "--editor", "textedit", "--agents", "claude"]
            let first = try rh.start(flags), second = try rh.start(flags)
            let results = [first.finish(), second.finish()]
            for result in results {
                #expect(result.status == 0, "round \(round): \(result.standardError)")
                #expect((result.json as? [String: Any])?["ok"] as? Bool == true, "round \(round): \(result.standardOutput.prefix(400))")
            }
            // Whichever came second found everything in place; a third run changes nothing.
            let third = try rh.run(flags)
            #expect(try steps(third) == ["config": "unchanged", "runnerScript": "unchanged", "cliLink": "unchanged", "services": "unchanged", "panel": "skipped", "finderExtension": "skipped"], "round \(round)")
            let configs = try results.map { try steps($0)["config"] }
            #expect(configs.filter { $0 == "created" }.count == 1, "round \(round): \(configs)")
        }
    }

    @Test func aSetupWaitsForTheLockThatAnotherSetupHoldsAndThenRuns() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let paths = RHPaths(environment: [:], home: home)
        // Another setup has its turn: the lock is held until it is let go of.
        let other = try FileLock.acquireNow(paths.setupLockFile, timeout: .seconds(1))
        defer { other.release() }
        let waiting = try rh.start(["setup", "--json"])
        Thread.sleep(forTimeInterval: 1.5)
        #expect(waiting.isRunning, "rh setup did not wait for the setup that was running")
        #expect(!FileManager.default.fileExists(atPath: paths.configFile.path) && !FileManager.default.fileExists(atPath: home.appendingPathComponent(".local").path), "it began before its turn")
        other.release()
        let result = waiting.finish()
        #expect(result.status == 0, "\(result.standardError)")
        #expect(try steps(result) == ["config": "created", "runnerScript": "created", "cliLink": "created", "services": "created", "panel": "skipped", "finderExtension": "skipped"])
        // A dry run has no turn to wait for.
        let blocker = try FileLock.acquireNow(paths.setupLockFile, timeout: .seconds(1))
        defer { blocker.release() }
        let dry = try rh.run(["setup", "--dry-run", "--json"])
        #expect(dry.status == 0, "\(dry.standardError)")
    }

    @Test func installNamesAPieceAndSendsEveryoneElseToSetup() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let bare = try rh.run(["install"])
        #expect(bare.status != 0)
        #expect(bare.standardError.contains("Name what to install") && bare.standardError.contains("`rh setup`"), "\(bare.standardError)")
    }

    @Test func installDoesOnlyThePieceItWasToldTo() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        let home = try #require(rh.home)
        let result = try rh.run(["install", "--scripts"])
        #expect(result.status == 0, "\(result.standardError)")
        #expect(result.standardOutput.hasPrefix("  Runner script: created ("), "\(result.standardOutput)")
        #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Application Scripts/com.boyugou.righthere.FinderExtension/rh-run").path))
        // The lock that a setup takes (one at a time) is the only thing of the config folder: no config, no Quick Actions.
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent(".config/right-here").path) == [".setup.lock"])
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Services").path))
    }

    @Test func theConfigCommandsSendSomeoneWithoutAConfigToSetup() throws {
        let rh = try RH(trialHome: true); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "show"]).standardError.contains("Run `rh setup` to create one."))
    }
}
