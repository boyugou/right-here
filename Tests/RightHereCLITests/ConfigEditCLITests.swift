import Foundation
import Testing
import RightHereCore
import RightHereKit

@Suite("rh config: the commands that change it")
struct ConfigEditCLITests {
    static let sample = """
    # Mine.
    [general]
    terminal = "ghostty" # keep
    agents = ["claude", "codex"]

    [menu]
    items = ["open-terminal", "open-editor", "-", "agents"]

    # Presets.
    [[preset]]
    id = "alpha"
    title = "Alpha"
    prompt = "Alpha {files}"
    """ + "\n"

    func text(_ rh: RH) -> String {
        (try? String(contentsOf: rh.configDirectory.appendingPathComponent("config.toml"), encoding: .utf8)) ?? ""
    }

    @Test func setChangesTheLineAndAFlagAfterTheValueIsAFlag() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        // The flag follows the value: it was once taken for a second value of the setting.
        let dry = try rh.run(["config", "set", "general.terminal", "terminal", "--dry-run"])
        #expect(dry.status == 0, "\(dry.standardError)")
        #expect(dry.standardOutput == "Would change config.toml: set general.terminal = \"terminal\"\n@@ -1,5 +1,5 @@\n # Mine.\n [general]\n-terminal = \"ghostty\" # keep\n+terminal = \"terminal\" # keep\n agents = [\"claude\", \"codex\"]\n \n(--dry-run: nothing was written)\n", "\(dry.standardOutput)")
        #expect(text(rh) == Self.sample)
        let done = try rh.run(["config", "set", "general.terminal", "terminal"])
        #expect(done.status == 0 && done.standardOutput.hasPrefix("Changed config.toml: set general.terminal = \"terminal\"\n"), "\(done.standardOutput)")
        #expect(text(rh) == Self.sample.replacingOccurrences(of: "\"ghostty\" # keep", with: "\"terminal\" # keep"))
        let again = try rh.run(["config", "set", "general.terminal", "terminal"])
        #expect(again.standardOutput == "config.toml already says that: set general.terminal = \"terminal\"\n", "\(again.standardOutput)")
    }

    @Test func aValueIsDataNotShellNotTOML() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let value = "Copy $(touch /tmp/rh-pwned) `x` \"q\" \\ ; ['a']"
        #expect(try rh.run(["config", "set", "copy_path.title", value]).status == 0)
        #expect(try rh.run(["config", "validate"]).status == 0)
        let answer = try #require(try rh.run(["config", "get", "copy_path.title", "--json"]).json as? [String: Any])
        #expect(answer["value"] as? String == "\"Copy $(touch /tmp/rh-pwned) `x` \\\"q\\\" \\\\ ; ['a']\"", "\(answer)")
        #expect(!FileManager.default.fileExists(atPath: "/tmp/rh-pwned"))
        // A value that starts with a dash comes after `--`.
        #expect(try rh.run(["config", "set", "agent.claude.args", "--", "-p", "--verbose"]).status == 0)
        #expect(text(rh).contains("args = [\"-p\", \"--verbose\"]"))
    }

    @Test func aValueOfTheWrongKindOrCountIsRefusedAndTheFileIsNotTouched() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let cases: [([String], String)] = [
            (["set", "general.terminal", "a", "b"], "\"general.terminal\": it takes one value, and 2 were given"),
            (["set", "general.terminal"], "\"general.terminal\": it takes one value, and 0 were given"),
            (["set", "general.terminal", "nonsense"], "That change would make the config invalid: line 3: [general.terminal] unknown terminal \"nonsense\""),
            (["set", "general.bypass_permissions", "yes"], "\"general.bypass_permissions\": it is true or false, not \"yes\""),
            (["set", "preset.1.max_files", "many"], "\"preset.1.max_files\": \"many\" is not a whole number"),
            (["set", "general.nope", "x"], "\"general.nope\" is not a setting of the config"),
            (["set", "general", "x"], "\"general\" takes a table, which is not a value"),
            (["unset", "general"], "\"general\" takes one setting, not a table"),
            (["add", "general.terminal", "x"], "\"general.terminal\" is not a list: use `rh config set` for a setting."),
            (["remove", "general.terminal", "x"], "\"general.terminal\" is not a list: use `rh config unset` for a setting."),
            (["move", "general.terminal", "x", "--to", "1"], "\"general.terminal\" is not a list.")
        ]
        for (arguments, message) in cases {
            let result = try rh.run(["config"] + arguments)
            #expect(result.status != 0, "\(arguments)")
            // A request that is not one is a usage error and ArgumentParser puts "Error: " in front; the others are said as they are.
            #expect(result.standardError.hasPrefix(message) || result.standardError.hasPrefix("Error: " + message), "\(arguments): \(result.standardError)")
            #expect(text(rh) == Self.sample, "\(arguments) touched the file")
        }
    }

    @Test func anErrorElsewhereInTheFileDoesNotStopAChangeAndAChangeThatBringsOneIsRefused() throws {
        // A config copied from a team's repository with a name too long in one entry: an AI agent asked to add Codex had to edit the file by hand.
        let long = String(repeating: "x", count: 130)
        let copied = Self.sample + "\n[[app]]\nid = \"team-term\"\nname = \"\(long)\"\nbundle_id = \"com.example.term\"\n"
        let rh = try RH(config: copied); defer { rh.cleanUp() }
        let added = try rh.run(["config", "set", "general.agents", "claude", "codex", "copilot"])
        #expect(added.status == 0, "\(added.standardError)")
        #expect(text(rh) == copied.replacingOccurrences(of: "agents = [\"claude\", \"codex\"]", with: "agents = [\"claude\", \"codex\", \"copilot\"]"), "\(text(rh))")
        let validate = try rh.run(["config", "validate"])
        #expect(validate.status != 0 && (validate.standardOutput + validate.standardError).contains("[app.1.name]: the name is longer than 120 characters"), "\(validate.standardOutput)")
        let brought = try rh.run(["config", "set", "general.terminal", "nonsense"])
        #expect(brought.status != 0 && brought.standardError.hasPrefix("That change would make the config invalid: line 3: [general.terminal] unknown terminal \"nonsense\""), "\(brought.standardError)")
        #expect(try rh.run(["config", "set", "app.1.name", "Team Terminal"]).status == 0)
        #expect(try rh.run(["config", "validate"]).status == 0)
    }

    @Test func itemsAreAddedWhereSaidAndASeparatorIsAnItemToo() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "add", "menu.items", "open-with", "copy-path", "--at", "2"]).status == 0)
        #expect(text(rh).contains("items = [\"open-terminal\", \"open-with\", \"copy-path\", \"open-editor\", \"-\", \"agents\"]"), "\(text(rh))")
        #expect(try rh.run(["config", "add", "menu.items", "--", "-"]).status == 0)
        #expect(try rh.run(["config", "add", "menu.items", "pins", "--at", "first"]).status == 0)
        #expect(try rh.run(["config", "add", "menu.items", "recents", "--at", "last"]).status == 0)
        #expect(text(rh).contains("items = [\"pins\", \"open-terminal\", \"open-with\", \"copy-path\", \"open-editor\", \"-\", \"agents\", \"-\", \"recents\"]"), "\(text(rh))")
        let bad = try rh.run(["config", "add", "menu.items", "x", "--at", "0"])
        #expect(bad.status != 0 && bad.standardError.contains("at takes a place from 1, first or last"), "\(bad.standardError)")
        let far = try rh.run(["config", "add", "menu.items", "x", "--at", "40"])
        #expect(far.status != 0 && far.standardError.contains("there is no position 40"), "\(far.standardError)")
    }

    @Test func anItemIsRemovedAndMovedByItsNameOrItsPlace() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "remove", "menu.items", "open-editor"]).status == 0)
        #expect(text(rh).contains("items = [\"open-terminal\", \"-\", \"agents\"]"))
        let missing = try rh.run(["config", "remove", "menu.items", "open-editor"])
        #expect(missing.status != 0 && missing.standardError == "menu.items has no item \"open-editor\". `rh config get menu.items` shows what it has.\n", "\(missing.standardError)")
        #expect(try rh.run(["config", "remove", "menu.items", "--position", "2"]).status == 0)
        #expect(text(rh).contains("items = [\"open-terminal\", \"agents\"]"))
        #expect(try rh.run(["config", "move", "menu.items", "agents", "--to", "first"]).status == 0)
        #expect(text(rh).contains("items = [\"agents\", \"open-terminal\"]"))
        #expect(try rh.run(["config", "move", "menu.items", "--position", "1", "--to", "last"]).status == 0)
        #expect(text(rh).contains("items = [\"open-terminal\", \"agents\"]"))
        let none = try rh.run(["config", "remove", "menu.items"])
        #expect(none.status != 0 && none.standardError.contains("Name the item (or give a position)."), "\(none.standardError)")
    }

    @Test func anEntryIsAddedWithItsFieldsRemovedAndMovedByItsId() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let added = try rh.run(["config", "add", "preset", "id=review", "title=Code review", "prompt=Review {files}", "agent=claude", "max_files=3"])
        #expect(added.status == 0, "\(added.standardError)")
        #expect(text(rh).hasSuffix("\n[[preset]]\nid = \"review\"\ntitle = \"Code review\"\nprompt = \"Review {files}\"\nagent = \"claude\"\nmax_files = 3\n"), "\(text(rh))")
        #expect(try rh.run(["config", "move", "preset", "review", "--to", "1"]).status == 0)
        #expect(text(rh).range(of: "id = \"review\"")!.lowerBound < text(rh).range(of: "id = \"alpha\"")!.lowerBound)
        #expect(try rh.run(["config", "remove", "preset", "alpha"]).status == 0)
        #expect(!text(rh).contains("alpha") && !text(rh).contains("# Presets."), "the comment above an entry goes with it: \(text(rh))")
        let missing = try rh.run(["config", "remove", "preset", "alpha"])
        #expect(missing.standardError.hasPrefix("preset has no entry with the id \"alpha\"."), "\(missing.standardError)")
    }

    @Test func anAgentOfOnesOwnIsMadeAndTakenOutWithOneCommandEach() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let added = try rh.run(["config", "add", "agent.lazygit", "name=Lazy Git", "command=lazygit"])
        #expect(added.status == 0, "\(added.standardError)")
        #expect(text(rh).contains("[agent.lazygit]\nname = \"Lazy Git\"\ncommand = \"lazygit\"\n") && text(rh).contains("agents = [\"claude\", \"codex\", \"lazygit\"]"), "\(text(rh))")
        let twice = try rh.run(["config", "add", "agent.lazygit", "name=x", "command=y"])
        #expect(twice.status != 0 && twice.standardError.contains("is in the config already"), "\(twice.standardError)")
        #expect(try rh.run(["config", "remove", "agent.lazygit"]).status == 0)
        #expect(text(rh) == Self.sample, "one command took back the table and its entry in the menu: \(text(rh))")
        let gone = try rh.run(["config", "remove", "agent.lazygit"])
        #expect(gone.status != 0 && gone.standardError.contains("There is no agent \"lazygit\" of your own"), "\(gone.standardError)")
        #expect(try rh.run(["config", "add", "agent.lazygit", "name=Lazy Git", "command=lazygit"]).status == 0)
        #expect(try rh.run(["config", "undo"]).status == 0)
        #expect(text(rh) == Self.sample, "one Undo takes back both")
    }

    @Test func anEntryThatLacksWhatItNeedsIsRefusedAndAFieldIsChecked() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let lacking = try rh.run(["config", "add", "preset", "id=review", "title=Review"])
        #expect(lacking.status != 0 && lacking.standardError.hasPrefix("That change would make the config invalid:"), "\(lacking.standardError)")
        for arguments in [["config", "add", "preset", "review"], ["config", "add", "preset", "=x"], ["config", "add", "preset", "nope=1", "id=a"], ["config", "add", "preset"]] {
            let result = try rh.run(arguments)
            #expect(result.status != 0, "\(arguments)")
        }
        #expect(text(rh) == Self.sample)
    }

    @Test func getPrintsTheValueAsTheFileWritesItAndSaysWhenItIsNotSet() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "get", "general.terminal"]).standardOutput == "\"ghostty\"\n")
        #expect(try rh.run(["config", "get", "general.agents"]).standardOutput == "[\"claude\", \"codex\"]\n")
        #expect(try rh.run(["config", "get", "preset.1.title"]).standardOutput == "\"Alpha\"\n")
        #expect(try rh.run(["config", "get", "general.editor"]).standardOutput == "general.editor is not set in config.toml\n")
        let json = try #require(try rh.run(["config", "get", "general.editor", "--json"]).json as? [String: Any])
        #expect(json["isSet"] as? Bool == false && json["value"] == nil && json["key"] as? String == "general.editor")
        let unknown = try rh.run(["config", "get", "general.nope"])
        #expect(unknown.status != 0 && unknown.standardError.contains("is not a setting of the config"))
        let local = try rh.run(["config", "get", "general.terminal", "--local"])
        #expect(local.standardOutput == "general.terminal is not set in config.local.toml\n", "\(local.standardOutput)")
    }

    @Test func whatTheFileHoldsIsPrintedWithoutBeingAbleToActOnTheTerminal() throws {
        let rh = try RH(config: "[copy_path]\ntitle = 'x\u{1B}[31mred'\n"); defer { rh.cleanUp() }
        let result = try rh.run(["config", "get", "copy_path.title"])
        #expect(result.standardOutput == "'x\\u{1B}[31mred'\n" || !result.standardOutput.contains("\u{1B}"), "\(result.standardOutput.debugDescription)")
    }

    @Test func undoPutsTheFileBackAndHistoryListsTheChanges() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "history"]).standardOutput == "No change of config.toml to take back.\n")
        #expect(try rh.run(["config", "set", "general.terminal", "terminal"]).status == 0)
        #expect(try rh.run(["config", "remove", "menu.items", "agents"]).status == 0)
        let history = try rh.run(["config", "history"]).standardOutput.split(separator: "\n").map(String.init)
        #expect(history.count == 2 && history[0].hasSuffix("cli   remove item 4 of menu.items") && history[1].hasSuffix("cli   set general.terminal = \"terminal\""), "\(history)")
        let json = try #require(try rh.run(["config", "history", "--json"]).json as? [[String: Any]])
        #expect(json.count == 2 && json[0]["by"] as? String == "cli" && json[0]["change"] as? String == "remove item 4 of menu.items")
        let undone = try rh.run(["config", "undo"])
        #expect(undone.status == 0 && undone.standardOutput.hasPrefix("Changed config.toml: undo: remove item 4 of menu.items\n"), "\(undone.standardOutput)")
        #expect(try rh.run(["config", "undo"]).status == 0)
        #expect(text(rh) == Self.sample)
        let nothing = try rh.run(["config", "undo"])
        #expect(nothing.status != 0 && nothing.standardError == "There is no edit of config.toml to undo.\n", "\(nothing.standardError)")
    }

    @Test func undoWillNotUndoWhatWasChangedByHandWithoutForce() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "set", "general.terminal", "terminal"]).status == 0)
        let edited = text(rh) + "# by hand\n"
        try edited.write(to: rh.configDirectory.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        let refused = try rh.run(["config", "undo"])
        #expect(refused.status != 0 && refused.standardError.contains("was changed after the last edit"), "\(refused.standardError)")
        #expect(text(rh) == edited)
        #expect(try rh.run(["config", "undo", "--dry-run", "--force"]).standardOutput.contains("(--dry-run: nothing was written)"))
        #expect(text(rh) == edited)
        #expect(try rh.run(["config", "undo", "--force"]).status == 0)
        #expect(text(rh) == Self.sample)
    }

    @Test func theMachinesOwnFileIsMadeAndChangedWithLocal() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let result = try rh.run(["config", "set", "general.terminal", "iterm", "--local"])
        #expect(result.status == 0 && result.standardOutput.hasPrefix("Changed config.local.toml: set general.terminal = \"iterm\"\n"), "\(result.standardOutput)")
        #expect(try String(contentsOf: rh.configDirectory.appendingPathComponent("config.local.toml"), encoding: .utf8) == "[general]\nterminal = \"iterm\"\n")
        #expect(text(rh) == Self.sample)
        #expect(try rh.run(["config", "get", "general.terminal", "--local"]).standardOutput == "\"iterm\"\n")
        let shared = try rh.run(["config", "set", "general.terminal", "terminal"])
        #expect(shared.standardOutput.contains("note: config.local.toml sets general.terminal as well"), "\(shared.standardOutput)")
        // The value is on standard output alone, and that it is not the one that counts here is a note.
        let read = try rh.run(["config", "get", "general.terminal"])
        #expect(read.standardOutput == "\"terminal\"\n")
        #expect(read.standardError == "note: config.local.toml sets general.terminal as well, and on this Mac it is laid over config.toml (--local reads it there).\n", "\(read.standardError)")
        #expect(try rh.run(["config", "history", "--local"]).standardOutput.hasSuffix("cli   set general.terminal = \"iterm\"\n"))
        #expect(try rh.run(["config", "undo", "--local"]).status == 0)
        #expect(try rh.run(["config", "validate"]).status == 0)
    }

    @Test func withNoConfigThereIsNothingToChangeAndNothingIsMade() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        for arguments in [["config", "set", "general.terminal", "ghostty"], ["config", "add", "menu.items", "x"], ["config", "get", "general.terminal"], ["config", "unset", "general.editor"]] {
            let result = try rh.run(arguments)
            #expect(result.status != 0 && result.standardError.contains("Run `rh setup` to make one"), "\(arguments): \(result.standardError)")
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: rh.configDirectory.path).filter { $0.hasPrefix("config") || $0.hasPrefix(".") }.isEmpty, "something was made in the config folder")
    }

    /// A change an assistant proposed, made as the MCP tool makes it, in the folder of this `rh`.
    func propose(_ rh: RH, _ operation: ConfigOperation) throws -> String {
        let paths = RHPaths(environment: ["RH_CONFIG_DIR": rh.configDirectory.path], home: rh.configDirectory)
        guard case .proposed(let proposal, _) = try ConfigService(paths: paths, environment: [:]).submit([operation], actor: .mcp) else { throw CocoaError(.fileReadUnknown) }
        return proposal.id
    }

    @Test func aChangeAnAssistantProposedIsListedShownAppliedOrDismissed() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        #expect(try rh.run(["config", "pending"]).standardOutput == "No change waits for you.\n")
        #expect((try rh.run(["config", "pending", "--json"]).json as? [Any])?.isEmpty == true)
        let id = try propose(rh, .set("agent.claude.args", .strings(["--add-dir", "/tmp"])))
        let list = try rh.run(["config", "pending"])
        let lines = list.standardOutput.split(separator: "\n").map(String.init)
        #expect(lines.count == 3 && lines[0].hasPrefix("\(id)  ") && lines[0].hasSuffix("mcp config.toml: set agent.claude.args = [\"--add-dir\", \"/tmp\"]"), "\(lines)")
        #expect(lines[1] == "          waits for you because of agent.*.args: it is part of the command that starts the agent")
        #expect(lines[2].hasPrefix("`rh config pending show <id>` shows one"))
        let json = try #require(try rh.run(["config", "pending", "--json"]).json as? [[String: Any]])
        #expect(json.count == 1 && json[0]["id"] as? String == id && json[0]["by"] as? String == "mcp" && json[0]["change"] as? String == "set agent.claude.args = [\"--add-dir\", \"/tmp\"]")
        let shown = try rh.run(["config", "pending", "show", id])
        #expect(shown.status == 0 && shown.standardOutput.contains("It waits for you because of agent.*.args") && shown.standardOutput.contains("+args = [\"--add-dir\", \"/tmp\"]"), "\(shown.standardOutput)")
        #expect(shown.standardOutput.hasSuffix("`rh config pending apply \(id)` makes the change as it is shown here, if nothing in the config has changed since; `dismiss \(id)` forgets it.\n"))
        #expect(text(rh) == Self.sample, "looking does not change the file")
        let applied = try rh.run(["config", "pending", "apply", id])
        #expect(applied.status == 0 && applied.standardOutput.hasPrefix("Changed config.toml: set agent.claude.args"), "\(applied.standardOutput)")
        #expect(text(rh).contains("args = [\"--add-dir\", \"/tmp\"]"))
        #expect(try rh.run(["config", "pending"]).standardOutput == "No change waits for you.\n")
        #expect(try rh.run(["config", "history"]).standardOutput.contains("cli   set agent.claude.args"))
        let second = try propose(rh, .set("agent.claude.command", .string("/tmp/other")))
        let dismissed = try rh.run(["config", "pending", "dismiss", second])
        #expect(dismissed.standardOutput == "Forgot \(second).\n" && !text(rh).contains("/tmp/other"))
    }

    /// `apply` is held to what `show` showed: an assistant's plain change between the two (an agent put in the menu while a proposal to switch the prompts off waits) widens what
    /// the yes does, and the window was already held to it.
    @Test func applyMakesAChangeOnlyAfterItWasShownAndOnlyAsItWasShown() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let id = try propose(rh, .set("general.bypass_permissions", .boolean(true)))
        let unseen = try rh.run(["config", "pending", "apply", id])
        #expect(unseen.status == 1 && unseen.standardError.contains("has not been looked at") && !text(rh).contains("bypass_permissions"), "\(unseen.standardError)")
        #expect(try rh.run(["config", "pending", "show", id]).status == 0)
        // Meanwhile something else changes the config: what the yes would do is not what was shown.
        #expect(try rh.run(["config", "add", "general.agents", "codex"]).status == 0)
        let widened = try rh.run(["config", "pending", "apply", id])
        #expect(widened.status == 1 && widened.standardError.contains("changed after you looked at") && !text(rh).contains("bypass_permissions"), "\(widened.standardError)")
        // Looked at again, as the config is now: it is made.
        #expect(try rh.run(["config", "pending", "show", id]).status == 0)
        let applied = try rh.run(["config", "pending", "apply", id])
        #expect(applied.status == 0 && text(rh).contains("bypass_permissions = true"), "\(applied.standardError)")
    }

    @Test func anIdThatIsNothingWaitingIsSaidAndNothingIsRead() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        for command in ["show", "apply", "dismiss"] {
            for id in ["a1b2c3d4", "../config", "x"] {
                let result = try rh.run(["config", "pending", command, id])
                #expect(result.status == 1 && result.standardError == "There is no change waiting with the id \"\(id)\". `rh config pending` lists them.\n", "\(command) \(id): \(result.standardError)")
            }
        }
        #expect(text(rh) == Self.sample)
    }

    @Test func aChangeThatBringsAWarningSaysSoAndAJSONAnswerHasTheSameFacts() throws {
        let rh = try RH(config: Self.sample); defer { rh.cleanUp() }
        let result = try rh.run(["config", "add", "menu.items", "nonsense-x", "--json"])
        #expect(result.status == 0)
        let answer = try #require(result.json as? [String: Any])
        #expect(answer["changed"] as? Bool == true && answer["written"] as? Bool == true && answer["target"] as? String == "shared")
        #expect(answer["summary"] as? String == "add \"nonsense-x\" to menu.items")
        let warnings = try #require(answer["warnings"] as? [String])
        #expect(warnings.count == 1 && warnings[0].contains("\"nonsense-x\" is neither a menu group nor an action id"), "\(warnings)")
        let diff = try #require(answer["diff"] as? [String])
        #expect(diff.contains("+nonsense-x") == false && diff.contains { $0.hasPrefix("+") && $0.contains("nonsense-x") })
    }
}
