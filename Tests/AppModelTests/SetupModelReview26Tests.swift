import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

// MARK: What a review of the window found in the answers to a held change, the stale reads and the apps

@Suite("The setup window's model: what review 26 found")
@MainActor
struct SetupModelReview26Tests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }
    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    private func started(_ config: String = SetupModelReview26Tests.sample, local: String? = nil, patience: Duration? = nil) async throws -> Mac {
        let mac = try Mac(patience: patience)
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    private func bundle(_ mac: Mac, name: String, info: [String: Any]) throws -> URL {
        let app = mac.home.appendingPathComponent("\(name).app", isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appendingPathComponent("Contents/Info.plist"))
        return app
    }

    // MARK: The answer to a held change reaches the field that raised it

    /// The field at the end of a list of arguments always shows "": the config never says what was typed there, so it took no part in a yes (`FieldDraft.answered`).
    @Test func theFieldAtTheEndOfAListOfArgumentsDoesNotAddAHeldArgumentAgainAfterTheYes() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        var field = FieldDraft()
        field.appear(saved: "")
        field.draft = "--dangerously-skip-permissions"
        let begun_first = field.beginCommit()
        let first = try #require(begun_first)
        let done = await mac.model.addArgument(.agent("claude"), first.typed)
        // EditableText asks whether a question is up right after a change that was not made.
        field.endCommit(typed: first.typed, done: done, held: !done && mac.model.pendingLoosening != nil, now: "")
        #expect(!done && mac.model.pendingLoosening != nil && field.held)
        let token = mac.model.fieldAnswerToken
        await mac.model.confirmLoosening()
        #expect(mac.model.agentOptions("claude")?.args == ["--dangerously-skip-permissions"] && mac.model.fieldAnswerToken == token + 1)
        // The window tells the fields (`.onChange(of: answerToken)`); the field shows what the add line shows, which is nothing.
        field.answered(now: "")
        #expect(field.draft == "" && field.beginCommit() == nil, "leaving the field, or the page, adds nothing")
        #expect(mac.model.agentOptions("claude")?.args == ["--dangerously-skip-permissions"])
    }

    @Test func aNoToAQuestionDoesNotTakeTheTextOfAFieldThatWasRefusedAndOnlyTheOneThatAskedGivesItsTextUp() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        // A field whose change was refused keeps what was typed, for the person to put right.
        var refused = FieldDraft()
        refused.appear(saved: "")
        refused.draft = "--dir C:\\x"
        let begun_change = refused.beginCommit()
        let change = try #require(begun_change)
        let done = await mac.model.addArgument(.agent("claude"), change.typed)
        refused.endCommit(typed: change.typed, done: done, held: !done && mac.model.pendingLoosening != nil, now: "")
        #expect(!done && mac.model.editRefusal != nil && !refused.held && refused.draft == "--dir C:\\x")
        // The person is asked something else on the same page and says no.
        var asked = FieldDraft()
        asked.appear(saved: "claude")
        asked.draft = "claude --dangerously-skip-permissions"
        let begun_ask = asked.beginCommit()
        let ask = try #require(begun_ask)
        let askedDone = await mac.model.setAgentCommand("claude", ask.typed)
        asked.endCommit(typed: ask.typed, done: askedDone, held: !askedDone && mac.model.pendingLoosening != nil, now: "claude")
        #expect(!askedDone && mac.model.pendingLoosening != nil && asked.held)
        mac.model.declineLoosening()
        refused.answered(now: "")
        asked.answered(now: mac.model.agentOptions("claude")?.command ?? "")
        #expect(refused.draft == "--dir C:\\x", "what the person was putting right is still there")
        #expect(asked.draft == "claude" && asked.baseline == "claude", "the field that asked shows the file")
    }

    // MARK: A block of text that rests while the window is busy

    @Test func aBlockThatRestsWhileTheWindowIsBusyIsWrittenWhenThePageIsLeftAsWell() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\n"); defer { mac.cleanUp() }
        mac.runner.answerSlowly(.milliseconds(150))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.isWorking })
        var field = FieldDraft()
        field.appear(saved: "")
        field.draft = "hello"
        // Five seconds after the last key: the rest asks for the change, which waits for the window.
        let begun_rest = field.beginCommit()
        let rest = try #require(begun_rest)
        let resting = Task { await mac.model.setTemplateContents("t", rest.typed, announcing: false) }
        try await Task.sleep(for: .milliseconds(50))
        // The page is left (`EditableText.onDisappear`): a rest that is writing is let alone (it would stop waiting and say nothing), and the field asks for no second change.
        if !field.committing { resting.cancel() }
        #expect(field.beginCommit() == nil)
        let done = await resting.value
        field.endCommit(typed: rest.typed, done: done, now: mac.model.template("t")?.contents ?? "")
        #expect(done && mac.model.template("t")?.contents == "hello", "what was typed is written once the window is free")
        await repair.value
    }

    // MARK: Reads that began before a change

    @Test func aReadThatBeganBeforeAChangeOfTheQuickActionsDoesNotPutTheOldCheckBack() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        await mac.model.repair()
        #expect(mac.model.check(.services)?.status == .ok)
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        // What a read that began before the change found: the Quick Actions as they were, which differ from the list the change made.
        stale.checks = stale.checks.replacing(DoctorCheck(.services, status: .warn, detail: .doctorServicesDiffer("6", "1", "0"), fix: .doctorFixRunSetup))
        try await Task.sleep(for: .milliseconds(5))
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        #expect(mac.model.check(.services)?.status == .ok, "the change wrote them again")
        mac.model.apply(stale)
        #expect(mac.model.check(.services)?.status == .ok, "an older read does not know of the change")
    }

    @Test func aProposalThatWasDismissedIsNotPutBackInTheCountByAReadThatBeganBeforeIt() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        _ = try service(mac).submit([.set("agent.claude.args", .strings(["--verbose"]))], actor: .mcp)
        await mac.model.refresh()
        let id = try #require(mac.model.snapshot?.proposals.first?.id)
        mac.model.select(.config)
        _ = await mac.eventually { mac.model.configPage != nil }
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        try await Task.sleep(for: .milliseconds(5))
        await mac.model.dismissProposal(id)
        #expect(mac.model.proposalsWaiting == 0)
        mac.model.select(.agents)
        mac.model.apply(stale)
        #expect(mac.model.proposalsWaiting == 0, "the sidebar counts a proposal that was dismissed")
    }

    // MARK: The apps

    @Test func anAppThatSaysItIsAShellIsMadeATerminalWhateverTheFormAsksFor() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        let app = try bundle(mac, name: "Tabby", info: ["CFBundleName": "Tabby", "CFBundleIdentifier": "org.tabby",
                                                         "CFBundleDocumentTypes": [["CFBundleTypeRole": "Shell", "LSItemContentTypes": ["public.unix-executable"]]]])
        let picked = try #require(mac.model.pickedApp(at: app))
        #expect(picked.runsShellScripts)
        let id = try #require(await mac.model.createApp(name: picked.name, bundleID: picked.bundleID, role: .editor, runsShellScripts: picked.runsShellScripts))
        #expect(mac.model.app(id)?.role == .terminal, "an editor is handed the selected files, and a terminal that is handed one runs it")
        let other = try #require(await mac.model.createApp(name: "Notes", bundleID: "org.notes", role: .editor))
        #expect(mac.model.app(other)?.role == .editor, "an app that does not say so is made what was asked for")
    }

    @Test func theRefusalOfAddAppIsNotCarriedToThePageOfAnApp() async throws {
        let mac = try await started(Self.sample + "\n[[app]]\nid = \"pulsar\"\nname = \"Pulsar\"\nbundle_id = \"dev.pulsar-edit.pulsar\"\nrole = \"editor\"\n"); defer { mac.cleanUp() }
        let bare = try bundle(mac, name: "Bare", info: ["CFBundleName": "Bare"])
        #expect(mac.model.pickedApp(at: bare) == nil && mac.model.editRefusal?.key == "app")
        mac.model.openApp("pulsar")
        #expect(mac.model.editRefusal == nil, "Pulsar's page does not say that “Bare” is not an app Right Here can find")
    }

    /// The window's refusal when an app that this Mac turned off is added after it was picked (the pick said it too, so `pickedApp` hid a missing refusal in `createApp`).
    @Test func addingAnAppThatThisMacTurnedOffAfterItWasPickedSaysWhy() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        try "disabled = [\"terminal\"]\n".write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8)
        await mac.model.refresh()
        #expect(mac.model.editRefusal == nil)
        #expect(await mac.model.createApp(name: "Terminal", bundleID: "com.apple.Terminal", role: .editor) == nil)
        #expect(mac.model.editRefusal == EditRefusal(notice: .appTurnedOff("Terminal"), tab: .overview, key: "app"), "\(String(describing: mac.model.editRefusal))")
    }

    @Test func pickingAnAppLeavesTheRefusalOfAnotherEditor() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.refuse(.busy, on: .overview, key: "general.terminal")
        let app = try bundle(mac, name: "Pulsar", info: ["CFBundleName": "Pulsar", "CFBundleIdentifier": "dev.pulsar-edit.pulsar"])
        #expect(mac.model.pickedApp(at: app) != nil)
        #expect(mac.model.editRefusal?.key == "general.terminal")
    }

    // MARK: The first change of the default Quick Actions is a removal or a move

    @Test func theFirstRemovalOfTheDefaultQuickActionsGoesToThisMacsFileWhenThisMacsDefaultIsNotTheOthers() async throws {
        let shared = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\", \"codex\"]\n"
        let mac = try await started(shared, local: "disabled = [\"claude\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.quickActions?.list.firstChangeTarget == .local)
        #expect(await mac.model.removeChoice(.quickActions, at: 1))
        #expect(text(mac) == shared, "the shared file took this Mac's list, and every other Mac loses an action: \(text(mac))")
        #expect(localText(mac).contains("services"))
    }

    @Test func theFirstMoveOfTheDefaultQuickActionsGoesToThisMacsFileToo() async throws {
        let shared = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\", \"codex\"]\n"
        let mac = try await started(shared, local: "disabled = [\"claude\"]\n"); defer { mac.cleanUp() }
        #expect(await mac.model.moveChoice(.quickActions, 2, by: -1))
        #expect(text(mac) == shared, "the shared file took this Mac's list: \(text(mac))")
        #expect(localText(mac).contains("services"))
    }
}
