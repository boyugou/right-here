import Foundation
import Testing
@testable import RightHereCore

private let folder = "/Users/tester/code/app"

private func machine(files: [String] = [], folders: [String] = [], packages: Set<String> = [], installed: [String] = ["com.mitchellh.ghostty"]) -> FakeSystemFacts {
    var facts = FakeSystemFacts(
        directories: Set(["/Users/tester/code", folder] + folders.map { "\(folder)/\($0)" }),
        files: Set(files.map { "\(folder)/\($0)" }),
        applications: Dictionary(uniqueKeysWithValues: installed.map { ($0, URL(fileURLWithPath: "/Applications/\($0).app")) })
    )
    facts.packages = Set(packages.map { "\(folder)/\($0)" })
    return facts
}

private func selection(_ names: [String]) -> HereContext {
    HereContext(origin: .panel, items: names.map { URL(fileURLWithPath: "\(folder)/\($0)") }, container: URL(fileURLWithPath: folder))
}

/// What Ghostty is given: the folder and the line that is typed there.
private func launch(_ plan: LaunchPlan) throws -> (folder: String, line: String) {
    guard case .appleScript(let step)? = plan.steps.first, step.arguments.count > 1 else { throw CocoaError(.featureUnsupported) }
    return (step.arguments[0], step.arguments[1])
}

private func typed(_ plan: LaunchPlan) throws -> String { try launch(plan).line }

private func refusal(_ request: String, _ planner: Planner, _ context: HereContext, to agent: String = "claude") -> PlanError? {
    do { _ = try planner.plan(request: request, to: agent, context: context); return nil } catch { return error as? PlanError }
}

@Suite("A request to an agent")
struct AgentRequestTests {
    private let config = Config(enabledAgents: ["claude", "codex"])

    @Test func theWordsComeFirstAndThenEachSelectedItem() throws {
        let planner = Planner(config: config, facts: machine(files: ["a.md", "b b.md"], folders: ["src"]))
        let plan = try planner.plan(request: "Compare these", to: "claude", context: selection(["a.md", "b b.md", "src"]))
        #expect(try typed(plan) == "claude 'Compare these @a.md @\"b b.md\" @src'", "a selected folder is part of what is asked")
        #expect(plan.action == "agent.claude")
        #expect(try launch(plan).folder == folder)
    }

    @Test("The folder the agent starts in needs no mention", arguments: [HereContext(origin: .panel, container: URL(fileURLWithPath: folder)), selection([]),
                                                                         HereContext(origin: .panel, items: [URL(fileURLWithPath: folder)], container: URL(fileURLWithPath: "/Users/tester/code"))])
    func aFolderIsWhereItStarts(context: HereContext) throws {
        let plan = try Planner(config: config, facts: machine()).plan(request: "What is this?", to: "claude", context: context)
        #expect(try launch(plan) == (folder, "claude 'What is this?'"))
    }

    @Test func aPackageIsAnItemAndNotAFolderToStartIn() throws {
        let plan = try Planner(config: config, facts: machine(folders: ["Talk.key"], packages: ["Talk.key"])).plan(request: "Outline this", to: "claude", context: selection(["Talk.key"]))
        #expect(try typed(plan) == "claude 'Outline this @Talk.key'")
    }

    @Test func bracesAreTheirOwnWordsAndNoPlaceholders() throws {
        let plan = try Planner(config: config, facts: machine(files: ["a.md"])).plan(request: "Replace {files} by {name}", to: "claude", context: selection(["a.md"]))
        #expect(try typed(plan) == "claude 'Replace {files} by {name} @a.md'")
    }

    @Test func aNameThatAMentionWouldGetWrongIsWrittenAsAPath() throws {
        let planner = Planner(config: config, facts: machine(files: ["C#.md", "a.md", "x\"#.md"]))
        #expect(try typed(planner.plan(request: "Compare", to: "claude", context: selection(["C#.md", "a.md"]))) == "claude 'Compare \"C#.md\" @a.md'")
        #expect(refusal("Compare", planner, selection(["x\"#.md"])) == .unsafeRequestItem("x\"#.md", .misread), "a quote in it would end the quoted path")
    }

    @Test("The typed text goes through a real shell as one word", arguments: ["/bin/sh", "/bin/bash", "/bin/zsh"])
    func roundTrip(shell: String) throws {
        let directory = try makeScratchDirectory(); defer { try? FileManager.default.removeItem(at: directory) }
        let planner = Planner(config: Config(enabledAgents: ["claude"], agents: ["claude": .init(command: "printf '%s\\0'")]), facts: machine(files: ["$(touch CANARY)#1.md", "it's.md"]))
        let plan = try planner.plan(request: "Don't `touch CANARY`; \"$HOME\" !x && y", to: "claude", context: selection(["$(touch CANARY)#1.md", "it's.md"]))
        let words = try Shell.run(shell, typed(plan), in: directory).split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        #expect(words == ["Don't `touch CANARY`; \"$HOME\" !x && y \"$(touch CANARY)#1.md\" @it's.md", ""])
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("CANARY").path))
    }

    @Test("What cannot be typed is refused, with the reason", arguments: [
        ("  ", PresetTemplate.TypingProblem.empty), ("one\ntwo", .controlCharacter), ("a\u{1B}[2Jb", .controlCharacter), ("a\\b", .backslash), ("--help", .leadingDash),
        ("a\u{202E}b", .misleadingCharacter), (String(repeating: "é", count: 2001), .tooLong(4000))
    ])
    func aRequestThatCannotBeTyped(text: String, problem: PresetTemplate.TypingProblem) {
        #expect(refusal(text, Planner(config: config, facts: machine()), selection([])) == .unsafeRequest(problem))
    }

    @Test func theWordsAreJudgedBeforeTheNames() {
        let planner = Planner(config: config, facts: machine(files: ["a.md", "a\\b.md"]))
        #expect(refusal(" ", planner, selection(["a.md"])) == .unsafeRequest(.empty), "names without a word ask nothing")
        #expect(refusal("a\\b", planner, selection(["a\\b.md"])) == .unsafeRequest(.backslash))
    }

    @Test("A name that cannot be typed is named", arguments: [("a\nb.md", MentionProblem.controlCharacter), ("a\\b.md", .escape), ("a\u{200B}b.md", .hiddenCharacter)])
    func aNameThatCannotBeTyped(name: String, problem: MentionProblem) {
        let error = refusal("Read this", Planner(config: config, facts: machine(files: ["ok.md", name])), selection(["ok.md", name]))
        #expect(error == .unsafeRequestItem(name, problem))
        #expect(error?.errorDescription?.contains("cannot be named in a request") == true)
    }

    @Test func theWholeTextHasALimitTooAndNoItemIsLeftOut() {
        func names(_ length: Int) -> [String] { (0..<AgentRequest.maxItems).map { String(repeating: "n", count: length) + "\($0).md" } }
        #expect(refusal(String(repeating: "a", count: 4000), Planner(config: config, facts: machine(files: names(1000))), selection(names(1000))) == nil, "50 of the longest paths fit beside the longest text")
        #expect(refusal("Read these", Planner(config: config, facts: machine(files: names(1300))), selection(names(1300))) == .unsafeRequest(.tooLong(64_000)))
        let many = (0...AgentRequest.maxItems).map { "\($0).md" }
        #expect(refusal("Read these", Planner(config: config, facts: machine(files: many)), selection(many)) == .refused(.refusalRequestTooManyItems("51", "50")))
        #expect(refusal("Read these", Planner(config: config, facts: machine(files: many)), selection(Array(many.dropLast()))) == nil)
    }

    @Test func theAgentKeepsItsPermissionPrompts() throws {
        var config = config
        config.agents["claude"] = .init(bypassPermissions: true)
        let plan = try Planner(config: config, facts: machine()).plan(request: "Go on", to: "claude", context: selection([]))
        #expect(try typed(plan) == "claude 'Go on'")
        #expect(plan.notices.contains { $0.contains("keeps its permission prompts on") })
        for command in ["claude --dangerously-skip-permissions", "claude $MY_OPTIONS"] {
            config.agents["claude"] = .init(command: command)
            #expect(refusal("Go on", Planner(config: config, facts: machine()), selection([])) == .refused(.refusalRequestPermissions("Claude Code")), Comment(rawValue: command))
        }
    }

    @Test func eachAgentTakesItsPromptInItsOwnWay() throws {
        let planner = Planner(config: Config(enabledAgents: ["gemini"]), facts: machine())
        #expect(try typed(planner.plan(request: "Go on", to: "gemini", context: selection([]))) == "gemini -i 'Go on'")
        #expect(refusal("Go on", planner, selection([]), to: "nobody").map { if case .unknownAgent("nobody", _) = $0 { true } else { false } } == true)
    }

    @Test func aPathThatIsNotThereIsRefused() {
        #expect(refusal("Read this", Planner(config: config, facts: machine()), selection(["gone.md"])) == .pathNotFound("\(folder)/gone.md"))
    }

    @Test("A sentence, and one word that may be a mistyped action", arguments: [
        ("summarize these", true), ("总结一下", true), ("これを要約して", true), ("สรุปไฟล์นี้", true), ("요약 해줘", true),
        ("terminla", false), ("  terminla ", false), ("终端", false), ("", false), ("요약해줘", false)
    ])
    func whatReadsAsARequest(text: String, isSentence: Bool) {
        #expect(AgentRequest.isSentence(text) == isSentence)
    }

    @Test func aPastedTextBecomesOneLine() {
        #expect(AgentRequest.line(" one\r\ntwo\n\n\tthree\u{2028}four ") == "one two three four")
        #expect(AgentRequest.line("a\u{1B}b") == "a\u{1B}b", "what is no white space is refused later and not dropped in silence")
    }
}

@Suite("The agents that can be asked")
struct AgentsToAskTests {
    private func names(_ config: Config, _ facts: FakeSystemFacts = machine()) -> [String] {
        ActionRegistry(config: config, facts: facts).agentsToAsk().map(\.title)
    }

    @Test func theEnabledOnesInTheirOrder() {
        #expect(names(Config(enabledAgents: ["codex", "claude"])) == ["Ask Codex", "Ask Claude Code"])
        #expect(names(Config(enabledAgents: [])).isEmpty)
    }

    @Test func notOneThatTakesNoPrompt() {
        let config = Config(enabledAgents: ["mine", "claude"], customAgents: [AgentDescriptor(id: "mine", name: "Mine", command: "mine")])
        #expect(names(config) == ["Ask Claude Code"])
    }

    @Test func noneWithoutATerminalThatRunsCommands() {
        #expect(names(Config(enabledAgents: ["claude"]), machine(installed: [])).isEmpty)
    }

    @Test func alsoOneThatStartsThroughItsLink() {
        #expect(names(Config(enabledAgents: ["claude"], agents: ["claude": .init(launcher: .desktop)])) == ["Ask Claude Code"], "a request is typed into a terminal all the same")
    }
}
