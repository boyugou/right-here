import Foundation
import Testing
@testable import RightHereCore

private let fullConfig = """
version = 1

[general]
terminal = "ghostty"
editor = "vscode"
agents = ["mine"]

[new_file]
then = "open"

[[new_file.template]]
id = "py"
title = "Python Script"
base_name = "script"
extension = "py"
contents = "print('hi')\\n"

[[app]]
id = "tower"
name = "Tower"
bundle_id = "com.fournova.Tower3"
role = "general"

[[app]]
id = "warpish"
name = "Warpish"
bundle_ids = ["a.b.c", "a.b.d"]
role = "terminal"

[agent.claude]
launcher = "terminal"
terminal = "warpish"
command = "claude --model opus"

[[agent.claude.variant]]
id = "danger"
title = "Skip Permissions"
arguments = ["--dangerously-skip-permissions"]

[agent.mine]
name = "My Agent"
command = "myagent --fast"
launcher = "terminal"

[agent.codex]
launcher = "desktop"
"""

@Suite("ConfigParser")
struct ConfigParserTests {
    @Test func anEntryOfTheMenuThatIsListedTwiceIsSaid() {
        let result = ConfigParser.parse("[menu]\nitems = [\"open-terminal\", \"open-editor\", \"-\", \"open-editor\", \"-\"]\n")
        #expect(result.diagnostics.contains { $0.message.contains("\"open-editor\" is listed twice") }, "\(result.diagnostics.map(\.message))")
        #expect(!result.diagnostics.contains { $0.message.contains("\"-\" is listed twice") }, "separators may repeat")
        #expect(result.config.menuItems == ["open-terminal", "open-editor", "-", "open-editor", "-"], "the list is as the file says: the window's editor changes it by place")
    }

    @Test func emptyFileGivesDefaults() {
        let result = ConfigParser.parse("")
        #expect(result.config == .default)
        #expect(result.diagnostics.isEmpty)
    }

    @Test func fullConfigIsReadCompletely() throws {
        let result = ConfigParser.parse(fullConfig)
        #expect(result.diagnostics == [])
        let config = result.config
        #expect(config.terminal == "ghostty")
        #expect(config.editor == "vscode")
        #expect(config.newFile.then == .open)
        #expect(config.newFile.templates == [NewFileTemplate(id: "py", title: "Python Script", baseName: "script", fileExtension: "py", contents: "print('hi')\n")])
        #expect(config.apps.map(\.id) == ["tower", "warpish"])
        #expect(config.apps[1].bundleIDs == ["a.b.c", "a.b.d"])
        #expect(config.apps[1].role == .terminal)

        let claude = try #require(config.agent(id: "claude"))
        #expect(claude.command == "claude --model opus")
        #expect(claude.variants.map(\.id) == ["continue", "resume", "danger"])
        #expect(config.agents["claude"]?.launcher == .terminal("warpish"))

        let mine = try #require(config.agent(id: "mine"))
        #expect(mine.name == "My Agent")
        #expect(config.agents["mine"]?.launcher == .terminal(nil))
        #expect(config.agents["codex"]?.launcher == .desktop)
    }

    @Test func syntaxErrorReportsTheLineAndFallsBackToDefaults() throws {
        let result = ConfigParser.parse("version = 1\n[general\nterminal = \"x\"\n")
        #expect(result.config == .default)
        let error = try #require(result.diagnostics.first)
        #expect(error.severity == .error)
        #expect(error.line != nil)
        #expect(error.message.hasPrefix("TOML syntax error"))
    }

    @Test func unknownKeysWarnWithASuggestion() throws {
        let result = ConfigParser.parse("[general]\ntermnial = \"ghostty\"\n")
        #expect(!result.hasErrors)
        let warning = try #require(result.diagnostics.first)
        #expect(warning.path == "general.termnial")
        #expect(warning.suggestion == "did you mean \"terminal\"?")
    }

    @Test func unknownTopLevelTableWarns() throws {
        let result = ConfigParser.parse("[genral]\nterminal = \"ghostty\"\n")
        let warning = try #require(result.diagnostics.first)
        #expect(warning.severity == .warning)
        #expect(warning.suggestion == "did you mean \"general\"?")
    }

    @Test func anIdForACustomActionIsNeitherAMenuEntryNorAService() throws {
        // `user.<id>` was reserved for actions defined in the config; there are none, so it is not an id at all.
        let result = ConfigParser.parse("[menu]\nitems = [\"user.build\", \"reveal\"]\n[services]\nitems = [\"user.build\", \"reveal\"]\n")
        #expect(result.diagnostics.map(\.path) == ["menu.items", "services.items"])
        #expect(result.diagnostics.map(\.severity) == [.warning, .warning])
        #expect(result.diagnostics[0].message == "\"user.build\" is neither a menu group nor an action id")
        #expect(result.diagnostics[1].message.hasPrefix("\"user.build\" is not an action id"))
        #expect(result.config.serviceItems == ["reveal"])
    }

    @Test("an app with a built-in terminal's bundle identifier, in any case, has to be a terminal: a terminal handed a file runs it", arguments: [
        ("com.apple.Terminal", "editor"), ("com.apple.terminal", "editor"), ("COM.APPLE.TERMINAL", "general"), ("com.mitchellh.ghostty", "editor"), ("com.googlecode.iterm2", "general")
    ])
    func aTerminalsBundleIdentifierWithAnotherRoleIsRefused(bundle: String, role: String) {
        let result = ConfigParser.parse("[[app]]\nid = \"mine\"\nname = \"Mine\"\nbundle_id = \"\(bundle)\"\nrole = \"\(role)\"\n")
        #expect(result.hasErrors && result.config.apps.isEmpty, "\(bundle) as \(role)")
        #expect(result.diagnostics.contains { $0.message.contains("a terminal handed a file runs it") })
        let several = ConfigParser.parse("[[app]]\nid = \"mine\"\nname = \"Mine\"\nbundle_ids = [\"com.example.x\", \"\(bundle)\"]\nrole = \"\(role)\"\n")
        #expect(several.hasErrors && several.config.apps.isEmpty, "the second of several identifiers counts as well")
        let fine = ConfigParser.parse("[[app]]\nid = \"mine\"\nname = \"Mine\"\nbundle_id = \"\(bundle)\"\nrole = \"terminal\"\n")
        #expect(!fine.hasErrors && fine.config.apps.map(\.role) == [.terminal], "a terminal stays a terminal")
        #expect(!ConfigParser.parse("[[app]]\nid = \"mine\"\nname = \"Mine\"\nbundle_id = \"com.example.editor\"\nrole = \"editor\"\n").hasErrors)
    }

    /// A zero-width joiner made "Hel\u{200D}per" another name than "Helper", though both show as "Helper Here"; and a title of one's own could repeat
    /// a built-in start option in the language that the menu shows it in ("Letzte Sitzung fortsetzen" next to the German built-in "continue").
    @Test func twoNamesThatReadAlikeAreOneNameAndABuiltInTitleIsTakenInEveryLanguage() {
        let joined = ConfigParser.parse("[agent.a]\nname = \"Helper\"\ncommand = \"a\"\n\n[agent.b]\nname = \"Hel\u{200D}per\"\ncommand = \"b\"\n")
        #expect(joined.hasErrors && joined.config.customAgents.map(\.id) == ["a"], "\(joined.diagnostics)")
        #expect(ConfigParser.parse("[agent.work]\nname = \"Cla\u{200D}ude Code\"\ncommand = \"claude\"\n").hasErrors, "next to the built-in Claude Code")
        #expect(ConfigParser.parse("[agent.work]\nname = \"Ｃｌａｕｄｅ Code\"\ncommand = \"claude\"\n").hasErrors, "full-width letters read the same")
        // Letters of another script that are drawn as Latin ones: a Cyrillic С and о, a Greek Ο, and mathematical bold.
        for name in ["\u{0421}laude Code", "Claude C\u{043E}de", "Claude C\u{039F}DE", "\u{1D402}laude Code"] {
            #expect(ConfigParser.parse("[agent.work]\nname = \"\(name)\"\ncommand = \"claude\"\n").hasErrors, "\(name.debugDescription) reads as Claude Code")
        }
        let german = Localizer(languages: ["de"]).string(.variantContinue)
        let translated = ConfigParser.parse("[[agent.claude.variant]]\nid = \"mine\"\ntitle = \"\(german)\"\narguments = [\"--a\"]\n")
        #expect(translated.hasErrors, "\(german) is what the German menu calls the built-in start option")
        #expect(!ConfigParser.parse("[agent.a]\nname = \"Helper Two\"\ncommand = \"a\"\n").hasErrors)
    }

    @Test func anAgentIsNotCalledWhatAnotherAgentIsCalledAndNeitherIsAStartOptionOfOneAgent() {
        let twice = ConfigParser.parse("[agent.a]\nname = \"Same\"\ncommand = \"a\"\n\n[agent.b]\nname = \" same \"\ncommand = \"b\"\n")
        #expect(twice.hasErrors && twice.config.customAgents.map(\.id) == ["a"], "the second is left out, whatever the case and the spaces")
        #expect(twice.diagnostics.contains { $0.message.contains("another agent is already called") })
        let builtIn = ConfigParser.parse("[agent.work]\nname = \"Claude Code\"\ncommand = \"claude --model x\"\n")
        #expect(builtIn.hasErrors && builtIn.config.customAgents.isEmpty, "a built-in agent's name is taken as well")
        #expect(!ConfigParser.parse("[agent.work]\nname = \"Claude Code (work)\"\ncommand = \"claude\"\n").hasErrors)
        let variants = ConfigParser.parse("[[agent.claude.variant]]\nid = \"a\"\ntitle = \"Fast\"\narguments = [\"--a\"]\n\n[[agent.claude.variant]]\nid = \"b\"\ntitle = \"fast\"\narguments = [\"--b\"]\n")
        #expect(variants.hasErrors && variants.config.agent(id: "claude")?.variants.map(\.id).contains("b") == false && variants.config.agent(id: "claude")?.variants.map(\.id).contains("a") == true)
        let continued = ConfigParser.parse("[[agent.claude.variant]]\nid = \"mine\"\ntitle = \"\(KnownAgents.agent(id: "claude")?.variants.first?.title ?? "")\"\narguments = [\"--a\"]\n")
        #expect(continued.hasErrors, "a built-in start option's title is taken")
        let elsewhere = ConfigParser.parse("[[agent.claude.variant]]\nid = \"a\"\ntitle = \"Fast\"\narguments = [\"--a\"]\n\n[[agent.codex.variant]]\nid = \"a\"\ntitle = \"Fast\"\narguments = [\"--a\"]\n")
        #expect(!elsewhere.hasErrors, "two agents may each have a start option of one title")
    }

    @Test func aNameOnABuiltInAgentAndBothBundleKeysAreSaidToDoNothing() {
        let named = ConfigParser.parse("[agent.claude]\nname = \"Other\"\n")
        #expect(!named.hasErrors && named.diagnostics.contains { $0.severity == .warning && $0.message.contains("keeps its name") })
        let both = ConfigParser.parse("[[app]]\nid = \"x\"\nname = \"X\"\nbundle_id = \"com.example.a\"\nbundle_ids = [\"com.example.b\"]\n")
        #expect(!both.hasErrors && both.diagnostics.contains { $0.severity == .warning && $0.message.contains("bundle_id is ignored") } && both.config.apps.first?.bundleIDs == ["com.example.b"])
    }

    @Test func anActionListedTwiceInTheQuickActionsIsListedOnce() {
        let result = ConfigParser.parse("[services]\nitems = [\"open.terminal\", \"agent.claude\", \"open.terminal\"]\n")
        #expect(result.config.serviceItems == ["open.terminal", "agent.claude"] && result.diagnostics.contains { $0.message.contains("listed twice") })
    }

    @Test func aNameLongerThanAFileSystemTakesIsRefusedWhereItIsWrittenAndATemplateStartsSmall() {
        let long = String(repeating: "A", count: ConfigBuilder.longestName + 1), fits = String(repeating: "A", count: ConfigBuilder.longestName)
        for text in ["[agent.work]\nname = \"\(long)\"\ncommand = \"work\"\n", "[[app]]\nid = \"x\"\nname = \"\(long)\"\nbundle_id = \"com.example.x\"\n",
                     "[[preset]]\nid = \"p\"\ntitle = \"\(long)\"\nprompt = \"Look at {files}.\"\n", "[[new_file.template]]\nid = \"t\"\ntitle = \"\(long)\"\nextension = \"t\"\n",
                     "[copy_path]\ntitle = \"\(long)\"\n"] {
            let result = ConfigParser.parse(text)
            #expect(result.hasErrors && result.diagnostics.contains { $0.message.contains("is longer than 120 characters") }, Comment(rawValue: text))
        }
        #expect(!ConfigParser.parse("[agent.work]\nname = \"\(fits)\"\ncommand = \"work\"\n").hasErrors, "120 characters fit")
        let big = String(repeating: "x", count: ConfigBuilder.largestContents + 1)
        let heavy = ConfigParser.parse("[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\ncontents = \"\(big)\"\n")
        #expect(heavy.hasErrors && !heavy.config.newFile.templates.contains { $0.id == "t" } && heavy.diagnostics.contains { $0.message.contains("a new file starts small") })
        let ok = ConfigParser.parse("[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\ncontents = \"\(String(big.dropFirst()))\"\n")
        #expect(!ok.hasErrors && ok.config.newFile.templates.first?.contents.utf8.count == ConfigBuilder.largestContents)
    }

    @Test func wrongTypeIsAnError() throws {
        let result = ConfigParser.parse("[general]\nterminal = 3\n")
        let error = try #require(result.diagnostics.first)
        #expect(error.severity == .error)
        #expect(error.path == "general.terminal")
        #expect(result.config.terminal == nil)
    }

    @Test func unknownTerminalListsTheKnownOnes() throws {
        let result = ConfigParser.parse("[general]\nterminal = \"ghostyy\"\n")
        let error = try #require(result.diagnostics.first)
        #expect(error.message.contains("unknown terminal"))
        #expect(error.message.contains("ghostty"))
        #expect(error.suggestion == "did you mean \"ghostty\"?")
    }

    @Test func unknownEditorSuggestsAnApp() throws {
        let result = ConfigParser.parse("[general]\neditor = \"vscod\"\n")
        let error = try #require(result.diagnostics.first)
        #expect(error.suggestion == "did you mean \"vscode\"?")
    }

    @Test func badEnumValue() throws {
        let result = ConfigParser.parse("[new_file]\nthen = \"launch\"\n")
        let error = try #require(result.diagnostics.first)
        #expect(error.path == "new_file.then")
        #expect(error.message.contains("reveal"))
    }

    @Test func futureVersionIsRejected() {
        #expect(ConfigParser.parse("version = 2\n").hasErrors)
    }

    @Test func customAgentNeedsNameAndCommand() throws {
        let result = ConfigParser.parse("[agent.mine]\nname = \"Mine\"\n")
        #expect(result.hasErrors)
        #expect(result.config.agent(id: "mine") == nil)
    }

    @Test func appNeedsABundleID() {
        #expect(ConfigParser.parse("[[app]]\nid = \"x\"\nname = \"X\"\n").hasErrors)
    }

    @Test func badIdentifiersAreRejected() {
        #expect(ConfigParser.parse("[[app]]\nid = \"My App\"\nname = \"X\"\nbundle_id = \"a.b\"\n").hasErrors)
        #expect(ConfigParser.parse("[[new_file.template]]\nid = \"-x\"\ntitle = \"T\"\nextension = \"x\"\n").hasErrors)
    }

    @Test func templateExtensionHasNoDot() {
        #expect(ConfigParser.parse("[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \".txt\"\n").hasErrors)
    }

    @Test func agentTableWrittenAsAnArrayIsReported() {
        #expect(ConfigParser.parse("[[agent]]\nname = \"x\"\n").hasErrors)
    }

    @Test func menuAgentsAndCopyPathSettingsAreRead() {
        let result = ConfigParser.parse("""
        [general]
        agents = ["claude", "codex"]

        [menu]
        items = ["open-terminal", "-", "copy-path"]

        [copy_path]
        styles = ["absolute", "ai-mention"]
        """)
        #expect(result.diagnostics == [])
        #expect(result.config.enabledAgents == ["claude", "codex"])
        #expect(result.config.menuItems == ["open-terminal", "-", "copy-path"])
        #expect(result.config.copyPathStyles == [.absolute, .aiMention])
    }

    @Test func unknownAgentInTheListIsReportedWithASuggestion() throws {
        let result = ConfigParser.parse("[general]\nagents = [\"claud\"]\n")
        let error = try #require(result.diagnostics.first)
        #expect(error.path == "general.agents")
        #expect(error.suggestion == "did you mean \"claude\"?")
        #expect(result.config.enabledAgents.isEmpty)
    }

    @Test func customAgentCanBeEnabled() {
        let result = ConfigParser.parse("""
        [general]
        agents = ["mine"]

        [agent.mine]
        name = "Mine"
        command = "mine"
        """)
        #expect(result.diagnostics == [])
        #expect(result.config.enabledAgents == ["mine"])
    }

    @Test func unknownCopyPathStyleIsReported() throws {
        let result = ConfigParser.parse("[copy_path]\nstyles = [\"absolut\"]\n")
        let error = try #require(result.diagnostics.first)
        #expect(error.suggestion == "did you mean \"absolute\"?")
    }

    @Test func validConfigPartsApplyEvenWhenAnotherPartFails() {
        let result = ConfigParser.parse("[general]\nterminal = \"nope\"\neditor = \"zed\"\n")
        #expect(result.hasErrors)
        #expect(result.config.editor == "zed")
        #expect(result.config.terminal == nil)
    }
}

@Suite("ConfigSchema")
struct ConfigSchemaTests {
    @Test func markdownDocumentsEveryTopLevelKey() {
        let text = ConfigSchema.markdown()
        for key in ["version", "general.terminal", "new_file.then", "[[new_file.template]]", "[[app]]", "[agent.<id>]", "agent.<id>.launcher"] {
            #expect(text.contains(key), "missing \(key)")
        }
    }

    @Test func jsonSchemaIsValidJSONWithTheTopLevelProperties() throws {
        let object = ConfigSchema.jsonSchema()
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let decoded = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let properties = try #require(decoded["properties"] as? [String: Any])
        #expect(Set(properties.keys) == ["version", "disabled", "general", "menu", "open_with", "services", "copy_path", "new_file", "app", "agent", "preset", "updates"])
        #expect(decoded["$schema"] as? String == "http://json-schema.org/draft-07/schema#")
    }

    @Test func everyFullConfigKeyIsInTheSchema() {
        let result = ConfigParser.parse(fullConfig)
        #expect(!result.diagnostics.contains { $0.message == "unknown key" })
    }
}

@Suite("ConfigSchema documentation and JSON Schema")
struct ConfigSchemaDetailTests {
    private var schema: [String: Any] { ConfigSchema.jsonSchema() }

    private func property(_ path: [String]) -> [String: Any]? {
        var node: [String: Any]? = schema
        for key in path {
            var next = (node?["properties"] as? [String: Any])?[key] as? [String: Any]
            if next == nil, let items = node?["items"] as? [String: Any] { next = (items["properties"] as? [String: Any])?[key] as? [String: Any] }
            if next == nil, let extra = node?["additionalProperties"] as? [String: Any] { next = (extra["properties"] as? [String: Any])?[key] as? [String: Any] }
            node = next
        }
        return node
    }

    @Test func theDocumentationNamesEveryWayTheConfigIsLocated() {
        let text = ConfigSchema.markdown()
        for name in ["RH_CONFIG", "RH_CONFIG_DIR", "XDG_CONFIG_HOME", "RH_LOG_DIR", "RH_HOME", "--strict"] {
            #expect(text.contains(name), "the config reference does not mention \(name)")
        }
    }

    @Test func theDocumentationExplainsGroupsAndWhatHappensAfterANewFile() {
        let text = ConfigSchema.markdown()
        for fragment in ["open-with (", "agents-more (", "else in the default editor", "opens in the app this Mac uses for that kind of document", "New <title>"] {
            #expect(text.contains(fragment), "missing: \(fragment)")
        }
    }

    @Test func theSchemaRequiresWhatTheValidatorRequires() throws {
        let template = try #require(property(["new_file", "template"]))
        _ = template
        let templates = try #require((property(["new_file"])?["properties"] as? [String: Any])?["template"] as? [String: Any])
        #expect((templates["items"] as? [String: Any])?["required"] as? [String] == ["id", "title", "extension"])
        let apps = try #require((schema["properties"] as? [String: Any])?["app"] as? [String: Any])
        let appItems = try #require(apps["items"] as? [String: Any])
        #expect(appItems["required"] as? [String] == ["id", "name"])
        #expect((appItems["anyOf"] as? [[String: Any]])?.count == 2)
    }

    @Test func theSchemaListsTheAllowedValues() throws {
        #expect(property(["version"])?["enum"] as? [Int] == [1])
        let styles = try #require(property(["copy_path", "styles"]))
        #expect((styles["items"] as? [String: Any])?["enum"] as? [String] == PathStyle.allCases.map(\.rawValue))
        #expect(property(["new_file", "then"])?["enum"] as? [String] == ["reveal", "open", "nothing"])
    }

    @Test func idsMustLookLikeIds() throws {
        let apps = try #require((schema["properties"] as? [String: Any])?["app"] as? [String: Any])
        let id = try #require(((apps["items"] as? [String: Any])?["properties"] as? [String: Any])?["id"] as? [String: Any])
        #expect(id["pattern"] as? String == ConfigSchema.appIdentifierPattern)
        let agents = try #require((schema["properties"] as? [String: Any])?["agent"] as? [String: Any])
        #expect((agents["propertyNames"] as? [String: Any])?["pattern"] as? String == ConfigSchema.identifierPattern)
    }

    @Test("the schema's id pattern and the parser's id rule accept exactly the same ids",
          arguments: ["a", "a-b", "0", "0a", "a0-", "-a", "-", "--x", "A", "a_b", "a b", "", "é", "a.b", "a/b", "x\n"])
    func theIdPatternMatchesTheParser(id: String) throws {
        // ICU's `$` also matches before a final line feed, which ECMA-262 (the dialect JSON Schema names) does
        // not, so the match has to cover the whole text to count.
        let regex = try NSRegularExpression(pattern: ConfigSchema.identifierPattern)
        let whole = NSRange(id.startIndex..., in: id)
        let matches = regex.firstMatch(in: id, range: whole)?.range == whole
        #expect(matches == IDRule.isValid(id), "pattern and parser disagree about \(id.debugDescription)")
    }

    @Test("the schema's extension pattern and the parser's extension rule agree",
          arguments: ["md", "tar", "a b", "", ".md", "m.d", "a/b", "a\u{0}b", "mdé", "m\u{301}/d"])
    func theExtensionPatternMatchesTheParser(ext: String) throws {
        let template = try #require(ConfigSchema.root.first { $0.key == "new_file" }?.child("template")?.child("extension"))
        let regex = try NSRegularExpression(pattern: try #require(template.pattern))
        let whole = NSRange(ext.startIndex..., in: ext)
        let matches = regex.firstMatch(in: ext, range: whole)?.range == whole
        let parsed = ConfigParser.parse("[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \(try JSONValueString.quote(ext))\n")
        let accepted = !parsed.hasErrors && parsed.config.newFile.templates.contains { $0.id == "t" }
        #expect(matches == accepted, "pattern and parser disagree about \(ext.debugDescription)")
    }

    @Test func knownTerminalsAreSuggestedNotEnforced() throws {
        let terminal = try #require(property(["general", "terminal"]))
        #expect(terminal["enum"] == nil)
        #expect((terminal["examples"] as? [String])?.contains("ghostty") == true)
    }
}

@Suite("Documentation topics")
struct DocumentationTopicTests {
    @Test func everyListedTopicHasText() {
        // The MCP guide is written by RightHereMCP, which reads the tools from the code (`Guides`); every other topic has its text here.
        for topic in Documentation.topics where topic != Documentation.mcpTopic {
            #expect(Documentation.text(for: topic)?.isEmpty == false, "no text for \(topic)")
        }
        #expect(Documentation.topics.first == "start", "the quick start is listed first")
        #expect(Documentation.text(for: "nope") == nil)
    }

    @Test func theListingAndTheSuggestionComeFromTheSameTopics() {
        for topic in Documentation.topics { #expect(Documentation.listing.contains("  \(topic) ")) }
        #expect(Documentation.closestTopic(to: "troubleshoot") == "troubleshooting")
        #expect(Documentation.closestTopic(to: "") == nil)
        #expect(Documentation.closestTopic(to: "zzz") == nil)
    }

    @Test func theTroubleshootingGuideMatchesTheFileInTheRepository() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/TROUBLESHOOTING.md")
        let source = try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(Documentation.text(for: "troubleshooting")?.trimmingCharacters(in: .whitespacesAndNewlines) == source)
    }
}

@Suite("Config text that used to trap the TOML library")
struct TrappingTextTests {
    @Test("a text cut off inside an open bracket is a syntax error", arguments: ["[\"\"", "[ ''", "[[\"\"", "x = 1\n[\"\"", "[\"\".\"\""])
    func truncatedHeader(text: String) {
        let result = ConfigParser.parse(text)
        #expect(result.hasErrors)
    }

    @Test func aValidFileWithoutAFinalNewlineStillParses() {
        #expect(!ConfigParser.parse("[general]\nterminal = \"ghostty\"").hasErrors)
    }
}

@Suite("Truncated configs")
struct TruncatedConfigTests {
    /// A file cut off anywhere (a disk that filled up, a half-saved editor buffer) must be a diagnostic, never a crash:
    /// the TOML library traps on some inputs that end at an unlucky byte.
    @Test func everyPrefixOfARealConfigParses() {
        let template = ConfigTemplate.render(DetectedEnvironment(terminal: "ghostty", editor: "vscode", agents: ["claude", "codex"]))
        for text in [template, fullConfig] {
            let bytes = Array(text.utf8)
            for length in 0...bytes.count {
                guard let prefix = String(bytes: bytes[0..<length], encoding: .utf8) else { continue }
                _ = ConfigParser.parse(prefix)
            }
        }
    }

    @Test func everyOpenBracketCutOffAfterAKeyOrAQuotePairIsAnErrorNotACrash() {
        var failures: [String] = []
        for lead in ["", "x = 1\n", "[general]\n", "  "] {
            for open in ["[", "[[", "[ ", "[a.", "[[a.", "x = [", "x = {", "x = [[", "x = {a=", "x = {a = ["] {
                for tail in ["\"\"", "''", "\"a\"", "'a'", "\"\".\"\"", "''.''", "a", "a.b", "1", "\"\" ", ""] {
                    let result = ConfigParser.parse(lead + open + tail)
                    if !result.hasErrors { failures.append(lead + open + tail) }
                }
            }
        }
        #expect(failures.isEmpty, "parsed without an error: \(failures.prefix(5))")
    }

    @Test func theSameWithEveryByteReplacedByAQuoteOrBracket() {
        let bytes = Array(fullConfig.utf8)
        for index in stride(from: 0, to: bytes.count, by: 3) {
            for replacement in [UInt8(ascii: "\""), UInt8(ascii: "'"), UInt8(ascii: "["), UInt8(ascii: "]"), UInt8(ascii: "{"), UInt8(ascii: "="), UInt8(ascii: "\n")] {
                var changed = bytes
                changed[index] = replacement
                if let text = String(bytes: changed, encoding: .utf8) { _ = ConfigParser.parse(text); _ = ConfigParser.parse(String(text.dropLast(text.count / 2))) }
            }
        }
    }
}
