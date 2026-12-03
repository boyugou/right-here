import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the prompt presets")
@MainActor
struct SetupModelPresetTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"

    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }
    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    private func started(_ config: String = SetupModelPresetTests.sample, local: String? = nil) async throws -> Mac {
        let mac = try Mac()
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    @Test func aPresetOfOnesOwnIsMadeEditedAndTakenOut() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(mac.model.presets?.rows.map(\.id) == ["review", "explain", "tests"] && mac.model.presets?.rows.allSatisfy { $0.origin == .builtIn } == true)
        #expect(await mac.model.createPreset(title: "Find Bugs", prompt: "Find bugs in {files}."))
        #expect(text(mac).contains("[[preset]]\nid = \"find-bugs\"\ntitle = \"Find Bugs\"\nprompt = \"Find bugs in {files}.\"\n"), "\(text(mac))")
        #expect(mac.model.preset("find-bugs")?.origin == .own && mac.model.presets?.rows.last?.id == "find-bugs")
        #expect(await mac.model.setPresetTitle("find-bugs", "Bug hunt"))
        #expect(await mac.model.setPresetPrompt("find-bugs", "Hunt for bugs in {files}."))
        #expect(await mac.model.setPresetAgent("find-bugs", "claude"))
        #expect(await mac.model.setPresetMaxFiles("find-bugs", 7))
        let row = try #require(mac.model.preset("find-bugs"))
        #expect(row.title == "Bug hunt" && row.prompt == "Hunt for bugs in {files}." && row.agent == "claude" && row.maxFiles == 7, "\(text(mac))")
        await mac.model.undoEdit()
        #expect(mac.model.preset("find-bugs")?.maxFiles == AgentPreset.defaultMaxFiles, "one Undo takes back the last change")
        mac.model.openPreset("find-bugs")
        await mac.model.removePreset("find-bugs")
        #expect(mac.model.preset("find-bugs") == nil && mac.model.presetDetail == nil && !text(mac).contains("find-bugs"), "its page closes with it")
    }

    @Test func aNewPresetTakesNoIdThatAFileHasEvenWhenTheWindowDoesNotShowItYet() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        // Another tool added a preset after the window read the config.
        try (Self.sample + "\n[[preset]]\nid = \"find-bugs\"\ntitle = \"Theirs\"\nprompt = \"Look at {files}.\"\n").write(to: mac.paths.configFile, atomically: true, encoding: .utf8)
        #expect(mac.model.preset("find-bugs") == nil)
        #expect(await mac.model.createPreset(title: "Find Bugs", prompt: "Find bugs in {files}."))
        #expect(text(mac).contains("id = \"find-bugs-2\"") && text(mac).contains("title = \"Theirs\""), "\(text(mac))")
    }

    @Test func aBuiltInPresetIsMadeTheOwnersChangedAndPutBack() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.setPresetTitle("review", "Strict"), "a built-in preset has no entry to change: nothing is done")
        #expect(text(mac) == Self.sample)
        await mac.model.customizePreset("review")
        #expect(mac.model.preset("review")?.origin == .customized && text(mac).contains("id = \"review\""))
        #expect(await mac.model.setPresetPrompt("review", "Be strict about {files}."))
        #expect(mac.model.preset("review")?.prompt == "Be strict about {files}." && mac.model.presets?.rows.map(\.id) == ["review", "explain", "tests"], "replaced in place")
        await mac.model.removePreset("review")
        #expect(mac.model.preset("review")?.origin == .builtIn && text(mac) == Self.sample, "the built-in preset is back, and the file is as it was")
    }

    @Test func aPresetThatThisMacsFileWritesIsChangedInThatFile() async throws {
        let shared = Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"
        let mac = try await started(shared, local: "[[preset]]\nid = \"other\"\ntitle = \"Other\"\nprompt = \"Read {files}.\"\n"); defer { mac.cleanUp() }
        #expect(mac.model.preset("mine")?.entry == PresetRowState.Entry(target: .shared, position: 1) && mac.model.preset("other")?.entry == PresetRowState.Entry(target: .local, position: 1), "position 1 of each file is another preset")
        #expect(await mac.model.setPresetTitle("other", "Other one"))
        #expect(localText(mac).contains("title = \"Other one\"") && text(mac) == shared)
        #expect(await mac.model.setPresetTitle("mine", "Mine now"))
        #expect(text(mac).contains("title = \"Mine now\"") && localText(mac).contains("title = \"Other one\""))
        await mac.model.undoEdit()
        #expect(text(mac) == shared && localText(mac).contains("Other one"), "Undo goes to the file the change was made in")
    }

    @Test func aPresetThatMovedUnderTheEditIsNotChangedInPlaceOfAnother() async throws {
        let shared = Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"
        let mac = try await started(shared); defer { mac.cleanUp() }
        // Something else puts a preset above it: place 1 is not `mine` any more.
        _ = try service(mac).apply(.addEntry(to: "preset", fields: [ConfigField("id", .string("first")), ConfigField("title", .string("First")), ConfigField("prompt", .string("Do {files}."))], at: 1), actor: .cli)
        let before = text(mac)
        #expect(await mac.model.setPresetTitle("mine", "Changed") == false)
        #expect(text(mac) == before && mac.model.notice == .listChanged, "refused, and the window says the list changed")
        #expect(mac.model.preset("mine")?.entry?.position == 2, "and it reads again")
    }

    @Test func aPresetsPageIsClosedWhenSomethingElseTakesItOutAndTheWindowReadsAgain() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.model.openPreset("mine")
        _ = try service(mac).apply(.removeEntry(at: 1, from: "preset"), actor: .cli)
        await mac.model.refresh()
        #expect(mac.model.preset("mine") == nil && mac.model.presetDetail == nil)
    }

    @Test func aPromptTheConfigRefusesIsNotWrittenAndWhatWasTypedIsKept() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        await mac.model.customizePreset("explain")
        let before = text(mac)
        #expect(await mac.model.setPresetPrompt("explain", "line\nbreak {files}") == false)
        #expect(await mac.model.setPresetPrompt("explain", "unknown {file} placeholder") == false)
        #expect(await mac.model.setPresetPrompt("explain", "-starts with a dash {files}") == false)
        #expect(text(mac) == before && mac.model.editRefusal != nil)
        #expect(await mac.model.createPreset(title: "A", prompt: "bad\\slash {files}") == false && text(mac) == before)
    }

    @Test func leavingTheAgentsSectionClosesAPresetsPage() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.model.openPreset("review")
        #expect(mac.model.presetDetail == "review" && mac.model.agentDetail == nil)
        mac.model.openAgentOptions("claude")
        #expect(mac.model.presetDetail == nil && mac.model.agentDetail == "claude", "one page at a time")
        mac.model.openPreset("tests")
        mac.model.select(.overview)
        #expect(mac.model.presetDetail == nil)
    }
}
