import Foundation
@testable import RightHereCore
import Testing

private let folder = "/Users/tester/code"
private let caches = "/Users/tester/Library/Caches/right-here"

/// A command that is too long to type goes through a file that the shell of the new session reads and deletes (ADR 0053).
@Suite("A command that is too long to type")
struct CommandFileTests {
    private func facts(present: [String] = []) -> FakeSystemFacts {
        FakeSystemFacts(directories: [folder], files: Set(present), applications: [
            "com.mitchellh.ghostty": URL(fileURLWithPath: "/Applications/Ghostty.app"), "com.apple.Terminal": URL(fileURLWithPath: "/Applications/Terminal.app"),
            "com.googlecode.iterm2": URL(fileURLWithPath: "/Applications/iTerm.app")
        ])
    }

    private func plan(_ request: String, in terminal: String, _ facts: FakeSystemFacts) throws -> (file: CreateFileStep?, typed: String) {
        let plan = try Planner(config: Config(terminal: terminal, enabledAgents: ["claude"]), facts: facts)
            .plan(request: request, to: "claude", context: HereContext(origin: .container, container: URL(fileURLWithPath: folder)))
        guard case .appleScript(let step)? = plan.steps.last else { throw CocoaError(.featureUnsupported) }
        var file: CreateFileStep?
        if case .createFile(let made)? = plan.steps.first { file = made }
        #expect(plan.steps.count == (file == nil ? 1 : 2))
        return (file, terminal == "ghostty" ? step.arguments[1] : step.arguments[0])
    }

    @Test("the shell is told to read it", arguments: ["ghostty", "terminal", "iterm"])
    func aLongLine(terminal: String) throws {
        let request = "it's " + String(repeating: "很长的要求 ", count: 150) + "$HOME"
        let made = try plan(request, in: terminal, facts())
        let file = try #require(made.file)
        #expect(made.typed == "source \(caches)/command-1")
        #expect(file.path == caches + "/command-1" && file.forShell == true && file.format == nil)
        let lines = file.contents.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines.count == 3 && lines[0] == "/bin/rm -f \(caches)/command-1" && lines[2].isEmpty)
        #expect(lines[1].hasPrefix(terminal == "ghostty" ? "claude " : "cd \(folder) && claude "))
        #expect(ShellWords.split(lines[1]).last == request.split(separator: " ").joined(separator: " "))
    }

    @Test("a line that fits is typed as it is, and one byte more is not", arguments: ["ghostty", "terminal", "iterm"])
    func theLimit(terminal: String) throws {
        let short = try plan("a", in: terminal, facts())
        #expect(short.file == nil && short.typed.hasSuffix("claude a"))
        let room = TerminalSession.typedLineLimit - short.typed.utf8.count
        #expect(try plan("a" + String(repeating: "b", count: room), in: terminal, facts()).file == nil)
        #expect(try plan("a" + String(repeating: "b", count: room + 1), in: terminal, facts()).file != nil)
    }

    @Test func aCommandThatNoShellHasReadYetKeepsItsName() throws {
        let long = String(repeating: "word ", count: 300) + "end"
        #expect(try plan(long, in: "terminal", facts(present: [caches + "/command-1", caches + "/command-2"])).typed.hasSuffix("/command-3"))
    }

    @Test func aHomeThatCannotBeTypedIsRefused() {
        var facts = facts()
        facts.homeDirectory = URL(fileURLWithPath: "/Users/tester/a\\b")
        #expect(throws: PlanError.self) { try plan(String(repeating: "word ", count: 300) + "end", in: "terminal", facts) }
    }

    @Test("only its own files are its own", arguments: [("command-1", true), ("command-200", true), ("command-", false), ("command-1.txt", false), ("commands", false), ("command-一", false)])
    func names(_ name: String, _ isOne: Bool) {
        #expect(CommandFile.isName(name) == isOne)
    }
}
