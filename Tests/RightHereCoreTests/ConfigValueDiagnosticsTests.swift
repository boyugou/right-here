import Foundation
import Testing
@testable import RightHereCore

/// A TOML basic string for any text: control characters and quotes escaped.
enum JSONValueString {
    static func quote(_ text: String) throws -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7f { out += String(format: "\\u%04X", scalar.value) } else { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }
}

@Suite("New-file template names")
struct TemplateNameLengthTests {
    private func parse(baseName: String, ext: String = "md") -> ConfigLoadResult {
        ConfigParser.parse("[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nbase_name = \"\(baseName)\"\nextension = \"\(ext)\"\n")
    }

    @Test func aNameTooLongForTheFileSystemIsAnErrorAtValidationTime() {
        #expect(parse(baseName: String(repeating: "a", count: 300)).hasErrors)
        #expect(parse(baseName: String(repeating: "é", count: 130)).hasErrors, "counted in bytes, not characters")
    }

    @Test func aLongButFittingNameIsAccepted() {
        #expect(!parse(baseName: String(repeating: "a", count: 200)).hasErrors)
    }
}

@Suite("Config: the flag that switches an agent's permission prompts off")
struct BypassFlagTests {
    @Test("the flag that switches an agent's prompts off is a flag: words of plain characters, and shell syntax is an error", arguments: [
        "--dangerously-skip-permissions; touch /tmp/x", "--yes && touch x", "--yes | tee x", "--yes $(id)", "--yes `id`", "--yes > f", "'--yes'", "\"--yes\"", "--yes\\n", "--a (b)", "--a {b}", "--a*"
    ])
    func aFlagWithShellSyntaxIsRefusedWhereItIsWritten(flag: String) {
        let toml = flag.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let result = ConfigParser.parse("[agent.claude]\nbypass_permission_arg = \"\(toml)\"\n")
        let errors = result.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.path) == ["agent.claude.bypass_permission_arg"], "\(flag.debugDescription): \(result.diagnostics)")
        #expect(result.config.agents["claude"]?.bypassPermissionArgument == nil)
    }

    @Test("a flag is accepted when it is made of words of plain characters", arguments: ["--yolo", "--approval-mode=yolo", "--permission-mode bypassPermissions", "--allow-all-tools", "-y", "--yes-always", "--sandbox=none:/tmp/x,y+z@1"])
    func aPlainFlagIsAccepted(flag: String) {
        let result = ConfigParser.parse("[agent.claude]\nbypass_permission_arg = \"\(flag)\"\n")
        #expect(!result.hasErrors && result.config.agents["claude"]?.bypassPermissionArgument == flag, "\(result.diagnostics)")
        let node = ConfigSchema.root.first { $0.key == "agent" }?.child("bypass_permission_arg")
        #expect(node?.pattern == ConfigSchema.bypassFlagPattern && (try? NSRegularExpression(pattern: ConfigSchema.bypassFlagPattern))?.firstMatch(in: flag, range: NSRange(flag.startIndex..., in: flag)) != nil)
    }
}

@Suite("Config: names and titles shown to people")
struct DisplayNameTests {
    /// What a terminal acts on, as TOML escapes: an escape sequence that sets the clipboard, a C1 control, a line break, a
    /// line separator, a bell.
    static let hostile = ["Evil\\u001b]52;c;aGk=\\u0007", "x\\u009b31m", "two\\nlines", "a\\u2028b", "bell\\u0007", "a\\u007fb"]

    private func errors(_ result: ConfigLoadResult) -> [ConfigDiagnostic] { result.diagnostics.filter { $0.severity == .error } }

    @Test("an app's name with a control character is an error, and the app is left out", arguments: hostile)
    func appName(name: String) {
        let result = ConfigParser.parse("[[app]]\nid = \"evil\"\nname = \"\(name)\"\nbundle_id = \"a.b\"\n")
        #expect(errors(result).map(\.path) == ["app.1.name"], "\(result.diagnostics)")
        #expect(errors(result).first?.message == "the name has a line break or control character")
        #expect(result.config.apps.isEmpty)
    }

    /// What reads as something other than it says: a direction override, an embedding, an isolate, a zero-width space, a word joiner, a byte order mark, a soft hyphen, a tag character.
    static let misleading = ["a\\u202eb", "a\\u202ab", "a\\u2066b\\u2069", "a\\u200bb", "a\\u2060b", "a\\ufeffb", "a\\u00adb", "Claude\\U000e0041", "a\\u2062\\u2063b", "x😀\\ufe00\\ufe01y"]

    @Test("a name that reads as something else than it says is an error on every kind of name", arguments: misleading)
    func misleadingName(name: String) {
        let agent = ConfigParser.parse("[general]\nagents = [\"evil\"]\n[agent.evil]\nname = \"\(name)\"\ncommand = \"evil\"\n")
        #expect(errors(agent).map(\.path) == ["agent.evil.name"] && errors(agent).first?.message.hasPrefix("the name has a character that changes how it reads") == true, "\(agent.diagnostics)")
        #expect(agent.config.agent(id: "evil") == nil)
        let preset = ConfigParser.parse("[[preset]]\nid = \"evil\"\ntitle = \"\(name)\"\nprompt = \"Look at {files}\"\n")
        #expect(errors(preset).map(\.path) == ["preset.1.title"] && preset.config.preset(id: "evil") == nil)
        let variant = ConfigParser.parse("[agent.claude]\n[[agent.claude.variant]]\nid = \"evil\"\ntitle = \"\(name)\"\narguments = [\"--x\"]\n")
        #expect(errors(variant).map(\.path) == ["agent.claude.variant.1.title"])
        let copyPath = ConfigParser.parse("[copy_path]\ntitle = \"\(name)\"\n")
        #expect(errors(copyPath).map(\.path) == ["copy_path.title"])
    }

    @Test("a custom agent's name with a control character is one error, and the agent is left out", arguments: hostile)
    func agentName(name: String) {
        let result = ConfigParser.parse("[general]\nagents = [\"evil\"]\n[agent.evil]\nname = \"\(name)\"\ncommand = \"evil\"\n")
        #expect(errors(result).map(\.path) == ["agent.evil.name"], "no second complaint about the agent the config just lost: \(result.diagnostics)")
        #expect(result.config.agent(id: "evil") == nil)
        #expect(result.config.enabledAgents.isEmpty)
    }

    @Test("a new-file template's title with a control character is an error, and the template is left out", arguments: hostile)
    func templateTitle(title: String) {
        let result = ConfigParser.parse("[[new_file.template]]\nid = \"evil\"\ntitle = \"\(title)\"\nextension = \"txt\"\n")
        #expect(errors(result).map(\.path) == ["new_file.template.1.title"], "\(result.diagnostics)")
        #expect(result.config.newFile.templates == NewFileTemplate.builtIn)
    }

    @Test("a template's file name and extension are held to what every name is: a control character or a character that changes how it reads is an error, and the template is left out", arguments: hostile + misleading)
    func templateFileName(name: String) {
        let base = ConfigParser.parse("[[new_file.template]]\nid = \"evil\"\ntitle = \"Evil\"\nbase_name = \"\(name)\"\nextension = \"txt\"\n")
        #expect(errors(base).map(\.path) == ["new_file.template.1.base_name"], "\(base.diagnostics)")
        #expect(base.config.newFile.templates == NewFileTemplate.builtIn)
        let ext = ConfigParser.parse("[[new_file.template]]\nid = \"evil\"\ntitle = \"Evil\"\nextension = \"\(name)\"\n")
        #expect(errors(ext).map(\.path) == ["new_file.template.1.extension"], "\(ext.diagnostics)")
        #expect(ext.config.newFile.templates == NewFileTemplate.builtIn)
    }

    @Test func aTemplateInAnyScriptHasAFileNameAndAnExtension() {
        for (name, ext) in [("無題", "txt"), ("Sans titre", "md"), ("بدون\u{200F} عنوان", "txt"), ("naïve café", "markdown"), ("a b", "tar gz")] {
            let result = ConfigParser.parse("[[new_file.template]]\nid = \"fine\"\ntitle = \"Fine\"\nbase_name = \"\(name)\"\nextension = \"\(ext)\"\n")
            #expect(!result.hasErrors && result.config.newFile.templates.map(\.baseName) == [name], "\(name.debugDescription): \(result.diagnostics)")
        }
    }

    @Test("an agent variant's title with a control character is an error, and the variant is left out", arguments: hostile)
    func variantTitle(title: String) {
        let result = ConfigParser.parse("[agent.claude]\n[[agent.claude.variant]]\nid = \"evil\"\ntitle = \"\(title)\"\narguments = [\"--x\"]\n")
        #expect(errors(result).map(\.path) == ["agent.claude.variant.1.title"], "\(result.diagnostics)")
        #expect(result.config.agent(id: "claude")?.variants.map(\.id) == ["continue", "resume"])
    }

    @Test("a preset's title with a control character is an error, and the preset is left out", arguments: hostile)
    func presetTitle(title: String) {
        let result = ConfigParser.parse("[[preset]]\nid = \"evil\"\ntitle = \"\(title)\"\nprompt = \"Look at {files}\"\n")
        #expect(errors(result).map(\.path) == ["preset.1.title"], "\(result.diagnostics)")
        #expect(result.config.preset(id: "evil") == nil)
    }

    /// A name or a title of nothing, or of only spaces, is a row of nothing in the menu (and a new file named `.txt`, which Finder hides): an error, as an empty command is. Copy Path's
    /// empty title is the default one and stays allowed.
    @Test func anEmptyOrBlankNameIsAnError() {
        for name in ["", "   ", "\u{3000}"] {
            #expect(errors(ConfigParser.parse("[[app]]\nid = \"fine\"\nname = \"\(name)\"\nbundle_id = \"a.b\"\n")).map(\.path) == ["app.1.name"], "\(name.debugDescription)")
            #expect(errors(ConfigParser.parse("[[preset]]\nid = \"p\"\ntitle = \"\(name)\"\nprompt = \"Look at {files}\"\n")).map(\.path) == ["preset.1.title"], "\(name.debugDescription)")
        }
    }

    /// A preset's title is what the submenu tells presets apart by: one of a built-in preset's titles in any language, or another preset's, is an error, and the preset is left out.
    /// One that would replace a built-in preset leaves the built-in one there. Two templates of one title the same (an independent review of the menu, 2026-11-13).
    @Test func aPresetOrATemplateWhoseTitleIsTakenIsAnError() {
        let german = ConfigParser.parse("[[preset]]\nid = \"fix\"\ntitle = \"\u{00DC}berpr\u{00FC}fen\"\nprompt = \"Fix {files}.\"\n")
        #expect(errors(german).map(\.path) == ["preset.1.title"] && german.config.preset(id: "fix") == nil, "\(german.diagnostics)")
        let replacing = ConfigParser.parse("[[preset]]\nid = \"explain\"\ntitle = \"Review\"\nprompt = \"Explain {files}.\"\n")
        #expect(errors(replacing).map(\.path) == ["preset.1.title"])
        #expect(replacing.config.preset(id: "explain")?.titleKey == .presetExplain, "the built-in Explain stays")
        let own = ConfigParser.parse("[[preset]]\nid = \"a\"\ntitle = \"Mine\"\nprompt = \"A {files}.\"\n[[preset]]\nid = \"b\"\ntitle = \"mine\"\nprompt = \"B {files}.\"\n")
        #expect(errors(own).map(\.path) == ["preset.2.title"] && own.config.preset(id: "a") != nil && own.config.preset(id: "b") == nil)
        #expect(errors(ConfigParser.parse("[[preset]]\nid = \"review\"\ntitle = \"Review\"\nprompt = \"Mine {files}.\"\n")).isEmpty, "a preset that replaces Review may keep its title")
        let templates = ConfigParser.parse("[[new_file.template]]\nid = \"a\"\ntitle = \"Note\"\nextension = \"md\"\n[[new_file.template]]\nid = \"b\"\ntitle = \"Note\"\nextension = \"txt\"\n")
        #expect(errors(templates).map(\.path) == ["new_file.template.2.title"] && templates.config.newFile.templates.map(\.id) == ["a"])
    }

    @Test func ordinaryNamesInAnyScriptAreAccepted() {
        // Right-to-left marks are part of names in Arabic and Hebrew; they are not what this refuses.
        for name in ["Tower", "Éditeur de texte", "日本語のエディタ", "محرر\u{200F} النصوص", "Name with  two spaces", "می\u{200C}خواهم", "👨\u{200D}👩\u{200D}👧", "Tower\u{200E}"] {
            let result = ConfigParser.parse("[[app]]\nid = \"fine\"\nname = \"\(name)\"\nbundle_id = \"a.b\"\n")
            #expect(!result.hasErrors && result.config.apps.map(\.name) == [name], "\(name.debugDescription): \(result.diagnostics)")
        }
    }

    @Test("the schema's pattern for a name and the parser's rule agree", arguments: ["Tower", "", "   ", "\u{3000}", " a ", "é", "a\n", "a\u{1b}", "a\u{85}", "a\u{9b}", "a\u{2028}", "a\u{2029}", "a\u{7f}", "a\u{200F}b", "a\tb", "a\u{202E}b", "a\u{2066}b", "a\u{200B}b", "a\u{2060}", "a\u{FEFF}", "a\u{AD}b", "a\u{200D}b", "a\u{200E}b", "a\u{2062}b", "a\u{206B}b", "a\u{34F}b", "R\u{17B4}eview", "\u{3164}", "a\u{FFA0}"])
    func theNamePatternMatchesTheParser(name: String) throws {
        let node = try #require(ConfigSchema.root.first { $0.key == "app" }?.child("name"))
        let regex = try NSRegularExpression(pattern: try #require(node.pattern))
        let whole = NSRange(name.startIndex..., in: name)
        let matches = regex.firstMatch(in: name, range: whole)?.range == whole
        let parsed = ConfigParser.parse("[[app]]\nid = \"t\"\nname = \(try JSONValueString.quote(name))\nbundle_id = \"a.b\"\n")
        #expect(matches == !parsed.hasErrors, "pattern and parser disagree about \(name.debugDescription)")
        // Every title and name in the schema carries the same pattern.
        for (table, key) in [("app", "name"), ("agent", "name")] {
            #expect(ConfigSchema.root.first { $0.key == table }?.child(key)?.pattern == ConfigSchema.displayNamePattern)
        }
        #expect(ConfigSchema.root.first { $0.key == "preset" }?.child("title")?.pattern == ConfigSchema.displayNamePattern)
        #expect(ConfigSchema.root.first { $0.key == "new_file" }?.child("template")?.child("title")?.pattern == ConfigSchema.displayNamePattern)
        #expect(ConfigSchema.root.first { $0.key == "new_file" }?.child("template")?.child("base_name")?.pattern == ConfigSchema.displayNamePattern)
        #expect(ConfigSchema.root.first { $0.key == "agent" }?.child("variant")?.child("title")?.pattern == ConfigSchema.displayNamePattern)
    }
}

@Suite("Config: launchers an agent cannot use, and the menu naming what general.agents does not list")
struct AgentLauncherDiagnosticTests {
    private func warnings(_ text: String) -> [ConfigDiagnostic] { ConfigParser.parse(text).diagnostics.filter { $0.severity == .warning } }

    @Test("a custom agent cannot start through a link or the desktop app, and validate says so", arguments: [("link", "terminal link"), ("desktop", "desktop app link")])
    func aCustomAgentHasNoLink(launcher: String, kind: String) throws {
        let found = warnings("[general]\nagents = [\"a2\"]\n[agent.a2]\nname = \"A2\"\ncommand = \"a2\"\nlauncher = \"\(launcher)\"\n")
        let warning = try #require(found.first { $0.path == "agent.a2.launcher" }, "\(found)")
        #expect(warning.message.contains("an agent that is not built in has no \(kind)") && warning.message.contains("rh run agent.a2"), "\(warning.message)")
        #expect(found.count == 1)
    }

    @Test func aBuiltInAgentWithoutThatLinkGetsTheSameWarningAndOneWithItDoesNot() throws {
        func warning(_ text: String) -> ConfigDiagnostic? { warnings(text).first { $0.path.hasSuffix("launcher") } }
        #expect(warning("[agent.claude]\nlauncher = \"link\"\n") == nil)
        #expect(warning("[agent.claude]\nlauncher = \"desktop\"\n") == nil)
        #expect(warning("[agent.codex]\nlauncher = \"desktop\"\n") == nil)
        #expect(warning("[agent.codex]\nlauncher = \"terminal\"\n") == nil)
        let codex = try #require(warning("[agent.codex]\nlauncher = \"link\"\n"))
        #expect(codex.message.contains("Codex has no terminal link (only Claude Code has one)"), "\(codex.message)")
        let gemini = try #require(warning("[agent.gemini]\nlauncher = \"desktop\"\n"))
        #expect(gemini.message.contains("Gemini CLI has no desktop app link (only Claude Code and Codex have one)"), "\(gemini.message)")
    }

    @Test("an agent that menu.items names is offered, so it is not said to be hidden", arguments: ["agent.lazygit", "agent.lazygit.fast", "agent.lazygit@ghostty"])
    func aMenuEntryOffersAnAgentTheListDoesNot(entry: String) {
        let text = "[menu]\nitems = [\"\(entry)\", \"agents\"]\n[agent.lazygit]\nname = \"lazygit\"\ncommand = \"lazygit\"\n[[agent.lazygit.variant]]\nid = \"fast\"\ntitle = \"Fast\"\n"
        #expect(!warnings(text).contains { $0.path == "agent.lazygit" }, "\(warnings(text))")
    }

    @Test func theWarningStaysWhenNothingOffersTheAgent() {
        let agent = "[agent.lazygit]\nname = \"lazygit\"\ncommand = \"lazygit\"\n"
        #expect(warnings(agent).contains { $0.path == "agent.lazygit" && $0.message.contains("not in general.agents") })
        // Groups name no agent: `agents` lists the enabled ones.
        #expect(warnings("[menu]\nitems = [\"agents\", \"agents-more\"]\n" + agent).contains { $0.path == "agent.lazygit" })
        // Another agent's entry offers that agent, not this one.
        #expect(warnings("[menu]\nitems = [\"agent.claude\"]\n" + agent).contains { $0.path == "agent.lazygit" })
    }

    @Test func aPresetThatMenuItemsListsIsOfferedWhateverItsAgent() {
        let preset = "[general]\nagents = [\"claude\"]\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nagent = \"codex\"\nprompt = \"Look at {files}\"\n"
        #expect(warnings(preset).contains { $0.path == "preset.1.agent" && $0.message.contains("not in general.agents") })
        #expect(warnings("[menu]\nitems = [\"presets\"]\n" + preset).contains { $0.path == "preset.1.agent" && $0.message.contains("not in general.agents") }, "the group offers only the presets of enabled agents")
        #expect(!warnings("[menu]\nitems = [\"preset.mine\"]\n" + preset).contains { $0.message.contains("not in general.agents") })
        #expect(!warnings("[menu]\nitems = [\"preset.mine@terminal\"]\n" + preset).contains { $0.message.contains("not in general.agents") })
    }
}

@Suite("Config: what a value was when it is not what was asked for")
struct ConfigValueDiagnosticTests {
    private func only(_ text: String) throws -> ConfigDiagnostic {
        let result = ConfigParser.parse(text)
        #expect(result.diagnostics.count == 1, "\(result.diagnostics)")
        return try #require(result.diagnostics.first)
    }

    @Test("a value of the wrong kind says what it is, and the line", arguments: [
        ("[general]\nterminal = 5\n", "general.terminal", "expected a string, found an integer", 2),
        ("[general]\nterminal = true\n", "general.terminal", "expected a string, found a boolean", 2),
        ("[general]\nterminal = 1.5\n", "general.terminal", "expected a string, found a number with a decimal point", 2),
        ("[general]\nterminal = 1979-05-27\n", "general.terminal", "expected a string, found a date or time", 2),
        ("[general]\nterminal = [\"a\"]\n", "general.terminal", "expected a string, found an array", 2),
        ("[general]\nterminal = { a = 1 }\n", "general.terminal", "expected a string, found a table", 2),
        ("# one\n[general]\nagents = [1, 2]\n", "general.agents", "expected an array of strings, found an integer as item 1", 3),
        ("[general]\nagents = [\"claude\", true]\n", "general.agents", "expected an array of strings, found a boolean as item 2", 2),
        ("[general]\nagents = 5\n", "general.agents", "expected an array of strings, found an integer", 2),
        ("general = \"x\"\n", "general", "expected a table, found a string", 1),
        ("[[agent]]\nname = \"x\"\n", "agent", "expected a table, found an array", 1),
        ("app = \"x\"\n", "app", "expected an array of tables, written [[app]], found a string", 1),
        ("[[preset]]\nid = \"p\"\ntitle = \"P\"\nprompt = \"x\"\nmax_files = \"ten\"\n", "preset.1.max_files", "expected an integer, found a string", 5),
    ])
    func wrongKind(text: String, path: String, message: String, line: Int) throws {
        let found = try only(text)
        #expect(found.path == path && found.message == message && found.line == line && found.severity == .error, "\(found)")
    }

    @Test func textWithoutQuotesSaysSoAndOffersTheQuotedText() throws {
        let found = try only("[general]\nterminal = ghostty\n")
        #expect(found.message == "expected a string, found text without quotes")
        #expect(found.suggestion == "write it in quotes: \"ghostty\"" && found.replacement == "\"ghostty\"", "\(found)")
        #expect(found.line == 2)
        // Inside a list: the item, without a replacement (the raw text of one item is not known).
        let item = try only("[general]\nagents = [\"claude\", codex]\n")
        #expect(item.message == "expected an array of strings, found text without quotes as item 2" && item.replacement == nil)
    }

    @Test func aStringWhereAListWasMeantOffersTheList() throws {
        let found = try only("[general]\nagents = \"claude\"\n")
        #expect(found.message == "expected an array of strings, found a string" && found.replacement == "[\"claude\"]", "\(found)")
    }

    @Test func aStringWithABadEscapeSaysWhySinceItIsAStringAfterAll() throws {
        let found = try only("[general]\nterminal = \"gh\\qostty\"\n")
        #expect(found.message.hasPrefix("expected a string, found a value that is not valid (illegal escape character 'q'"), "\(found.message)")
        #expect(found.message.contains("single quotes"))
    }

    @Test func aValueTheMergeCannotTypeIsKeptAsWrittenSoTheRestOfTheFileStillApplies() throws {
        // `readTree` found no kind for `ghostty` or for the bad escape and dropped the whole shared file with "contains a value
        // of a kind this build cannot read", so the editor and everything else in it were lost the moment an overlay existed.
        let base = "[general]\nterminal = ghostty\neditor = \"vscode\"\n[[preset]]\nid = \"p\"\ntitle = \"P\"\nprompt = \"look \\d\"\n"
        let plain = ConfigParser.parse(base)
        let layered = ConfigLayers.load(base: .text(base), local: .text("[general]\nagents = [\"claude\"]\n"))
        #expect(layered.config.editor == "vscode" && layered.config.enabledAgents == ["claude"], "\(layered.diagnostics)")
        #expect(!layered.diagnostics.contains { $0.message.contains("a kind this build cannot read") })
        // The problems are the ones the file alone has, at the same lines, and nothing else is said.
        #expect(layered.diagnostics == plain.diagnostics, "\(layered.diagnostics)")
        #expect(plain.diagnostics.map(\.path) == ["general.terminal", "preset.1.prompt"] && plain.diagnostics.map(\.line) == [2, 7])
        // With an empty overlay the merge path says the same as the plain one, which the fuzz test also holds.
        #expect(ConfigLayers.load(base: .text(base), local: .text("# nothing here\n")).diagnostics == plain.diagnostics)
    }

    @Test func anUntypedValueInTheOverlayIsKeptToo() throws {
        let layered = ConfigLayers.load(base: .text("[general]\neditor = \"vscode\"\n"), local: .text("[general]\nterminal = ghostty\nagents = [\"codex\"]\n"))
        #expect(layered.config.editor == "vscode" && layered.config.enabledAgents == ["codex"])
        let found = try #require(layered.diagnostics.first)
        #expect(found.file == "config.local.toml" && found.line == 2 && found.path == "general.terminal" && found.message == "expected a string, found text without quotes", "\(found)")
    }

    @Test func aMissingKeyIsNamedAndAWrongTypedOneIsNotSaidTwice() {
        func messages(_ text: String) -> [String] { ConfigParser.parse(text).diagnostics.map(\.message) }
        #expect(messages("[[app]]\nid = \"x\"\n") == ["an app needs id and name (missing: name)"])
        #expect(messages("[[new_file.template]]\nid = \"y\"\n") == ["a template needs id, title and extension (missing: title and extension)"])
        #expect(messages("[[preset]]\nid = \"z\"\n") == ["a preset needs id, title and prompt (missing: title and prompt)"])
        #expect(messages("[agent.q]\ncommand = \"q\"\n") == ["an agent that is not built in needs name and command (missing: name)"])
        #expect(messages("[agent.claude]\n[[agent.claude.variant]]\nid = \"v\"\n") == ["a variant needs id and title (missing: title)"])
        // The key is there with the wrong type: one error, the type's, not "needs id" as well.
        #expect(messages("[[app]]\nid = 5\nname = \"X\"\nbundle_id = \"a.b\"\n") == ["expected a string, found an integer"])
    }

    @Test func anAgentWithoutANameIsOneErrorNotTwo() {
        let result = ConfigParser.parse("[general]\nagents = [\"mything\"]\n[agent.mything]\ncommand = \"x\"\n[[preset]]\nid = \"p\"\ntitle = \"P\"\nagent = \"mything\"\nprompt = \"x {files}\"\n")
        #expect(result.diagnostics.map(\.path) == ["agent.mything"], "\(result.diagnostics)")
        let invalidID = ConfigParser.parse("[general]\nagents = [\"Bad Id\"]\n[agent.\"Bad Id\"]\nname = \"B\"\ncommand = \"b\"\n")
        #expect(invalidID.diagnostics.count == 1 && invalidID.diagnostics.first?.path == "agent.Bad Id", "\(invalidID.diagnostics)")
    }

    @Test func anEnumErrorListsTheValidValues() throws {
        let found = try only("[copy_path]\nstyles = [\"absolute\", \"relative\"]\n")
        #expect(found.message.hasPrefix("unknown style \"relative\"; known styles: absolute, tilde, git-relative"), "\(found.message)")
        for style in PathStyle.allCases { #expect(found.message.contains(style.rawValue)) }
    }

    @Test("a name finds the id it is the name of", arguments: [
        ("[general]\neditor = \"Visual Studio Code\"\n", "general.editor", "vscode"),
        ("[general]\nterminal = \"Ghostty\"\n", "general.terminal", "ghostty"),
        ("[general]\nagents = [\"Claude Code\"]\n", "general.agents", "claude"),
        ("[general]\nagents = [\"Gemini CLI\"]\n", "general.agents", "gemini"),
        ("[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"md\"\nopen_with = \"Typora\"\n", "new_file.template.1.open_with", "typora"),
    ])
    func didYouMeanByName(text: String, path: String, id: String) throws {
        let found = try #require(ConfigParser.parse(text).diagnostics.first { $0.path == path })
        #expect(found.replacement == id && found.suggestion == "did you mean \"\(id)\"?", "\(found)")
    }

    @Test func aKeyThatBelongsInAnotherTableSaysWhere() throws {
        func hint(_ text: String) throws -> ConfigDiagnostic { try #require(ConfigParser.parse(text).diagnostics.first { $0.message == "unknown key" }) }
        let placement = try hint("[copy_path]\nterminal_placement = \"tab\"\n")
        #expect(placement.suggestion == "\"terminal_placement\" belongs in [general]" && placement.replacement == nil, "\(placement)")
        #expect(try hint("[copy_path]\nitems = []\n").suggestion == "\"items\" is a key of [menu] and [services]")
        #expect(try hint("[menu]\nagents = [\"claude\"]\n").suggestion == "\"agents\" belongs in [general]")
        #expect(try hint("[general]\ncommand = \"x\"\n").suggestion == "\"command\" belongs in [agent.<id>]")
        #expect(try hint("[general]\nvariant = 1\n").suggestion == "\"variant\" belongs in [agent.<id>]")
        // Too many homes to be a hint; and a typo of a key of this table is a typo first.
        #expect(try hint("[copy_path]\nid = \"x\"\n").suggestion == nil)
        #expect(try hint("[copy_path]\nstyls = []\n").suggestion == "did you mean \"styles\"?")
        #expect(try hint("[copy_path]\nzzzzzzzzzz = 1\n").suggestion == nil)
    }

    @Test func problemsComeInTheOrderOfTheFile() {
        let result = ConfigParser.parse("[general]\ntermnial = \"x\"\nagnts = []\nedtor = \"x\"\n[menu]\nitemz = []\n")
        #expect(result.diagnostics.map(\.path) == ["general.termnial", "general.agnts", "general.edtor", "menu.itemz"])
        #expect(result.diagnostics.map(\.line) == [2, 3, 4, 6])
    }
}

@Suite("Config: app ids that are launcher words")
struct AppIDLauncherWordTests {
    @Test("an app cannot have the id of a launcher word, which agent.<agent>@<word> reads as one", arguments: ["link", "desktop", "default"])
    func reserved(id: String) throws {
        for role in ["terminal", "editor", "general"] {
            let result = ConfigParser.parse("[[app]]\nid = \"\(id)\"\nname = \"X\"\nbundle_id = \"a.b\"\nrole = \"\(role)\"\n")
            let error = try #require(result.diagnostics.first, "accepted as \(role)")
            #expect(result.diagnostics.count == 1 && error.severity == .error && error.path == "app.1.id" && error.line == 2, "\(result.diagnostics)")
            #expect(error.message.contains("cannot be an app id") && error.message.contains("agent.<agent>@\(id)"), "\(error.message)")
            #expect(result.config.apps.isEmpty && result.config.app(id: id) == nil)
        }
    }

    @Test func theWordsAreTheOnesTheActionIdGrammarReads() throws {
        #expect(AgentLauncher.reservedWords == ["link", "desktop", "default"])
        for word in AgentLauncher.reservedWords {
            // As a launcher, never as the terminal of that name.
            switch try #require(ActionRef(parsing: "agent.claude@\(word)")) {
            case .agent(_, _, .terminal(let terminal)?): #expect(terminal == nil, "\(word) is read as a terminal id")
            case .agent(_, _, .terminalLink?), .agent(_, _, .desktop?): break
            default: Issue.record("\(word) is not a launcher word")
            }
        }
        // `terminal` is no launcher word to the action id: `agent.claude@terminal` is the terminal called terminal.
        #expect(ActionRef(parsing: "agent.claude@terminal") == .agent(id: "claude", variant: nil, launcher: .terminal("terminal")))
    }

    @Test("close ids are fine", arguments: ["desktops", "links", "defaults", "my-default", "default2", "terminal"])
    func closeIDs(id: String) {
        let result = ConfigParser.parse("[[app]]\nid = \"\(id)\"\nname = \"X\"\nbundle_id = \"a.b\"\n")
        #expect(!result.diagnostics.contains { $0.path == "app.1.id" && $0.message.contains("cannot be an app id") }, "\(result.diagnostics)")
        #expect(result.config.apps.map(\.id) == [id])
    }

    @Test("the schema's pattern for an app id and the parser agree", arguments: ["tower", "link", "desktop", "default", "desktops", "a-b", "-a", "A", "", "default-", "x\n", "terminal"])
    func theAppIDPatternMatchesTheParser(id: String) throws {
        let regex = try NSRegularExpression(pattern: ConfigSchema.appIdentifierPattern)
        let whole = NSRange(id.startIndex..., in: id)
        let matches = regex.firstMatch(in: id, range: whole)?.range == whole
        let parsed = ConfigParser.parse("[[app]]\nid = \(try JSONValueString.quote(id))\nname = \"X\"\nbundle_id = \"a.b\"\n")
        let accepted = !parsed.diagnostics.contains { $0.path == "app.1.id" && $0.severity == .error }
        #expect(matches == accepted, "pattern and parser disagree about \(id.debugDescription)")
    }
}
