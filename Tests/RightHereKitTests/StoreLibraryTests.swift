import Foundation
import RightHereCore
@testable import RightHereKit
import Testing

struct StoreLibraryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "store-library-" + UUID().uuidString, directoryHint: .isDirectory)

    private func write(_ name: String, _ contents: Data = Data("A report".utf8)) throws -> URL {
        let file = folder.appending(path: name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file)
        return file
    }

    @Test func settingsComeBackAndWhatCannotBeReadIsLeftOut() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = StoreLibrary(folder: folder)
        #expect(library.settings() == StoreSettings())
        let settings = StoreSettings(terminal: "ghostty", editor: "zed", apps: [.init(id: "com.example.notes", name: "Notes")], hidden: ["warp"],
                                     templates: [.init(id: "1-A", title: "Report", fileExtension: "docx")], agent: "claude-link")
        try library.save(settings)
        #expect(library.settings() == settings)
        _ = try write("settings.json", Data(#"{"editor": "zed", "terminal": 7, "apps": "none", "later": true, "templates": [{"id": "../x", "title": "Out", "fileExtension": "md"}]}"#.utf8))
        #expect(library.settings() == StoreSettings(editor: "zed"))
        _ = try write("settings.json", Data("{".utf8))
        #expect(library.settings() == StoreSettings())
    }

    @Test func aTemplateIsACopy() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = StoreLibrary(folder: folder.appending(path: "library", directoryHint: .isDirectory))
        let file = try write("Weekly report.docx")
        let template = try library.addTemplate(file)
        #expect(template.title == "Weekly report" && template.fileExtension == "docx")
        try FileManager.default.removeItem(at: file)
        #expect(try library.contents(of: template) == Data("A report".utf8))
        try library.removeTemplate(template)
        #expect(throws: (any Error).self) { try library.contents(of: template) }
    }

    @Test(arguments: ["Makefile", "a.tar gz", "a.\u{202E}md", "line\nbreak.md"])
    func aNameThatDoesNotSayWhatItIs(_ name: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try write(name)
        #expect(throws: StoreLibrary.NotATemplate(name: name)) { try StoreLibrary(folder: folder).addTemplate(file) }
        #expect(!StoreLibrary.NotATemplate(name: name).text(in: .english).contains("%"))
    }

    @Test func aFolderAndALargeFileAreNoTemplates() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = StoreLibrary(folder: folder)
        let package = folder.appending(path: "Draft.rtfd", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let large = try write("large.md")
        try FileHandle(forWritingTo: large).truncate(atOffset: UInt64(StoreLibrary.largestTemplate) + 1)
        for file in [package, large] { #expect(throws: StoreLibrary.NotATemplate.self) { try library.addTemplate(file) } }
    }

    @Test func aFolderThatWasChosenIsKeptAndHoldsTheOnesInIt() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "store-folders-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let inner = folder.appending(path: "work/site", directoryHint: .isDirectory)
        let other = folder.appending(path: "worktree", directoryHint: .isDirectory)
        for each in [inner, other] { try FileManager.default.createDirectory(at: each, withIntermediateDirectories: true) }
        let folders = StoreFolders(defaults: defaults, sandboxed: false)
        func paths() -> [String] { folders.all.map { $0.resolvingSymlinksInPath().lastPathComponent } }
        try folders.add(inner)
        try folders.add(other)
        #expect(paths() == ["site", "worktree"])
        try folders.add(folder.appending(path: "work", directoryHint: .isDirectory))
        #expect(paths() == ["worktree", "work"])
        #expect(StoreFolders.contains(folder.appending(path: "work"), inner) && !StoreFolders.contains(folder.appending(path: "work"), other))
        folders.remove(try #require(folders.all.first))
        #expect(paths() == ["work"])
        #expect(folders.whileOpen { 7 } == 7)
    }
}
