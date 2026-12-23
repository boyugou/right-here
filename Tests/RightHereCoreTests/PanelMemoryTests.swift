import Foundation
import Testing
@testable import RightHereCore

@Suite("What the panel remembers")
struct PanelMemoryTests {
    @Test func aChoiceThatWasNotFirstIsRememberedForItsLetters() {
        var memory = PanelMemory()
        memory.learn("agent.codex", for: "co", first: "agent.claude")
        #expect(memory.action(for: "co") == "agent.codex")
        #expect(memory.action(for: " CO ") == "agent.codex", "case and spaces make no difference")
        #expect(memory.action(for: "c") == nil && memory.action(for: "cod") == nil && memory.action(for: "") == nil)
    }

    @Test func theFirstRowLeavesNothing() {
        var memory = PanelMemory()
        memory.learn("agent.claude", for: "co", first: "agent.claude")
        #expect(memory == PanelMemory())
    }

    @Test func choosingTheFirstRowAgainForgetsTheOther() {
        var memory = PanelMemory(choices: [.init(typed: "co", action: "agent.codex"), .init(typed: "t", action: "open.app.zed")])
        memory.learn("agent.claude", for: "Co", first: "agent.claude")
        #expect(memory.choices == [.init(typed: "t", action: "open.app.zed")])
    }

    @Test func theNewestChoiceForTheSameLettersCounts() {
        var memory = PanelMemory()
        memory.learn("agent.codex", for: "co", first: "agent.claude")
        memory.learn("copy-path.absolute", for: "co", first: "agent.claude")
        #expect(memory.choices == [.init(typed: "co", action: "copy-path.absolute")])
    }

    @Test("What was not typed for this is not kept", arguments: ["", " \n ", String(repeating: "a", count: PanelMemory.longestTyped + 1)])
    func whatIsNotKept(query: String) {
        var memory = PanelMemory()
        memory.learn("agent.codex", for: query, first: "agent.claude")
        #expect(memory.choices.isEmpty)
    }

    @Test func theOldestAreForgotten() {
        var memory = PanelMemory()
        for number in 0...PanelMemory.maxChoices { memory.learn("agent.codex", for: "q\(number)", first: nil) }
        #expect(memory.choices.count == PanelMemory.maxChoices)
        #expect(memory.action(for: "q0") == nil && memory.action(for: "q\(PanelMemory.maxChoices)") == "agent.codex")
    }
}
