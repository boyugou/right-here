import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the new-file templates")
@MainActor
struct SetupModelNewFileTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"

    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }

    private func started(_ config: String = SetupModelNewFileTests.sample, local: String? = nil) async throws -> Mac {
        let mac = try Mac()
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    @Test func theBuiltInTemplatesAreWrittenOutAsTheConfigsOwnByTheFirstChange() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(mac.model.newFile?.isBuiltIn == true && mac.model.newFile?.rows.map(\.id) == ["txt", "md", "docx", "xlsx", "pptx"])
        #expect(await mac.model.setTemplateTitle("txt", "Notes"), "a built-in template has no entry to change: nothing is done")
        #expect(text(mac) == Self.sample)
        await mac.model.customizeTemplates()
        #expect(mac.model.newFile?.isBuiltIn == false && mac.model.newFile?.rows.map(\.id) == ["txt", "md", "docx", "xlsx", "pptx"] && text(mac).contains("[[new_file.template]]\nid = \"txt\""), "\(text(mac))")
        #expect(await mac.model.setTemplateTitle("txt", "Notes"))
        #expect(mac.model.template("txt")?.title == "Notes")
        await mac.model.undoEdit()
        #expect(mac.model.template("txt")?.title == "Text Document")
    }

    @Test func aTemplateIsMadeEditedAndTakenOutAndTheLastOneGivesTheBuiltInOnesBack() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.createTemplate(title: "Python Script", fileExtension: ".py"))
        #expect(mac.model.newFile?.rows.map(\.id) == ["txt", "md", "docx", "xlsx", "pptx", "python-script"] && mac.model.template("python-script")?.fileExtension == "py", "the built-in templates were written out first: \(text(mac))")
        #expect(await mac.model.setTemplateContents("python-script", "#!/usr/bin/env python3\nprint(1)\n"))
        #expect(await mac.model.setTemplateBaseName("python-script", "main"))
        #expect(await mac.model.setTemplateExtension("python-script", "pyw"))
        let row = try #require(mac.model.template("python-script"))
        #expect(row.contents == "#!/usr/bin/env python3\nprint(1)\n" && row.baseName == "main" && row.fileExtension == "pyw", "\(text(mac))")
        #expect(await mac.model.setTemplateOpensWith("python-script", "vscode"))
        #expect(mac.model.template("python-script")?.openWith == "vscode")
        mac.model.openTemplate("python-script")
        await mac.model.removeTemplate("python-script")
        #expect(mac.model.template("python-script") == nil && mac.model.templateDetail == nil)
        for id in ["txt", "md", "docx", "xlsx", "pptx"] { await mac.model.removeTemplate(id) }
        #expect(mac.model.newFile?.isBuiltIn == true && text(mac) == Self.sample, "taking the last one out gives the built-in templates back, and the file as it was")
    }

    @Test func aNewTemplateTakesNoIdThatAFileHasEvenWhenTheWindowDoesNotShowItYet() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        await mac.model.customizeTemplates()
        // Another tool added a template after the window read the config.
        try (text(mac) + "\n[[new_file.template]]\nid = \"python-script\"\ntitle = \"Theirs\"\nextension = \"py\"\n").write(to: mac.paths.configFile, atomically: true, encoding: .utf8)
        #expect(mac.model.template("python-script") == nil)
        #expect(await mac.model.createTemplate(title: "Python Script", fileExtension: "py"))
        #expect(text(mac).contains("id = \"python-script-2\"") && text(mac).contains("title = \"Theirs\""), "\(text(mac))")
    }

    @Test func whatHappensAfterAFileIsMadeIsChosenAndTheDefaultIsTheSettingTakenOut() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        await mac.model.setNewFileThen(.open)
        #expect(text(mac).contains("[new_file]\nthen = \"open\"") && mac.model.newFile?.then == .open)
        await mac.model.setNewFileThen(.reveal)
        #expect(!text(mac).contains("then") && mac.model.newFile?.then == .reveal)
    }

    @Test func aTemplateInThisMacsFileIsChangedInThatFile() async throws {
        let shared = Self.sample + "\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n"
        let mac = try await started(shared, local: "[[new_file.template]]\nid = \"b\"\ntitle = \"B\"\nextension = \"b\"\n"); defer { mac.cleanUp() }
        #expect(mac.model.template("a")?.entry == EntryLocation(target: .shared, position: 1) && mac.model.template("b")?.entry == EntryLocation(target: .local, position: 1))
        #expect(await mac.model.setTemplateTitle("b", "Bee"))
        #expect(localText(mac).contains("title = \"Bee\"") && text(mac) == shared)
        await mac.model.undoEdit()
        #expect(localText(mac).contains("title = \"B\""))
    }

    @Test func aTemplateTheConfigRefusesIsNotWrittenAndWhatWasTypedIsKept() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n"); defer { mac.cleanUp() }
        let before = text(mac)
        #expect(await mac.model.setTemplateExtension("a", "x/y") == false)
        #expect(await mac.model.setTemplateBaseName("a", "a/b") == false)
        #expect(await mac.model.setTemplateOpensWith("a", "no-such-app") == false)
        #expect(text(mac) == before && mac.model.editRefusal != nil)
        #expect(await mac.model.createTemplate(title: "Bad", fileExtension: "a.b") == false && text(mac) == before)
    }

    @Test func whatHappensAfterAFileIsMadeIsWrittenToTheFileThatDecidesItOnThisMac() async throws {
        let mac = try await started(local: "[new_file]\nthen = \"nothing\"\n"); defer { mac.cleanUp() }
        #expect(mac.model.newFile?.then == .nothing)
        await mac.model.setNewFileThen(.open)
        #expect(localText(mac).contains("then = \"open\"") && text(mac) == Self.sample && mac.model.newFile?.then == .open, "this Mac's own file decides, so the change goes there: \(localText(mac))")
    }

    @Test func aTemplateThisMacTurnsOffStaysInTheSharedFileWhenTheFirstNewTemplateIsMade() async throws {
        let mac = try await started(local: "disabled = [\"md\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.newFile?.rows.map(\.id) == ["txt", "docx", "xlsx", "pptx"] && mac.model.newFile?.isBuiltIn == true)
        #expect(await mac.model.createTemplate(title: "Python Script", fileExtension: "py"))
        #expect(mac.model.newFile?.rows.map(\.id) == ["txt", "docx", "xlsx", "pptx", "python-script"], "the one this Mac turns off stays off here")
        #expect(text(mac).contains("id = \"txt\"") && text(mac).contains("id = \"md\"") && text(mac).contains("id = \"python-script\""), "and every other Mac still has both built-in templates: \(text(mac))")
    }

    @Test func aNewTemplateTakesNoIdThatThisMacTurnsOff() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"notes\"\ntitle = \"Notes\"\nextension = \"txt\"\n", local: "disabled = [\"python\"]\n"); defer { mac.cleanUp() }
        #expect(await mac.model.createTemplate(title: "Python", fileExtension: "py"), "the first Add makes a template that is shown")
        #expect(mac.model.newFile?.rows.map(\.id) == ["notes", "python-2"] && !text(mac).contains("id = \"python\"\n"), "\(text(mac))")
    }

    @Test func aTemplatesPageIsClosedWhenSomethingElseTakesItOutAndTheWindowReadsAgain() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"a\"\ntitle = \"A\"\nextension = \"a\"\n"); defer { mac.cleanUp() }
        mac.model.select(.menu)
        mac.model.openTemplate("a")
        _ = try ConfigService(paths: mac.paths, environment: [:]).apply(.removeEntry(at: 1, from: "new_file.template"), actor: .cli)
        await mac.model.refresh()
        #expect(mac.model.template("a") == nil && mac.model.templateDetail == nil)
    }

    @Test func aTemplatePageIsLeftWhenTheSectionIsLeft() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.menu)
        mac.model.openTemplate("txt")
        #expect(mac.model.templateDetail == "txt")
        mac.model.select(.overview)
        #expect(mac.model.templateDetail == nil)
    }
}
