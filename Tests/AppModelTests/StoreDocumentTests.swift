import Foundation
import RightHereCore
import Testing
@testable import AppModel

@Suite("Documents saved from the store edition")
struct StoreDocumentTests {
    @Test(arguments: NewFileTemplate.builtIn)
    func createsTheSelectedFormatAtTheEditedName(_ template: NewFileTemplate) throws {
        let folder = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "会议 notes #2." + template.fileExtension.uppercased())
        try StoreDocument(template, localizer: .english).create(at: file)
        let document = CreateFileStep(path: file.path, contents: template.contents, format: template.format)
        #expect(try Data(contentsOf: file) == Data(document.bytes))
    }

    @Test func preservesAFileThatAppearedBeforeSave() throws {
        let folder = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "draft.md")
        let original = Data("My existing draft".utf8)
        try original.write(to: file)
        #expect(throws: CocoaError.self) { try StoreDocument(.markdown, localizer: .english).create(at: file) }
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func refusesAMismatchedExtensionBeforeCreatingAFile() throws {
        let folder = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "draft.docx")
        #expect(throws: CocoaError(.fileWriteInvalidFileName)) { try StoreDocument(.excel, localizer: .english).create(at: file) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
