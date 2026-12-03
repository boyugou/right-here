import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: whether a terminal would find each agent")
@MainActor
struct SetupModelAgentCommandTests {
    @Test func eachAgentSaysWhetherTheLoginShellFindsItsCommandAndWhere() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        mac.runner.answerShell("\nclaude\u{01}\(mac.home.path)/.local/bin/claude\n\ngemini\u{01}/opt/homebrew/bin/gemini\n\nkimi\u{01}kimi\n\u{01}rh-done\u{01}\n")
        await mac.model.refresh()
        let agents = try #require(mac.model.general?.agents)
        func state(_ id: String) -> AgentCommandState? { agents.first { $0.id == id }.flatMap(mac.model.commandState(of:)) }
        #expect(state("claude") == .found(path: "~/.local/bin/claude"), "a path in the home is written from ~")
        #expect(state("gemini") == .found(path: "/opt/homebrew/bin/gemini"), "an agent that is not in the menu is looked up too")
        #expect(state("kimi") == .found(path: nil), "an alias or a function has no path to show")
        #expect(state("codex") == .missing)

        mac.runner.answerShell("\nclaude\u{01}/opt/claude\n")
        await mac.model.refresh()
        let again = try #require(mac.model.general?.agents.first { $0.id == "codex" })
        #expect(mac.model.commandState(of: again) == .unknown, "a shell that did not get to the end does not say an agent is missing")
    }

    @Test func theAgentsOutOfTheMenuAreTheFoundOnesFirstAndTheMissingOnesApart() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        mac.runner.answerShell("\nclaude\u{01}/opt/claude\n\nkimi\u{01}kimi\n\u{01}rh-done\u{01}\n")
        await mac.model.refresh()
        let general = try #require(mac.model.general)
        let (others, missing) = mac.model.agentsOutOfMenu(general)
        #expect(others.map(\.id) == ["kimi"], "the one the shell has, and not the one already in the menu")
        #expect(!missing.isEmpty && missing.allSatisfy { mac.model.commandState(of: $0) == .missing })
        #expect(Set(others.map(\.id) + missing.map(\.id)) == Set(general.agents.filter { !$0.enabled }.map(\.id)), "every agent out of the menu is listed once")
        #expect(!mac.model.listsMissingAgentsAtFirst(general), "with an agent found, the ones not found start as a folded line")

        mac.runner.answerShell("\nclaude\u{01}/opt/claude\n")
        await mac.model.refresh()
        let unanswered = mac.model.agentsOutOfMenu(try #require(mac.model.general))
        #expect(unanswered.missing.isEmpty, "a shell that did not get to the end says no agent is missing")

        mac.runner.answerShell("\n\u{01}rh-done\u{01}\n")
        await mac.model.refresh()
        #expect(mac.model.listsMissingAgentsAtFirst(try #require(mac.model.general)), "with none found, the ones to install are what the page offers")
        #expect(unanswered.others.count == general.agents.filter { !$0.enabled }.count)
    }

    @Test func nothingIsSaidOfAnAgentBeforeTheShellWasAsked() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        #expect(await mac.model.createAgent(name: "Lazygit", command: "lazygit"))
        let added = try #require(mac.model.general?.agents.first { $0.command == "lazygit" })
        #expect(mac.model.commandState(of: added) == nil, "an agent added after the checks ran was not asked about")
    }
}
