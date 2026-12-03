import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the Config page")
@MainActor
struct SetupModelConfigPageTests {
    private static let sample = "# Mine.\n[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n\n[menu]\nitems = [\"open-terminal\", \"copy-path\"]\n"

    private func text(_ mac: Mac, _ file: URL? = nil) -> String {
        (try? String(contentsOf: file ?? mac.paths.configFile, encoding: .utf8)) ?? ""
    }

    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    @Test func thePageReadsTheTextTheHistoryAndTheProposals() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        _ = try service(mac).apply(.set("general.terminal", .string("terminal")), actor: .cli)
        guard case .proposed(let proposal, _) = try service(mac).submit([.set("agent.claude.args", .strings(["-p"]))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await mac.model.openConfigPage()
        let page = try #require(mac.model.configPage)
        #expect(mac.model.draftText == text(mac) && page.text?.text == text(mac) && !mac.model.textHasChanges)
        #expect(page.history.map(\.actor) == [.cli] && page.proposals.map(\.id) == [proposal.id])
        #expect(mac.model.badge(for: .config) == .attention(1) && mac.model.proposalsWaiting == 1)
        #expect(mac.model.badge(for: .overview) == nil)
    }

    @Test func approvingAProposalThatSwitchesThePromptsOffIsHeldForTheYesThatNamesTheAgents() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\", \"codex\"]\n")
        guard case .proposed(let proposal, _) = try service(mac).submit([.set("general.bypass_permissions", .boolean(true))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await mac.model.openConfigPage()
        let before = text(mac)
        await mac.model.approveProposal(proposal.id)
        let held = try #require(mac.model.pendingLoosening)
        guard case .proposal(let id, _) = held.change else { Issue.record("not the proposal: \(held.change)"); return }
        #expect(id == proposal.id && held.agents.map(\.agent) == ["claude", "codex"] && text(mac) == before, "the alert names each agent and its flag, and nothing was made")
        mac.model.declineLoosening()
        #expect(mac.model.pendingLoosening == nil && text(mac) == before && mac.model.proposalsWaiting == 1, "a no leaves the proposal waiting")
        await mac.model.approveProposal(proposal.id)
        await mac.model.confirmLoosening()
        #expect(text(mac).contains("bypass_permissions = true") && mac.model.proposalsWaiting == 0, "a yes makes it")
        // A proposal that starts nothing without asking is made at once, as before.
        guard case .proposed(let plain, _) = try service(mac).submit([.set("agent.claude.args", .strings(["--verbose"]))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await mac.model.openConfigPage()
        await mac.model.approveProposal(plain.id)
        #expect(mac.model.pendingLoosening == nil && text(mac).contains("--verbose"))
    }

    @Test func choosingThePageReadsItWithoutAnyoneAskingFurther() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        mac.model.select(.config)
        #expect(await mac.eventually { mac.model.configPage != nil })
        #expect(mac.model.selectedTab == .config && mac.model.draftText == Self.sample)
    }

    @Test func aMacWithNoConfigHasNothingToEdit() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        await mac.model.openConfigPage()
        #expect(mac.model.configPage?.text == nil && mac.model.configPage?.problem?.text(in: .english).contains("rh setup") == true && !mac.model.textHasChanges)
        await mac.model.saveConfigText()
        #expect(!mac.configExists, "a first run is not skipped by a save")
    }

    @Test func theDraftSaysWhatIsWrongWithItAsItIsTypedAndAnErrorCannotBeSaved() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        #expect(mac.model.draftProblems.isEmpty)
        mac.model.draftText = Self.sample + "unknown_key = 1\n"
        #expect(mac.model.textHasChanges && mac.model.draftProblems.map(\.severity) == [.warning])
        mac.model.draftText = Self.sample.replacingOccurrences(of: "ghostty", with: "nonsense")
        #expect(mac.model.draftProblems.first?.severity == .error && mac.model.draftProblems.first?.line == 3)
        await mac.model.saveConfigText()
        #expect(text(mac) == Self.sample, "a text that does not read is not written")
        #expect(mac.model.notice?.isProblem == true && mac.model.draftText.contains("nonsense") && mac.model.textHasChanges, "and what was typed is still there")
    }

    @Test func aDraftThatKeepsAnErrorTheFileHasCanBeSavedAndOneThatBringsOneCannot() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let withAnError = Self.sample.replacingOccurrences(of: "ghostty", with: "nonsense")
        try mac.writeConfig(withAnError)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        mac.model.draftText = withAnError + "# A note of mine.\n"
        #expect(mac.model.draftProblems.contains { $0.severity == .error } && !mac.model.draftBringsErrors, "the error was there before the draft")
        await mac.model.saveConfigText()
        #expect(text(mac) == withAnError + "# A note of mine.\n" && !mac.model.textHasChanges)
        mac.model.draftText = text(mac).replacingOccurrences(of: "[\"claude\"]", with: "[\"claude\", \"nope\"]")
        #expect(mac.model.draftBringsErrors, "an unknown agent is an error the file does not have")
        mac.model.draftText = "[general\n"
        #expect(mac.model.draftBringsErrors, "a text that is not TOML")
        // A file that is not TOML is put right on this page; the same syntax error once more is still a text nothing reads.
        try mac.writeConfig("[general\n")
        await mac.model.openConfigPage()
        mac.model.draftText = "[general\n# still\n"
        #expect(mac.model.draftBringsErrors)
        mac.model.draftText = Self.sample
        #expect(!mac.model.draftBringsErrors)
    }

    @Test func aSavedTextIsTheFilesAndTheMenuFollowsAndTheChangeCanBeTakenBack() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        let asked = mac.runner.calls.count
        mac.model.draftText = "# Mine, changed.\n[menu]\nitems = [\"copy-path\", \"-\", \"open-terminal\"]\n"
        await mac.model.saveConfigText()
        #expect(text(mac) == "# Mine, changed.\n[menu]\nitems = [\"copy-path\", \"-\", \"open-terminal\"]\n")
        #expect(!mac.model.textHasChanges && mac.model.notice == nil)
        #expect(mac.model.configPage?.history.map(\.actor) == [.window])
        #expect(mac.model.menuEditor?.rows.map(\.entry) == ["copy-path", "-", "open-terminal"], "the menu editor and the preview follow the text")
        #expect(mac.runner.calls.count == asked, "and without asking the doctor")
        await mac.model.undoConfigChange()
        #expect(text(mac) == Self.sample && mac.model.draftText == Self.sample && mac.model.configPage?.history.isEmpty == true)
    }

    @Test func aTextIsNotSavedOverAChangeMadeWhileItWasBeingEdited() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        mac.model.draftText = Self.sample + "# my note\n"
        _ = try service(mac).apply(.insert("new-file", into: "menu.items"), actor: .mcp)
        await mac.model.saveConfigText()
        #expect(mac.model.notice?.isProblem == true)
        #expect(text(mac).contains("new-file") && !text(mac).contains("my note"), "the change made meanwhile is still there")
        #expect(mac.model.draftText.hasSuffix("# my note\n") && mac.model.textHasChanges, "and what was typed is kept")
        #expect(mac.model.configPage?.text?.text == Self.sample && mac.model.configPage?.fileMovedUnderDraft == true, "the page holds the text the draft started from, so that a second save is refused too")
        await mac.model.revertConfigText()
        #expect(mac.model.draftText == text(mac) && !mac.model.textHasChanges && mac.model.configPage?.fileMovedUnderDraft == false)
    }

    @Test func revertingThrowsTheTypedTextAway() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        mac.model.draftText = "something else"
        await mac.model.revertConfigText()
        #expect(mac.model.draftText == Self.sample && !mac.model.textHasChanges)
    }

    @Test func theMachinesOwnFileIsEditedAsTextToo() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        mac.model.draftText = "# not saved\n"
        await mac.model.chooseConfigFile(.local)
        #expect(mac.model.configTarget == .shared && mac.model.draftText == "# not saved\n", "text that is not saved is not thrown away by switching")
        await mac.model.revertConfigText()
        await mac.model.chooseConfigFile(.local)
        #expect(mac.model.configTarget == .local && mac.model.draftText == "" && mac.model.configPage?.text?.exists == false)
        mac.model.draftText = "[general]\nterminal = \"terminal\"\n"
        await mac.model.saveConfigText()
        #expect(text(mac, mac.paths.localConfigFile) == "[general]\nterminal = \"terminal\"\n" && text(mac) == Self.sample)
        #expect(mac.model.configPage?.history.map(\.actor) == [.window])
        await mac.model.chooseConfigFile(.shared)
        #expect(mac.model.configTarget == .shared && mac.model.draftText == Self.sample)
    }

    @Test func aProposalIsAppliedByThePersonOrDismissed() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        guard case .proposed(let first, _) = try service(mac).submit([.set("agent.claude.args", .strings(["-p"]))], actor: .mcp),
              case .proposed(let second, _) = try service(mac).submit([.set("agent.claude.command", .string("/tmp/other"))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await mac.model.openConfigPage()
        #expect(mac.model.proposalsWaiting == 2)
        await mac.model.approveProposal(first.id)
        #expect(text(mac).contains("args = [\"-p\"]") && mac.model.proposalsWaiting == 1 && mac.model.badge(for: .config) == .attention(1))
        #expect(mac.model.configPage?.history.map(\.actor) == [.window], "the person made it")
        #expect(mac.model.draftText == text(mac), "the editor shows the file with the change")
        await mac.model.dismissProposal(second.id)
        #expect(!text(mac).contains("/tmp/other") && mac.model.proposalsWaiting == 0 && mac.model.badge(for: .config) == nil)
        await mac.model.approveProposal(second.id)
        #expect(mac.model.notice?.isProblem == true, "a proposal that is not there is said")
    }

    @Test func aReadOfTheWholeStateKeepsWhatWasTypedAndShowsWhatChangedMeanwhile() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        mac.model.select(.config)
        #expect(await mac.eventually { mac.model.configPage != nil })
        mac.model.draftText = "typed, not saved"
        guard case .proposed = try service(mac).submit([.set("agent.claude.args", .strings(["-p"]))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        #expect(await mac.eventually { mac.model.configPage?.proposals.count == 1 }, "a proposal made while the window was open shows when it is read again")
        #expect(mac.model.draftText == "typed, not saved")
        #expect(mac.model.badge(for: .config) == .attention(1))
    }
}
