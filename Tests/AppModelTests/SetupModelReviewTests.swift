import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: what review 23 found in the presets and templates")
@MainActor
struct SetupModelReviewTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }
    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    private func started(_ config: String = SetupModelReviewTests.sample, local: String? = nil, patience: Duration? = nil) async throws -> Mac {
        let mac = try Mac(patience: patience)
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    private static let twoPresets = sample + "\n[[preset]]\nid = \"one\"\ntitle = \"One\"\nprompt = \"Look at {files}.\"\n\n[[preset]]\nid = \"two\"\ntitle = \"Two\"\nprompt = \"Read {files}.\"\n"
    private static let twoTemplates = sample + "\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n\n[[new_file.template]]\nid = \"b\"\ntitle = \"B\"\nextension = \"b\"\n"

    // MARK: Pages that have nothing to show any more

    @Test func theBuiltInTemplatesComingBackCloseThePageOfTheTemplateThatWasTakenOut() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.menu)
        await mac.model.customizeTemplates()
        for id in ["md", "docx", "xlsx", "pptx"] { await mac.model.removeTemplate(id) }
        mac.model.openTemplate("txt")
        await mac.model.removeTemplate("txt")
        #expect(mac.model.newFile?.isBuiltIn == true && text(mac) == Self.sample, "the built-in templates are back, and the file is as it was")
        #expect(mac.model.templateDetail == nil, "a built-in template has no page: it has nothing to change")
    }

    @Test func undoingTheCustomizingClosesThePageOfATemplateThatIsBuiltInAgain() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.menu)
        await mac.model.customizeTemplates()
        mac.model.openTemplate("txt")
        await mac.model.undoEdit()
        #expect(mac.model.newFile?.isBuiltIn == true && mac.model.templateDetail == nil)
    }

    // MARK: Two clicks, two changes, two reads

    @Test func aSecondClickOnARemovingButtonDoesNothingAndSaysNothingOfAnotherList() async throws {
        let mac = try await started(Self.twoPresets); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.model.openPreset("one")
        async let first: Void = mac.model.removePreset("one")
        async let second: Void = mac.model.removePreset("one")
        _ = await (first, second)
        #expect(mac.model.preset("one") == nil && mac.model.preset("two") != nil && mac.model.presetDetail == nil)
        #expect(mac.model.configEdit != nil && mac.model.editRefusal == nil, "the note of the removal, and not a refusal that contradicts it")
    }

    @Test func aSecondClickOnRemoveTemplateDoesNothingAndSaysNothingOfAnotherList() async throws {
        let mac = try await started(Self.twoTemplates); defer { mac.cleanUp() }
        mac.model.select(.menu)
        mac.model.openTemplate("a")
        async let first: Void = mac.model.removeTemplate("a")
        async let second: Void = mac.model.removeTemplate("a")
        _ = await (first, second)
        #expect(mac.model.template("a") == nil && mac.model.template("b") != nil)
        #expect(mac.model.configEdit != nil && mac.model.editRefusal == nil)
    }

    @Test func aSecondClickOnUseTheBuiltInPresetDoesNothingAndSaysNothingOfAnotherList() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        await mac.model.customizePreset("review")
        _ = await mac.model.createPreset(title: "Mine", prompt: "Look at {files}.")
        async let first: Void = mac.model.removePreset("review")
        async let second: Void = mac.model.removePreset("review")
        _ = await (first, second)
        #expect(mac.model.preset("review")?.origin == .builtIn && mac.model.editRefusal == nil)
    }

    @Test func twoChangesOfAPresetMadeAtOnceAreBothMade() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"); defer { mac.cleanUp() }
        async let title = mac.model.setPresetTitle("mine", "Mine now")
        async let agent = mac.model.setPresetAgent("mine", "claude")
        _ = await (title, agent)
        #expect(text(mac).contains("title = \"Mine now\"") && text(mac).contains("agent = \"claude\""), "\(text(mac))")
    }

    @Test func twoChangesOfATemplateMadeAtOnceAreBothMade() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n"); defer { mac.cleanUp() }
        async let title = mac.model.setTemplateTitle("a", "Aa")
        async let app = mac.model.setTemplateOpensWith("a", "vscode")
        _ = await (title, app)
        #expect(text(mac).contains("title = \"Aa\"") && text(mac).contains("open_with = \"vscode\""), "\(text(mac))")
    }

    @Test func aReadThatBeganBeforeAnEditDoesNotPutTheOldPresetsAndTemplatesBack() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n"); defer { mac.cleanUp() }
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        try await Task.sleep(for: .milliseconds(5))
        _ = await mac.model.setPresetTitle("mine", "Mine now")
        _ = await mac.model.setTemplateTitle("a", "Aa")
        mac.model.apply(stale)
        #expect(mac.model.preset("mine")?.title == "Mine now" && mac.model.template("a")?.title == "Aa")
    }

    @Test func aPageOfSomethingRhTookOutIsClosedByTheNextRead() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n\n[[new_file.template]]\nid = \"b\"\ntitle = \"B\"\nextension = \"b\"\n"); defer { mac.cleanUp() }
        mac.model.openPreset("mine")
        mac.model.openTemplate("a")
        _ = try service(mac).apply([.removeEntry(at: 1, from: "preset"), .removeEntry(at: 1, from: "new_file.template")], actor: .cli)
        await mac.model.refresh()
        #expect(mac.model.presetDetail == nil && mac.model.templateDetail == nil)
    }

    // MARK: Where the note and the refusal of a change are said

    @Test func theNotesOfPresetsAndTemplatesAreSaidUnderTheirOwnEditor() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n\n[[new_file.template]]\nid = \"b\"\ntitle = \"B\"\nextension = \"b\"\n"); defer { mac.cleanUp() }
        _ = await mac.model.setPresetTitle("mine", "Mine now")
        #expect(mac.model.configEdit?.tab == .agents && mac.model.configEdit?.key.hasPrefix("preset.") == true)
        _ = await mac.model.setTemplateTitle("a", "Aa")
        #expect(mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key.hasPrefix("new_file.") == true)
        await mac.model.setNewFileThen(.open)
        #expect(mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key.hasPrefix("new_file.") == true)
        await mac.model.removeTemplate("b")
        #expect(mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key.hasPrefix("new_file.") == true)
        await mac.model.removePreset("mine")
        #expect(mac.model.configEdit?.tab == .agents && mac.model.configEdit?.key.hasPrefix("preset.") == true)
        #expect(await mac.model.setTemplateExtension("a", "x/y") == false)
        #expect(mac.model.editRefusal?.tab == .menu && mac.model.editRefusal?.key.hasPrefix("new_file.") == true, "the templates say it, and the banner of the menu rows does not")
    }

    @Test func theMenuPageKeepsEachChangeWhenSwitchingBetweenEditingAndPreview() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.menu)
        await mac.model.setNewFileThen(.open)
        mac.model.setEditingMenu(true)
        #expect(mac.model.configEdit?.key == "new_file.then", "the templates panel's note, with its Undo, is not the menu editor's to end")
        let before = try Data(contentsOf: mac.paths.configFile)
        await mac.model.moveMenuRow(1, by: 1)
        let edit = try #require(mac.model.configEdit)
        #expect(edit.key == MenuEditorState.key)
        mac.model.setEditingMenu(false)
        #expect(mac.model.configEdit == edit)
        mac.model.menuSample = .oneFile
        await mac.model.undoEdit()
        #expect(try Data(contentsOf: mac.paths.configFile) == before)
        #expect(mac.model.configEdit == nil && mac.model.editRefusal == nil)
    }

    // MARK: The built-in templates and the other Macs

    @Test func aNewTemplateWhenOnlyThisMacsFileDefinesTemplatesStaysInThatFileAndChangesNothingForTheOtherMacs() async throws {
        let mac = try await started(local: "[[new_file.template]]\nid = \"mine\"\ntitle = \"Mine\"\nextension = \"mine\"\n"); defer { mac.cleanUp() }
        #expect(mac.model.newFile?.isBuiltIn == false && mac.model.newFile?.rows.map(\.id) == ["mine"])
        #expect(await mac.model.createTemplate(title: "Python Script", fileExtension: "py"))
        #expect(text(mac) == Self.sample, "the shared file is what the other Macs read: they keep Text Document and Markdown Document")
        #expect(mac.model.newFile?.rows.map(\.id) == ["mine", "python-script"] && localText(mac).contains("id = \"python-script\""), "\(localText(mac))")
        #expect(ConfigParser.parse(text(mac)).config.newFile.templates == NewFileTemplate.builtIn)
    }

    @Test func aMacThatTurnsOffAllTheTemplatesOfTheSharedFileGetsItsBuiltInOnesInItsOwnFileAndTheOtherMacsAreNotTouched() async throws {
        let shared = Self.sample + "\n[[new_file.template]]\nid = \"notes\"\ntitle = \"Notes\"\nextension = \"md\"\n\n[[new_file.template]]\nid = \"todo\"\ntitle = \"Todo\"\nextension = \"txt\"\n"
        let customize = try await started(shared, local: "disabled = [\"notes\", \"todo\"]\n"); defer { customize.cleanUp() }
        #expect(customize.model.newFile?.isBuiltIn == true && customize.model.newFile?.rows.map(\.id) == ["txt", "md", "docx", "xlsx", "pptx"])
        await customize.model.customizeTemplates()
        #expect(text(customize) == shared, "every other Mac reads this file: Text Document and Markdown Document are not added to it")
        #expect(localText(customize).contains("id = \"txt\"") && localText(customize).contains("id = \"md\"") && customize.model.newFile?.isBuiltIn == false, "\(localText(customize))")
        #expect(customize.model.newFile?.rows.map(\.id) == ["txt", "md", "docx", "xlsx", "pptx"] && customize.model.template("txt")?.entry?.target == .local)
        let make = try await started(shared, local: "disabled = [\"notes\", \"todo\"]\n"); defer { make.cleanUp() }
        #expect(await make.model.createTemplate(title: "Python Script", fileExtension: "py"))
        #expect(text(make) == shared && make.model.newFile?.rows.map(\.id) == ["txt", "md", "docx", "xlsx", "pptx", "python-script"], "this Mac keeps the ones it showed, and gets the new one: \(localText(make))")
        #expect(ConfigParser.parse(text(make)).config.newFile.templates.map(\.id) == ["notes", "todo"])
    }

    @Test func aBuiltInPresetThatTheConfigWritesInAnInlineListIsTheConfigsAndIsNotCopiedToTheSharedFile() async throws {
        let mac = try await started(local: "preset = [{ id = \"review\", title = \"Private wording\", prompt = \"Only on this Mac: look at {files}.\" }]\n"); defer { mac.cleanUp() }
        let row = try #require(mac.model.preset("review"))
        #expect(row.origin == .customized && row.entry == nil && row.title == "Private wording", "it is not the built-in preset, and it has no place to edit it by")
        await mac.model.customizePreset("review")
        #expect(text(mac) == Self.sample, "the private wording is not written to the file that every Mac reads")
        #expect(localText(mac).hasPrefix("preset = [{") && !localText(mac).contains("[[preset]]"))
        // A new preset goes to the shared file, which has no inline list; where the list is written as a value in the file it would go to, it is refused and not appended after it.
        let inShared = try await started("preset = [{ id = \"mine\", title = \"Mine\", prompt = \"Look at {files}.\" }]\n\n" + Self.sample); defer { inShared.cleanUp() }
        let before = text(inShared)
        #expect(await inShared.model.createPreset(title: "Other", prompt: "Read {files}.") == false && inShared.model.editRefusal != nil, "a new entry is not appended to a list that is written as a value")
        #expect(text(inShared) == before)
    }

    @Test func aBuiltInPresetWhoseSharedEntryThisMacDropsIsCustomizedInThisMacsOwnFile() async throws {
        let shared = Self.sample.replacingOccurrences(of: "agents = [\"claude\"]", with: "agents = [\"claude\", \"codex\"]") + "\n[[preset]]\nid = \"review\"\ntitle = \"Strict review\"\nprompt = \"Review {files} strictly.\"\nagent = \"codex\"\n"
        let mac = try await started(shared, local: "disabled = [\"codex\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.preset("review")?.origin == .builtIn && mac.model.preset("review")?.hiddenInShared == true)
        await mac.model.customizePreset("review")
        #expect(text(mac) == shared, "the shared entry that every other Mac uses is left as it is")
        #expect(localText(mac).contains("[[preset]]\nid = \"review\"") && mac.model.preset("review")?.entry?.target == .local && mac.model.preset("review")?.origin == .customized, "\(localText(mac))")
        #expect(mac.model.editRefusal == nil)
    }

    @Test func anEmptiedFileNameIsTheDefaultOne() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nbase_name = \"notes\"\nextension = \"a\"\n"); defer { mac.cleanUp() }
        #expect(await mac.model.setTemplateBaseName("a", ""))
        #expect(mac.model.template("a")?.baseName == "untitled" && !text(mac).contains("base_name"), "\(text(mac))")
    }

    // MARK: A change that waits for another

    @Test func aChangeThatCouldNotWaitForTheWindowToBeFreeSaysSo() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n", patience: .milliseconds(100)); defer { mac.cleanUp() }
        mac.runner.answerSlowly(.seconds(3))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.isWorking })
        let before = text(mac)
        let done = await mac.model.setPresetTitle("mine", "Mine now")
        #expect(!done && text(mac) == before && mac.model.editRefusal?.notice == .busy && mac.model.editRefusal?.tab == .agents, "it is said under the editor it was made in")
        repair.cancel()
    }

    @Test func aChangeMadeWhileAnotherIsBeingWrittenWaitsForItAndIsMade() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"); defer { mac.cleanUp() }
        mac.runner.answerSlowly(.milliseconds(60))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.isWorking })
        let done = await mac.model.setPresetTitle("mine", "Mine now")
        #expect(done && text(mac).contains("Mine now") && mac.model.editRefusal == nil, "a change waits for a write of a moment and is then made: \(text(mac))")
        await repair.value
    }
}
