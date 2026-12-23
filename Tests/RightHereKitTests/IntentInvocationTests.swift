import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

@Suite("App Intent invocation")
struct IntentInvocationTests {
    @Test func aFolderTravelsAfterADoubleDashAsOneArgument() throws {
        let folder = "/Users/me/my code/-rf; touch x"
        #expect(try IntentCommand.openTerminal(folder: folder).arguments() == ["run", "open.terminal", "--origin", "cli", "--json", "--", folder])
        #expect(try IntentCommand.startAgent(agent: "claude", folder: folder).arguments() == ["run", "agent.claude", "--origin", "cli", "--json", "--", folder])
        #expect(try IntentCommand.startAgent(agent: "claude", folder: folder, prompt: "--safe\nWhat is new? ").arguments()
            == ["run", "agent.claude", "--origin", "cli", "--json", "--prompt=--safe What is new?", "--", folder])
        #expect(try IntentCommand.startAgent(agent: "claude", folder: folder, prompt: " \n").arguments() == ["run", "agent.claude", "--origin", "cli", "--json", "--", folder])
        #expect(try IntentCommand.newFile(template: "md", folder: folder).arguments() == ["run", "new-file.md", "--origin", "cli", "--json", "--", folder])
        #expect(try IntentCommand.copyPath(style: .gitRelative, path: folder).arguments() == ["run", "copy-path.git-relative", "--origin", "cli", "--json", "--", folder])
    }

    @Test func anIdThatIsNotOneWordIsRefused() {
        for bad in ["", "claude.continue", "claude@ghostty", "a b", "x;y", "../x"] {
            #expect(throws: IntentCommand.Invalid.self) { try IntentCommand.startAgent(agent: bad, folder: "/tmp").arguments() }
            #expect(throws: IntentCommand.Invalid.self) { try IntentCommand.newFile(template: bad, folder: "/tmp").arguments() }
        }
    }

    @Test func aRelativePathIsRefused() {
        #expect(throws: IntentCommand.Invalid.self) { try IntentCommand.openTerminal(folder: "code").arguments() }
        #expect(throws: IntentCommand.Invalid.self) { try IntentCommand.openTerminal(folder: "").arguments() }
    }

    @Test func everyPathStyleMakesAnActionIDThatParses() throws {
        for style in PathStyle.allCases {
            let arguments = try IntentCommand.copyPath(style: style, path: "/tmp").arguments()
            #expect(ActionRef(parsing: arguments[1]) == .copyPath(style))
        }
    }

    @Test func agentsAreTheEnabledOrFoundOnes() throws {
        // The rows `rh agents --json` writes, written the way it writes them: the intents read the very type it prints.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let rows = Config(enabledAgents: ["claude"]).agentRows(found: ["claude", "codex"])
        #expect(IntentCatalog.agents(fromJSON: try encoder.encode(rows)) == [IntentChoice(id: "claude", name: "Claude Code"), IntentChoice(id: "codex", name: "Codex")])
        #expect(IntentCatalog.agents(fromJSON: Data()) == [])
    }

    /// Shortcuts runs a shared shortcut's actions without asking the person, and Start AI Agent asks before an agent that starts without asking starts in a folder
    /// the person did not pin. `rh agents --json` says so: the switch, or an alias of the login shell that adds the flag; an answer that cannot be read asks.
    @Test func anAgentStartsWithoutAskingWhenTheSwitchOrAnAliasSaysSoOrWhenNobodyCanTell() throws {
        let asking = try JSONEncoder().encode(Config(enabledAgents: ["claude"]).agentRows(found: ["claude"]))
        #expect(!IntentCatalog.startsWithoutAsking("claude", agentsJSON: asking))
        #expect(!IntentCatalog.startsWithoutAsking("claude", prompt: "What is new?", agentsJSON: asking))
        var switched = Config(enabledAgents: ["claude"])
        switched.agents["claude"] = .init(bypassPermissions: true)
        #expect(IntentCatalog.startsWithoutAsking("claude", agentsJSON: try JSONEncoder().encode(switched.agentRows(found: ["claude"]))))
        #expect(!IntentCatalog.startsWithoutAsking("claude", prompt: "What is new?", agentsJSON: try JSONEncoder().encode(switched.agentRows(found: ["claude"]))), "rh leaves the switch out")
        #expect(IntentCatalog.startsWithoutAsking("claude", prompt: " \n", agentsJSON: try JSONEncoder().encode(switched.agentRows(found: ["claude"]))), "a prompt without a word is a plain start")
        let alias = Config(enabledAgents: ["claude"]).agentRows(found: ["claude"], locations: ["claude": "alias claude='claude --dangerously-skip-permissions'"])
        #expect(IntentCatalog.startsWithoutAsking("claude", agentsJSON: try JSONEncoder().encode(alias)))
        #expect(IntentCatalog.startsWithoutAsking("claude", prompt: "What is new?", agentsJSON: try JSONEncoder().encode(alias)), "nothing takes the flag out of an alias")
        #expect(IntentCatalog.startsWithoutAsking("claude", agentsJSON: Data()), "an answer that cannot be read asks")
        #expect(IntentCatalog.startsWithoutAsking("no-such-agent", agentsJSON: asking), "an agent the answer does not list asks")
    }

    @Test func aPinnedFolderIsOneOfThePinsAsWritten() {
        let pins = Data(#"["/Users/me/code/app", "relative"]"#.utf8)
        #expect(IntentCatalog.isPinned("/Users/me/code/app", pinsJSON: pins))
        #expect(IntentCatalog.isPinned("/Users/me/code/app/", pinsJSON: pins))
        #expect(!IntentCatalog.isPinned("/Users/me/code/app/link/..", pinsJSON: pins), "a link before .. sends the path elsewhere")
        #expect(!IntentCatalog.isPinned("/Users/me/code/../code/app", pinsJSON: pins))
        #expect(!IntentCatalog.isPinned("/Users/me/code", pinsJSON: pins))
        #expect(!IntentCatalog.isPinned("/Users/me/code/app/sub", pinsJSON: pins))
        #expect(!IntentCatalog.isPinned("relative", pinsJSON: pins))
        #expect(!IntentCatalog.isPinned("/Users/me/code/app", pinsJSON: Data()))
    }

    @Test func anAgentThatWasNotLookedUpIsOfferedOnlyWhenEnabled() throws {
        let rows = Config(enabledAgents: ["claude"]).agentRows()
        #expect(IntentCatalog.agents(fromJSON: try JSONEncoder().encode(rows)) == [IntentChoice(id: "claude", name: "Claude Code")])
    }

    @Test func aNewFileTakesItsNameInThePersonsLanguagesAndTheArgumentsSayWhichTheyAre() throws {
        // Shortcuts ran `rh` without a language, so "Create New File" named the file in English while the Finder menu used the system's.
        let folder = "/Users/me/notes"
        #expect(try IntentCommand.newFile(template: "md", folder: folder).arguments(languages: ["de-DE", "en-US"])
            == ["run", "new-file.md", "--origin", "cli", "--json", "--language", "de-DE", "--language", "en-US", "--", folder])
        #expect(try IntentCommand.newFile(template: "md", folder: folder).arguments() == ["run", "new-file.md", "--origin", "cli", "--json", "--", folder])
    }

    @Test func theRunnerHandsRhThePersonsLanguages() async throws {
        let runner = FakeProcessRunner(results: [ProcessResult(status: 0, standardOutput: Self.ran(#"{"kind":"createFile","path":"/Users/me/notes/unbenannt 2.md","contents":""}"#))])
        let answer = try await IntentRunner(helper: "/Applications/Right Here.app/Contents/Helpers/rh", runner: runner, languages: ["de-DE"])
            .perform(.newFile(template: "md", folder: "/Users/me/notes"))
        #expect(answer == IntentAnswer(createdFile: "/Users/me/notes/unbenannt 2.md"))
        // And a limit below the app's own (60 seconds), so `rh` stops what it started and says so before it is stopped itself.
        #expect(runner.recorded.first?.arguments == ["run", "new-file.md", "--origin", "cli", "--json", "--language", "de-DE", "--time-limit", "50", "--", "/Users/me/notes"])
    }

    @Test func everyIntentKeyOfTheCompiledCatalogIsSaidByTheApp() throws {
        // What the intents are called (titles, descriptions, parameter names) is read by the system by key from the app's own
        // catalog, AppIntents.xcstrings. A key like that in the catalog compiled into Swift is a translation no code reads.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Apps/RightHere/Intents.swift"), encoding: .utf8)
        let intentKeys = LocalizationKey.allCases.filter { $0.rawValue.hasPrefix("intent.") }
        #expect(intentKeys.count >= 3)
        for key in intentKeys {
            let name = key.rawValue.split(separator: ".").enumerated().map { $0.offset == 0 ? String($0.element) : $0.element.prefix(1).uppercased() + $0.element.dropFirst() }.joined()
            #expect(source.contains(".\(name)"), "\(key.rawValue) is in the compiled catalog but the app never says it through Localizer")
        }
    }

    @Test func savedFoldersAreThePinnedOnesThenTheRecentOnesNotPinned() {
        let pins = Data(#"["/Users/tester/Projects/app", "/Users/tester/notes"]"#.utf8)
        let recents = Data(#"["/Users/tester/Projects/app", "/Users/tester/Downloads", "relative/one", "/Users/tester"]"#.utf8)
        #expect(IntentCatalog.folders(pinsJSON: pins, recentsJSON: recents, home: "/Users/tester") == [
            IntentFolder(path: "/Users/tester/Projects/app", name: "app", shown: "~/Projects/app", mark: .pinned),
            IntentFolder(path: "/Users/tester/notes", name: "notes", shown: "~/notes", mark: .pinned),
            IntentFolder(path: "/Users/tester/Downloads", name: "Downloads", shown: "~/Downloads", mark: .recent),
            IntentFolder(path: "/Users/tester", name: "tester", shown: "~", mark: .recent)
        ])
        #expect(IntentCatalog.folders(pinsJSON: Data(), recentsJSON: Data("not json".utf8), home: "/Users/tester") == [])
    }

    @Test func aSavedFolderOutsideTheHomeIsShownAsItIs() {
        #expect(IntentCatalog.folder(path: "/Volumes/Work/site", home: "/Users/tester", mark: .unlisted) == IntentFolder(path: "/Volumes/Work/site", name: "site", shown: "/Volumes/Work/site", mark: .unlisted))
        // "/Users/tester2" is not inside "/Users/tester".
        #expect(IntentCatalog.folder(path: "/Users/tester2/x", home: "/Users/tester", mark: .pinned).shown == "/Users/tester2/x")
        // A combining mark right after the slash hides the slash from a Character-level prefix test; the folder is still inside the home.
        #expect(IntentCatalog.folder(path: "/Users/tester/\u{301}x", home: "/Users/tester", mark: .recent).shown == "~/\u{301}x")
    }

    @Test func templatesComeFromTheNewFileActions() {
        let json = """
        [{"id":"reveal","title":"Reveal","shortTitle":"Reveal","group":"reveal","available":true},
         {"id":"new-file.md","title":"New Markdown File","shortTitle":"Markdown","group":"new-file","available":true},
         {"id":"new-file.bad","title":"New Bad","shortTitle":"Bad","group":"new-file","available":false}]
        """
        #expect(IntentCatalog.templates(fromJSON: Data(json.utf8)) == [IntentChoice(id: "md", name: "Markdown")])
    }

    @Test func aRefusalComesBackAsSentencesTheAppWritesInItsLanguage() throws {
        let json = #"{"ok":false,"error":"Unknown terminal \"nowhere\".","messages":[{"code":"refusal.unknownTerminal","args":["nowhere"],"text":"Unknown terminal \"nowhere\"."}]}"#
        let failed = ProcessResult(status: 1, standardOutput: json, standardError: "error: Unknown terminal \"nowhere\".\n")
        let failure = try #require(#expect(throws: IntentRunner.Failure.self) { try IntentRunner.interpret(failed) })
        #expect(failure.localizedDescription == "error: Unknown terminal \"nowhere\".")
        let german = Localizer(languages: ["de"]).describe(failure)
        #expect(german == Localizer(languages: ["de"]).render(.refusalUnknownTerminal("nowhere"), isolatingValues: true, escapingValues: true))
        #expect(!german.contains("Unknown terminal"), Comment(rawValue: german))
    }

    /// What `rh run --json` writes after a run with these steps.
    private static func ran(_ steps: String) -> String {
        #"{"ok":true,"plan":{"action":"any","summary":"Any","steps":[\#(steps)],"notices":[]},"report":{}}"#
    }

    /// Create New File and Copy Path hand what they made to the next action of the shortcut. Their dialogs gave `rh`'s English summary in every
    /// language ("Done: Create untitled.md"), and a shortcut could do nothing with it.
    @Test func whatAnActionMadeIsReadFromThePlanThatRan() throws {
        func answer(_ steps: String) throws -> IntentAnswer { try IntentRunner.interpret(ProcessResult(status: 0, standardOutput: Self.ran(steps))) }
        #expect(try answer(#"{"kind":"createFile","path":"/Users/me/a b.md","contents":"x"},{"kind":"reveal","paths":["/Users/me/a b.md"]}"#) == IntentAnswer(createdFile: "/Users/me/a b.md"))
        #expect(try answer(#"{"kind":"copyToPasteboard","text":"~/a b"}"#) == IntentAnswer(copiedText: "~/a b"))
        #expect(try answer(#"{"kind":"open","bundleID":"com.apple.Terminal","targets":["/Users/me"],"activate":true}"#) == IntentAnswer())
    }

    @Test func aFailureCarriesRhsOwnWords() async throws {
        let failed = ProcessResult(status: 1, standardError: "error: no terminal is installed\n")
        #expect(throws: IntentRunner.Failure(text: "error: no terminal is installed")) { try IntentRunner.interpret(failed) }
        let slow = ProcessResult(status: 15, terminatedAfter: .seconds(60))
        #expect(throws: IntentRunner.Failure.self) { try IntentRunner.interpret(slow) }
    }

    /// What `rh run` writes when the config has problems and the action then fails: the problems first, the reason last.
    private static let withConfigProblems = """
    warning: config.toml [general.termnial]: unknown key (did you mean "terminal"?)
    error: config.toml [general.terminal]: unknown terminal "nope"; known terminals: ghostty, terminal. The first installed terminal is used instead.
    error: config.local.toml:3 [agent.mine.command]: the command has a line break or control character, so it cannot be typed into a terminal
    error: no terminal is installed

    """

    @Test func aFailureShowsOnlyTheLineThatSaysWhy() async throws {
        #expect(throws: IntentRunner.Failure(text: "error: no terminal is installed")) {
            try IntentRunner.interpret(ProcessResult(status: 1, standardError: Self.withConfigProblems))
        }
        // Through the whole path an intent takes.
        let runner = FakeProcessRunner(results: [ProcessResult(status: 1, standardError: Self.withConfigProblems)])
        await #expect(throws: IntentRunner.Failure(text: "error: no terminal is installed")) {
            try await IntentRunner(helper: "/Applications/Right Here.app/Contents/Helpers/rh", runner: runner).perform(.openTerminal(folder: "/Users/tester/code"))
        }
    }

    @Test func theArgumentParsersOwnFormComesLastToo() {
        let stderr = """
        error: config.toml [general.terminal]: unknown terminal "nope"
        Error: "/a/link/.." has `..` after a symbolic link, which the file system reads differently from the text.
        Usage: rh run <action> [--origin <origin>] [--container <container>] [<paths> ...]
          See 'rh run --help' for more information.
        """
        #expect(IntentRunner.failureReason(standardError: stderr) == "Error: \"/a/link/..\" has `..` after a symbolic link, which the file system reads differently from the text.")
    }

    @Test func nothingButConfigProblemsIsNoAnswerAndNoneOfItIsShown() {
        let stderr = "warning: config.toml [general.termnial]: unknown key\nerror: config.toml:2 [agent.mine.command]: the command is empty\n"
        #expect(IntentRunner.failureReason(standardError: stderr) == nil)
        #expect(throws: IntentRunner.Failure(text: "It did not finish (exit status 1).", sentences: [.appCommandStopped("1")])) { try IntentRunner.interpret(ProcessResult(status: 1, standardError: stderr)) }
        #expect(throws: IntentRunner.Failure(text: "It did not finish (exit status 2).", sentences: [.appCommandStopped("2")])) { try IntentRunner.interpret(ProcessResult(status: 2)) }
    }

    @Test func aReasonThatMerelyNamesATomlFileIsStillTheReason() {
        #expect(IntentRunner.failureReason(standardError: "error: /Users/me/notes.toml is not a folder\n") == "error: /Users/me/notes.toml is not a folder")
    }

    // MARK: The Shortcuts path (an independent review, 2026-11-04)

    /// When the limit stops `rh`, or `rh` stops without a line that says why, the action said so in English ("rh did not finish within 60
    /// seconds and was stopped.", "rh exited with status 1.") in every language, though the catalog has both sentences: `refusal.timedOut`,
    /// which also says that macOS may be waiting for the person to allow an Apple event (the likeliest reason for a run that does not finish),
    /// and `app.commandStopped`.
    @Test func aRunThatWasStoppedOrSaidNothingIsToldInThePersonsLanguage() throws {
        let german = Localizer(languages: ["de"])
        let slow = try #require(#expect(throws: IntentRunner.Failure.self) { try IntentRunner.interpret(ProcessResult(status: 15, terminatedAfter: .seconds(60))) })
        #expect(german.describe(slow) != Localizer.english.describe(slow), Comment(rawValue: german.describe(slow)))
        #expect(Localizer.english.describe(slow).contains("permission prompt"), Comment(rawValue: Localizer.english.describe(slow)))
        let silent = try #require(#expect(throws: IntentRunner.Failure.self) { try IntentRunner.interpret(ProcessResult(status: 1)) })
        #expect(german.describe(silent) != Localizer.english.describe(silent), Comment(rawValue: german.describe(silent)))
    }

    /// A Saved Folder travels as its path, and the entity of a pinned or recent folder is not looked at again when the shortcut runs
    /// (`SavedFolderQuery.entities(for:)` returns a listed one as it is), so a pinned folder that is now a file reached `rh` as an item, which
    /// `rh` reads as "the folder that holds it" (DESIGN 9.0): Start AI Agent started the agent in the folder around it. The three intents that
    /// take a folder must not hand `rh` a file; Copy Path takes either. (A path the system will not let us look at is not "a file".)
    @Test func anIntentThatTakesAFolderIsNeverHandedAFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rh-intent-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("proj")
        try Data().write(to: file)
        let helper = "/Applications/Right Here.app/Contents/Helpers/rh"
        for command in [IntentCommand.openTerminal(folder: file.path), .startAgent(agent: "claude", folder: file.path), .newFile(template: "md", folder: file.path)] {
            let runner = FakeProcessRunner(results: [ProcessResult(status: 0, standardOutput: Self.ran(""))])
            _ = try? await IntentRunner(helper: helper, runner: runner, languages: []).perform(command)
            #expect(runner.recorded.isEmpty, "\(command) handed rh a file: \(runner.recorded.map(\.arguments))")
        }
        let runner = FakeProcessRunner(results: [ProcessResult(status: 0, standardOutput: Self.ran(#"{"kind":"copyToPasteboard","text":"proj"}"#))])
        #expect(try await IntentRunner(helper: helper, runner: runner, languages: []).perform(.copyPath(style: .absolute, path: file.path)) == IntentAnswer(copiedText: "proj"))
    }
}
