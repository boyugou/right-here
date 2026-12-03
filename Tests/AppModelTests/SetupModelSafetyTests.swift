import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: what the person typed and changed is not lost to something else")
@MainActor
struct SetupModelSafetyTests {
    private static let sample = "# Mine.\n[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n\n[menu]\nitems = [\"open-terminal\", \"copy-path\"]\n"
    private static let listed = "[menu]\nitems = [\"open-terminal\", \"open-editor\", \"-\", \"copy-path\", \"new-file\"]\n"

    private func text(_ mac: Mac, _ file: URL? = nil) -> String {
        (try? String(contentsOf: file ?? mac.paths.configFile, encoding: .utf8)) ?? ""
    }

    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }
    private func entries(_ mac: Mac) -> [String] { mac.model.menuEditor?.rows.map(\.entry) ?? [] }

    private func openPage(_ mac: Mac) async {
        mac.model.select(.config)
        _ = await mac.eventually { mac.model.configPage != nil }
    }

    // MARK: The text in the Config editor

    @Test func typedTextSurvivesGoingToAnotherSectionAndBack() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await openPage(mac)
        let typed = Self.sample + "# typed, not saved\n"
        mac.model.draftText = typed
        mac.model.select(.overview)
        mac.model.select(.config)
        try await Task.sleep(for: .milliseconds(100))
        #expect(mac.model.draftText == typed, "the text that was typed is the person's until they save or revert it")
        #expect(mac.model.textHasChanges)
    }

    @Test func theReviewButtonOfTheOverviewKeepsTheDraftToo() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        _ = try service(mac).submit([.set("agent.claude.args", .strings(["-p"]))], actor: .mcp)
        await mac.model.refresh()
        await openPage(mac)
        let typed = Self.sample + "# typed\n"
        mac.model.draftText = typed
        mac.model.select(.overview)
        mac.model.select(.config)
        try await Task.sleep(for: .milliseconds(100))
        #expect(mac.model.draftText == typed)
    }

    @Test func aMenuEditWhileADraftWaitsKeepsTheDraft() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        await openPage(mac)
        let typed = Self.listed + "# typed\n"
        mac.model.draftText = typed
        mac.model.select(.menu)
        await mac.model.removeMenuRow(1)
        mac.model.select(.config)
        try await Task.sleep(for: .milliseconds(100))
        #expect(mac.model.draftText == typed)
    }

    @Test func aRefreshWhileTypingDoesNotLetASaveOverwriteAChangeMadeMeanwhile() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await openPage(mac)
        let typed = Self.sample + "# my note\n"
        mac.model.draftText = typed
        // An assistant (or `rh config add` in a terminal) changes the file while the person types, and the person comes back to the window.
        _ = try service(mac).apply(.insert("new-file", into: "menu.items"), actor: .cli)
        await mac.model.refresh()
        _ = await mac.eventually { mac.model.configPage?.fileMovedUnderDraft == true }
        #expect(mac.model.draftText == typed, "what was typed is kept")
        #expect(mac.model.configPage?.fileMovedUnderDraft == true, "and the page says that the file moved")
        await mac.model.saveConfigText()
        #expect(text(mac).contains("new-file") && !text(mac).contains("# my note"), "the change made meanwhile is not overwritten")
        #expect(mac.model.notice?.isProblem == true)
        // A second save is refused as well: the draft still started from the text it started from.
        await mac.model.saveConfigText()
        #expect(text(mac).contains("new-file") && !text(mac).contains("# my note"))
        // Reverting reads the file as it is, and typing on it is saved.
        await mac.model.revertConfigText()
        #expect(mac.model.draftText.contains("new-file") && mac.model.configPage?.fileMovedUnderDraft == false)
    }

    @Test func approvingAProposalWhileTypingIsNotUndoneByASave() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        guard case .proposed(let proposal, _) = try service(mac).submit([.set("agent.claude.args", .strings(["-p"]))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await openPage(mac)
        mac.model.draftText = Self.sample + "# my note\n"
        await mac.model.approveProposal(proposal.id)
        #expect(text(mac).contains("args = [\"-p\"]"))
        await mac.model.saveConfigText()
        #expect(text(mac).contains("args = [\"-p\"]"), "the approved change is still there")
        #expect(mac.model.notice?.isProblem == true, "and the save said why it did not happen")
    }

    @Test func applyingAProposalIsAgainstTheFileTheCardShowed() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        guard case .proposed(let proposal, _) = try service(mac).submit([.replaceText(Self.sample + "# from the assistant\n")], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await openPage(mac)
        let shown = try #require(mac.model.configPage?.proposals.first?.change?.diff)
        #expect(shown.contains("+# from the assistant"))
        // Somebody changes the file after the card was drawn.
        _ = try service(mac).apply(.set("general.terminal", .string("terminal")), actor: .cli)
        let before = text(mac)
        await mac.model.approveProposal(proposal.id)
        #expect(text(mac) == before, "the card's change was not made over a file it never showed")
        #expect(mac.model.notice == .proposalStale)
        let redrawn = try #require(mac.model.configPage?.proposals.first?.change?.diff)
        #expect(redrawn.contains("-terminal = \"terminal\""), "the card shows the change against the file as it is now: \(redrawn)")
        // Looked at again, it is applied.
        await mac.model.approveProposal(proposal.id)
        #expect(text(mac).contains("# from the assistant") && mac.model.notice == nil)
    }

    @Test func aTextPastWhatAConfigMayBeIsAProblemAndIsNotSaved() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await openPage(mac)
        mac.model.draftText = Self.sample + "# " + String(repeating: "x", count: ConfigParser.maxBytes) + "\n"
        #expect(mac.model.draftProblems.contains { $0.severity == .error }, "the page says so while the text is typed")
        await mac.model.saveConfigText()
        #expect(text(mac) == Self.sample, "nothing was written")
        #expect(mac.model.notice?.isProblem == true)
        #expect(ConfigStore.load(paths: mac.paths).result.diagnostics.allSatisfy { $0.severity != .error })
    }

    @Test func theChecksOfTheDraftAreMadeOnceForEachText() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        await openPage(mac)
        mac.model.draftText = Self.sample + "[general]\nterminal = \"nonsense\"\n"
        let first = mac.model.draftProblems
        #expect(first.contains { $0.severity == .error })
        #expect(mac.model.draftProblems == first)
        mac.model.draftText = Self.sample
        #expect(!mac.model.draftProblems.contains { $0.severity == .error }, "a new text is checked again")
    }

    // MARK: The editors and what happens at the same time

    @Test func aReadThatBeganBeforeAnEditDoesNotPutTheOldRowsBack() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        mac.runner.answerSlowly(.milliseconds(150))
        // The person comes back to the window: a read starts (the config first, then the doctor, which takes the time above).
        let read = Task { await mac.model.refreshOnActivation() }
        _ = await mac.eventually { mac.model.isRefreshing }
        await mac.model.removeMenuRow(4)
        let afterEdit = entries(mac)
        #expect(!afterEdit.contains("copy-path"))
        await read.value
        #expect(entries(mac) == afterEdit, "the read that began before the edit says nothing newer")
        #expect(text(mac).contains("new-file") && !text(mac).contains("copy-path"))
        // The next change acts on what is shown.
        await mac.model.removeMenuRow(4)
        #expect(text(mac).contains("open-terminal") && !text(mac).contains("new-file"), "the fourth row now is New File, and it is what goes")
    }

    @Test func theBannersUndoTakesBackTheChangeItNamesOrNothing() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n\n" + Self.listed)
        await mac.model.refresh()
        await mac.model.removeMenuRow(4)
        #expect(mac.model.configEdit?.message == .appMenuEditedRemoved("Copy Path") && mac.model.configEdit?.digest != nil)
        // An assistant changes something else afterwards.
        _ = try service(mac).submit([.set("general.terminal", .string("terminal"))], actor: .mcp)
        let before = text(mac)
        await mac.model.undoEdit()
        #expect(text(mac) == before, "neither change was taken back: the last one is not the one the banner names")
        #expect(mac.model.notice == .undoRefused)
        #expect(mac.model.configEdit == nil)
    }

    @Test func theBannersUndoTakesBackTheChangeWhenItIsTheLastOne() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n\n" + Self.listed)
        await mac.model.refresh()
        await mac.model.removeMenuRow(4)
        await mac.model.undoEdit()
        #expect(text(mac).contains("copy-path") && mac.model.notice == nil)
    }

    @Test func aSaveOnTheConfigPageEndsTheNoteOfAnEarlierChange() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        await mac.model.moveMenuRows(from: IndexSet(integer: 3), to: 0)
        #expect(mac.model.configEdit != nil)
        await openPage(mac)
        mac.model.draftText = text(mac) + "# a note\n"
        await mac.model.saveConfigText()
        #expect(mac.model.configEdit == nil, "an Undo next to it would take back the note, not the move")
    }

    @Test func aMenuEditActsOnTheListTheWindowShowedOrOnNothing() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        _ = try service(mac).apply(.insert("agents", into: "menu.items", at: 1), actor: .cli)
        let before = text(mac)
        await mac.model.removeMenuRow(4)   // what the window shows as Copy Path
        #expect(text(mac) == before, "another item was not removed in its place")
        #expect(mac.model.notice == .listChanged && mac.model.configEdit == nil)
        #expect(entries(mac) == ["agents", "open-terminal", "open-editor", "-", "copy-path", "new-file"], "the window now shows the list as it is")
    }

    @Test func theFirstChangeOfTheDefaultMenuDoesNotOverwriteAListWrittenMeanwhile() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        #expect(mac.model.menuEditor?.usesDefaults == true)
        _ = try service(mac).submit([.set("menu.items", .strings(["copy-path", "open-terminal"]))], actor: .mcp)
        await mac.model.removeMenuRow(2)
        #expect(text(mac).contains("items = [\"copy-path\", \"open-terminal\"]"), "the assistant's list stays")
        #expect(mac.model.notice == .listChanged)
    }

    @Test func aMenuThatThisMacCutsShortIsNotEditedByPlace() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let shared = "[menu]\nitems = [\"open-terminal\", \"open.app.zed\", \"copy-path\", \"new-file\"]\n"
        try mac.writeConfig(shared)
        try "disabled = [\"zed\"]\n".write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8)
        await mac.model.refresh()
        #expect(entries(mac) == ["open-terminal", "copy-path", "new-file"] && mac.model.menuEditor?.isExact == false)
        await mac.model.removeMenuRow(2)
        await mac.model.moveMenuRows(from: IndexSet(integer: 2), to: 0)
        #expect(text(mac) == shared, "nothing of the shared file was touched, and the other Mac's Zed entry is still there")
    }

    @Test func aDropOfSomethingTheWindowDidNotPutInTheDragMovesNothing() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        mac.model.beginDrag(row: 4, token: "4:copy-path", scope: "menu")
        #expect(mac.model.endDrag(token: "text from another app", scope: "menu") == nil)
        #expect(mac.model.drag == nil, "the drag is over")
        // A drag that was cancelled leaves its state behind; the next drop of text from anywhere is not the row.
        mac.model.beginDrag(row: 4, token: "4:copy-path", scope: "menu")
        await mac.model.refresh()
        #expect(mac.model.endDrag(token: nil, scope: "menu") == nil)
        mac.model.beginDrag(row: 4, token: "4:copy-path", scope: "menu")
        #expect(mac.model.endDrag(token: "4:copy-path", scope: "menu") == 4, "what the drag carried is the row that was picked up")
        #expect(mac.model.endDrag(token: "4:copy-path", scope: "menu") == nil, "and only once")
    }

    @Test func aRowDroppedOnAnotherListThanTheOneItWasPickedUpInMovesNothing() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        // The Finder menu page has three lists that drag: the rows of the menu, the forms of Copy Path and the Quick Actions.
        mac.model.beginDrag(row: 5, token: "choice:copy_path.styles:5", scope: "choice:copy_path.styles")
        #expect(mac.model.endDrag(token: "choice:copy_path.styles:5", scope: "choice:services.items") == nil, "a form of Copy Path is not a Quick Action")
        #expect(mac.model.drag == nil, "the drag is over")
        mac.model.beginDrag(row: 5, token: "choice:copy_path.styles:5", scope: "choice:copy_path.styles")
        #expect(mac.model.endDrag(token: "choice:copy_path.styles:5", scope: "menu") == nil)
        mac.model.beginDrag(row: 5, token: "choice:copy_path.styles:5", scope: "choice:copy_path.styles")
        #expect(mac.model.endDrag(token: "choice:copy_path.styles:5", scope: "choice:copy_path.styles") == 5, "in its own list it is the row that was picked up")
    }
}
