import Foundation
import Testing
@testable import RightHereCore

@Suite("Config strictness")
struct ConfigStrictnessTests {
    private func parse(_ text: String) -> ConfigLoadResult { ConfigParser.parse(text) }

    @Test func aDuplicateAppIdIsAnErrorAndTheFirstWins() {
        let result = parse("""
        [[app]]
        id = "tower"
        name = "First"
        bundle_id = "a.b.c"

        [[app]]
        id = "tower"
        name = "Second"
        bundle_id = "d.e.f"
        """)
        #expect(result.hasErrors)
        #expect(result.diagnostics.contains { $0.message.contains("duplicate app id") && $0.path == "app.2.id" })
        #expect(result.config.apps.map(\.name) == ["First"])
    }

    @Test func anAppWithABuiltInIdReplacesItAndIsWarnedAbout() throws {
        let result = parse("""
        [[app]]
        id = "typora"
        name = "My Typora"
        bundle_id = "com.example.typora"
        role = "editor"
        """)
        #expect(!result.hasErrors)
        let warning = try #require(result.diagnostics.first { $0.severity == .warning })
        #expect(warning.message.contains("replaces the built-in app \"typora\""))
        #expect(result.config.app(id: "typora")?.name == "My Typora")
        // The listing has one Typora, the replacement, not two.
        let typoras = result.config.allApps.filter { $0.id == "typora" }
        #expect(typoras.map(\.name) == ["My Typora"])
        #expect(Set(result.config.allApps.map(\.id)).count == result.config.allApps.count)
    }

    @Test func aBuiltInTerminalRedefinedAsAnEditorIsRefusedAndTheBuiltInOneStaysTheDefaultTerminal() throws {
        let result = parse("""
        [general]
        terminal = "ghostty"

        [[app]]
        id = "ghostty"
        name = "Ghostty as an editor"
        bundle_id = "com.mitchellh.ghostty"
        role = "editor"
        """)
        // The entry itself is refused (a terminal handed a file runs it), so it replaces nothing: the choice reads the built-in terminal.
        let error = try #require(result.diagnostics.first { $0.severity == .error })
        #expect(error.message.contains("a terminal handed a file runs it") && result.config.apps.isEmpty)
        #expect(result.config.terminal == "ghostty")
    }

    @Test func aRedefinedTerminalKeepsWorkingAsTheDefaultWhenItIsStillATerminal() {
        let result = parse("""
        [general]
        terminal = "ghostty"

        [[app]]
        id = "ghostty"
        name = "My Ghostty"
        bundle_id = "com.example.ghostty"
        role = "terminal"
        """)
        #expect(!result.hasErrors)
        #expect(result.config.terminal == "ghostty")
    }

    @Test func aTerminalCannotBeTheDefaultEditor() throws {
        let result = parse("""
        [general]
        editor = "ghostty"
        """)
        let error = try #require(result.diagnostics.first { $0.path == "general.editor" && $0.severity == .error })
        #expect(error.message.contains("is a terminal"))
        #expect(result.config.editor == nil)
    }

    @Test func aGeneralRoleAppMayBeTheDefaultEditor() {
        let result = parse("""
        [general]
        editor = "viewer"

        [[app]]
        id = "viewer"
        name = "Viewer"
        bundle_id = "com.example.viewer"
        """)
        #expect(!result.hasErrors)
        #expect(result.config.editor == "viewer")
    }

    @Test func aCustomAgentThatIsNotInTheAgentsListIsWarnedAboutBecauseTheMenuHidesIt() throws {
        let result = parse("""
        [agent.lazygit]
        name = "lazygit"
        command = "lazygit"
        """)
        let warning = try #require(result.diagnostics.first { $0.path == "agent.lazygit" })
        #expect(warning.severity == .warning)
        #expect(warning.message.contains("general.agents"))
        let listed = parse("""
        [general]
        agents = ["lazygit"]
        [agent.lazygit]
        name = "lazygit"
        command = "lazygit"
        """)
        #expect(listed.diagnostics.isEmpty)
    }

    @Test func oneBadAgentCommandIsOneErrorNotThree() {
        let result = parse("""
        [general]
        agents = ["lazygit"]
        [agent.lazygit]
        name = "lazygit"
        command = "lazygit\\nrm -rf ~"
        """)
        let errors = result.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, Comment(rawValue: "\(errors.map(\.message))"))
        #expect(errors.first?.path == "agent.lazygit.command")
    }

    @Test func aDuplicateTemplateIdIsAnError() {
        let result = parse("""
        [[new_file.template]]
        id = "py"
        title = "Python"
        extension = "py"

        [[new_file.template]]
        id = "py"
        title = "Python Again"
        extension = "py"
        """)
        #expect(result.diagnostics.contains { $0.message.contains("duplicate template id") })
        #expect(result.config.newFile.templates.map(\.title) == ["Python"])
    }

    @Test func aVariantIdThatAgentsAlreadyHasIsAnError() {
        let result = parse("""
        [agent.claude]
        [[agent.claude.variant]]
        id = "continue"
        title = "Mine"
        arguments = ["-c"]

        [[agent.claude.variant]]
        id = "opus"
        title = "Opus"
        arguments = ["--model", "opus"]

        [[agent.claude.variant]]
        id = "opus"
        title = "Opus Again"
        """)
        #expect(result.diagnostics.filter { $0.message.contains("is already used by agent") }.count == 2)
        #expect(result.config.agent(id: "claude")?.variants.map(\.id) == ["continue", "resume", "opus"])
    }

    @Test("a template file name cannot leave the folder", arguments: ["../escaped", "a/b", ".", "..", ""])
    func aTemplateBaseNameStaysInsideTheFolder(baseName: String) {
        let result = parse("""
        [[new_file.template]]
        id = "x"
        title = "X"
        base_name = "\(baseName)"
        extension = "txt"
        """)
        #expect(result.hasErrors)
        #expect(result.diagnostics.contains { $0.path.hasSuffix("base_name") })
        #expect(result.config.newFile.templates == NewFileTemplate.builtIn)
    }

    @Test func anExtensionWithASlashHiddenBehindACombiningMarkIsRefused() {
        let result = parse("""
        [[new_file.template]]
        id = "x"
        title = "X"
        extension = "md/\u{301}x"
        """)
        #expect(result.hasErrors)
    }

    @Test("an agent command that cannot be typed into a terminal is refused when the file is read", arguments: ["claude\nrm -rf ~", "claude\u{1b}[2J", "a\rb"])
    func aCommandWithControlCharactersIsAnError(command: String) {
        let escaped = command.unicodeScalars.map { $0.value < 0x20 ? String(format: "\\u%04X", $0.value) : String($0) }.joined()
        let result = parse("[agent.claude]\ncommand = \"\(escaped)\"\n")
        #expect(result.diagnostics.contains { $0.path == "agent.claude.command" && $0.severity == .error })
        #expect(result.config.agent(id: "claude")?.command == "claude")
    }

    @Test func aCopyPathTitleWithAControlCharacterIsRefusedLikeEveryOtherName() {
        let result = parse("[copy_path]\ntitle = \"A\\u001B[31mRED\\u001B]0;pwned\\u0007Z\"\n")
        #expect(result.config.copyPathTitle == nil)
        #expect(result.diagnostics.contains { $0.severity == .error && $0.path == "copy_path.title" })
        #expect(parse("[copy_path]\ntitle = \"Copy it\"\n").config.copyPathTitle == "Copy it")
    }

    /// An empty title is the default one: what this Mac's own file writes to give the default where config.toml names another title. It made an entry with no title before.
    @Test func anEmptyCopyPathTitleIsTheDefaultOneAndNoError() {
        for text in ["[copy_path]\ntitle = \"\"\n", "[copy_path]\ntitle = \"   \"\n"] {
            let result = parse(text)
            #expect(result.config.copyPathTitle == nil && result.diagnostics.isEmpty, "\(text): \(result.diagnostics.map(\.message))")
        }
        let layered = ConfigLayers.load(base: .text("[copy_path]\ntitle = \"Path\"\n"), local: .text("[copy_path]\ntitle = \"\"\n"))
        #expect(layered.config.copyPathTitle == nil && layered.diagnostics.isEmpty)
    }

    @Test("terminal_placement accepts valid placement names and defaults to a window", arguments: [
        ("window", TerminalPlacement.newWindow),
        ("tab", .newTab),
        ("split-right", .splitRight),
        ("split-down", .splitDown)
    ])
    func terminalPlacement(name: String, expected: TerminalPlacement) {
        let result = parse("[general]\nterminal_placement = \"\(name)\"\n")
        #expect(result.diagnostics.isEmpty)
        #expect(result.config.terminalPlacement == expected)
        #expect(parse("").config.terminalPlacement == .newWindow)
    }

    @Test func anUnknownPlacementIsAnErrorWithAReplacement() throws {
        let result = parse("[general]\nterminal_placement = \"tabs\"\n")
        let diagnostic = try #require(result.diagnostics.first)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.replacement == "tab")
        #expect(result.config.terminalPlacement == .newWindow)
    }

    @Test func theLanguageIsOneTheAppHasAndWhatThePersonReadsFollowsIt() throws {
        let german = parse("[general]\nlanguage = \"de\"\n")
        #expect(german.diagnostics.isEmpty && german.config.language == "de")
        #expect(german.config.localizer.string(.menuNewText) == Localizer(languages: ["de"]).string(.menuNewText))
        #expect(parse("").config.language == nil && parse("").config.localizer == .system, "no language follows the system's")
        let unknown = parse("[general]\nlanguage = \"klingon\"\n")
        #expect(unknown.diagnostics.first?.severity == .error && unknown.config.language == nil)
    }

    @Test func aTemplateCanNameTheAppThatOpensIt() {
        let result = parse("""
        [new_file]
        then = "open"

        [[new_file.template]]
        id = "md"
        title = "Markdown"
        extension = "md"
        open_with = "typora"
        """)
        #expect(result.diagnostics.isEmpty)
        #expect(result.config.newFile.templates.first?.openWith == "typora")
    }

    @Test func anUnknownOpenWithAppIsAnErrorWithASuggestion() throws {
        let result = parse("""
        [[new_file.template]]
        id = "md"
        title = "Markdown"
        extension = "md"
        open_with = "typoraa"
        """)
        let diagnostic = try #require(result.diagnostics.first)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.path == "new_file.template.1.open_with")
        #expect(diagnostic.replacement == "typora")
        #expect(result.config.newFile.templates.first?.openWith == nil)
    }

    @Test("open_with can never name a terminal: a terminal handed a file runs it", arguments: ["terminal", "ghostty", "iterm"])
    func openWithRefusesATerminal(app: String) throws {
        let result = parse("""
        [[new_file.template]]
        id = "cmd"
        title = "Command"
        extension = "command"
        open_with = "\(app)"
        """)
        let error = try #require(result.diagnostics.first { $0.path == "new_file.template.1.open_with" && $0.severity == .error })
        #expect(error.message.contains("terminal"))
        #expect(result.config.newFile.templates.first { $0.id == "cmd" }?.openWith == nil, "the setting must not survive")
    }

    @Test func openWithRefusesAnAppTheConfigTurnedIntoATerminal() throws {
        let result = parse("""
        [[app]]
        id = "viewer"
        name = "Viewer"
        bundle_id = "com.example.viewer"
        role = "terminal"

        [[new_file.template]]
        id = "x"
        title = "X"
        extension = "x"
        open_with = "viewer"
        """)
        #expect(result.diagnostics.contains { $0.path == "new_file.template.1.open_with" && $0.severity == .error })
    }

    @Test func openWithMayNameAnAppTheConfigDefines() {
        let result = parse("""
        [[app]]
        id = "mine"
        name = "Mine"
        bundle_id = "a.b.c"
        role = "editor"

        [[new_file.template]]
        id = "md"
        title = "Markdown"
        extension = "md"
        open_with = "mine"
        """)
        #expect(result.diagnostics.isEmpty)
    }

    @Test func aTypoCarriesTheLikelyReplacementForTools() throws {
        let result = parse("[general]\nagnts = [\"codex\"]\n")
        let diagnostic = try #require(result.diagnostics.first)
        #expect(diagnostic.severity == .warning)
        #expect(diagnostic.suggestion == "did you mean \"agents\"?")
        #expect(diagnostic.replacement == "agents")
    }

    @Test func aWrongValueCarriesTheReplacementToo() throws {
        let result = parse("[general]\nterminal = \"ghostyy\"\n")
        let diagnostic = try #require(result.diagnostics.first)
        #expect(diagnostic.replacement == "ghostty")
    }

    @Test func aDiagnosticWithoutACandidateHasNoReplacement() throws {
        let result = parse("[general]\nzzzzzzzzzz = 1\n")
        let diagnostic = try #require(result.diagnostics.first)
        #expect(diagnostic.replacement == nil)
    }

    @Test func aTypoedMenuEntryIsWarnedAboutWithAReplacement() throws {
        let result = parse("[menu]\nitems = [\"open-terminl\"]\n")
        let diagnostic = try #require(result.diagnostics.first)
        #expect(diagnostic.severity == .warning)
        #expect(diagnostic.replacement == "open-terminal")
    }
}

@Suite("Config diagnostics for lists and commands")
struct ConfigListDiagnosticTests {
    @Test func anEmptyAgentCommandIsAnError() {
        for command in ["", "   "] {
            let result = ConfigParser.parse("[general]\nagents = [\"mine\"]\n[agent.mine]\nname = \"Mine\"\ncommand = \"\(command)\"\n")
            #expect(result.hasErrors && result.diagnostics.contains { $0.message.contains("command is empty") }, Comment(rawValue: "\(result.diagnostics)"))
        }
    }

    @Test func anActionIdThatNamesNothingIsWarnedAbout() {
        let text = "[menu]\nitems = [\"agent.nosuch\", \"open.terminal@nosuch\", \"new-file.zzz\", \"agent.claude.contiune\", \"agent.cluade\", \"open.terminal\", \"agent.claude.continue\"]\n"
        let warnings = ConfigParser.parse(text).diagnostics.filter { $0.severity == .warning }
        #expect(warnings.count == 5, Comment(rawValue: "\(warnings)"))
        #expect(warnings.contains { $0.message.contains("agent.cluade") && $0.replacement == "agent.claude" })
        #expect(warnings.contains { $0.message.contains("agent.claude.contiune") && $0.replacement == "agent.claude.continue" })
    }

    @Test func anAgentListedTwiceIsWarnedAboutAndEnabledOnce() {
        let result = ConfigParser.parse("[general]\nagents = [\"claude\", \"claude\", \"codex\"]\n")
        #expect(result.diagnostics.contains { $0.severity == .warning && $0.message.contains("listed twice") })
        #expect(result.config.enabledAgents == ["claude", "codex"])
    }

    @Test func aStyleListedTwiceIsWarnedAboutAndKeptOnce() {
        let result = ConfigParser.parse("[copy_path]\nstyles = [\"name\", \"absolute\", \"name\"]\n")
        #expect(result.diagnostics.contains { $0.severity == .warning && $0.message.contains("listed twice") })
        #expect(result.config.copyPathStyles == [.name, .absolute])
    }

    @Test func anEmptyMenuIsWarnedAbout() {
        for items in ["[]", "[\"-\"]"] {
            let result = ConfigParser.parse("[menu]\nitems = \(items)\n")
            #expect(result.diagnostics.contains { $0.severity == .warning && $0.message.contains("menu will be empty") })
        }
        #expect(!ConfigParser.parse("[menu]\nitems = [\"copy-path\"]\n").diagnostics.contains { $0.message.contains("menu will be empty") })
    }
}
