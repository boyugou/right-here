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

    @Test func theAppTakesWhatWasLeftForItOnce() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = StoreLibrary(folder: folder.appending(path: "library", directoryHint: .isDirectory))
        let items = [URL(filePath: "/tmp/Notes #1\n\u{301}.md"), URL(filePath: "/tmp/Work", directoryHint: .isDirectory)]
        let first = StoreHandover(.ask, items)
        let second = StoreHandover(.open("zed"), items)
        #expect(library.take(first.id) == nil)
        try library.leave(first)
        try library.leave(second)
        // A link with another number, such as one from a page on the web, gets nothing and takes nothing away.
        #expect(library.take(first.id) == nil && library.take(UUID()) == nil)
        let taken = try #require(library.take(second.id))
        #expect(taken == second && taken.items.map(\.hasDirectoryPath) == [false, true])
        #expect(library.take(second.id) == nil)
        for items in [[], [try #require(URL(string: "file://server/share/a.md"))], [try #require(URL(string: "https://example.com"))]] {
            let refused = StoreHandover(.window, items)
            try library.leave(refused)
            #expect(library.take(refused.id) == nil)
        }
    }

    @Test func onlyOneOfManyReadersCanClaimAnAction() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = StoreLibrary(folder: folder)
        let request = StoreHandover(.window, [try write("item.txt")])
        try library.leave(request)
        let taken = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<16 { group.addTask { library.take(request.id) == request } }
            var count = 0
            for await claimed in group where claimed { count += 1 }
            return count
        }
        #expect(taken == 1)
    }

    @Test func settingsTooLargeToReadCannotReplaceWorkingSettings() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = StoreLibrary(folder: folder)
        try library.save(StoreSettings(editor: "zed"))
        let oversized = StoreSettings(editor: String(repeating: "a", count: 1 << 20))
        #expect(throws: (any Error).self) { try library.save(oversized) }
        #expect(library.settings().editor == "zed")
    }

    /// The folders of the app and those of the extension, each with settings of its own and the same shared folder.
    private func withFolders(_ body: (_ app: StoreFolders, _ finder: StoreFolders) throws -> Void) throws {
        let suites = (0..<2).map { _ in "store-folders-" + UUID().uuidString }
        defer {
            for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
            try? FileManager.default.removeItem(at: folder)
        }
        let library = StoreLibrary(folder: folder.appending(path: "library", directoryHint: .isDirectory))
        let both = try suites.map { StoreFolders(defaults: try #require(UserDefaults(suiteName: $0)), library: library, sandboxed: false) }
        try body(both[0], both[1])
    }

    private func make(_ name: String) throws -> URL {
        let made = folder.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        return made
    }

    private func names(_ folders: StoreFolders) -> [String] { folders.all.map { $0.resolvingSymlinksInPath().lastPathComponent } }

    @Test func aFolderThatWasChosenIsKeptAndHoldsTheOnesInIt() throws {
        try withFolders { folders, _ in
            let inner = try make("work/site")
            let other = try make("worktree")
            try folders.add(inner)
            try folders.add(other)
            #expect(names(folders) == ["site", "worktree"])
            try folders.add(folder.appending(path: "work", directoryHint: .isDirectory))
            #expect(names(folders) == ["worktree", "work"])
            #expect(StoreFolders.contains(folder.appending(path: "work"), inner) && !StoreFolders.contains(folder.appending(path: "work"), other))
            try folders.remove(try #require(folders.all.first))
            #expect(names(folders) == ["work"])
            #expect(folders.whileOpen { 7 } == 7)
        }
    }

    @Test func theExtensionHasTheFoldersOfTheAppAndNoOthers() throws {
        try withFolders { app, finder in
            finder.adopt()
            #expect(finder.all.isEmpty)
            try app.add(try make("work"))
            try app.add(try make("notes"))
            finder.adopt()
            #expect(names(finder) == ["work", "notes"])
            // What the app left works until the Mac starts again, and what the extension made of it goes on.
            let shared = StoreLibrary(folder: folder.appending(path: "library", directoryHint: .isDirectory)).sharedFolders
            let left = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: shared)) as? [[String: Any]])
            try JSONSerialization.data(withJSONObject: left.map { ["path": $0["path"], "data": Data("old".utf8).base64EncodedString()] }).write(to: shared)
            finder.adopt()
            #expect(names(finder) == ["work", "notes"])
            try app.remove(try #require(app.all.first))
            finder.adopt()
            #expect(names(finder) == ["notes"])
            // A folder that was moved is still the one the person chose.
            try FileManager.default.moveItem(at: folder.appending(path: "notes"), to: folder.appending(path: "journal"))
            try app.share()
            finder.adopt()
            #expect(names(app) == ["journal"] && names(finder) == ["journal"])
        }
    }

    @Test func missingOrDamagedSharedListCannotPreserveOldAccess() throws {
        try withFolders { app, finder in
            let shared = StoreLibrary(folder: folder.appending(path: "library", directoryHint: .isDirectory)).sharedFolders
            try app.add(try make("work"))
            finder.adopt()
            #expect(names(finder) == ["work"])
            try Data("{".utf8).write(to: shared)
            finder.adopt()
            #expect(finder.all.isEmpty)
            try app.share()
            finder.adopt()
            #expect(names(finder) == ["work"])
            try FileManager.default.removeItem(at: shared)
            finder.adopt()
            #expect(finder.all.isEmpty)
        }
    }

    @Test func aFailedShareDoesNotReportAChangeInAccess() throws {
        try withFolders { app, _ in
            let work = try make("work")
            try app.add(work)
            let shared = folder.appending(path: "library")
            try FileManager.default.removeItem(at: shared)
            try Data().write(to: shared)
            #expect(throws: (any Error).self) { try app.remove(work) }
            let more = try make("notes")
            #expect(throws: (any Error).self) { try app.add(more) }
            #expect(names(app) == ["work"])
        }
    }

    @Test func thePanelSuggestsOnlyTheFolderNeeded() {
        func start(_ path: String, _ hint: URL.DirectoryHint = .notDirectory) -> String {
            StoreFolders.suggestion(for: URL(filePath: path, directoryHint: hint)).path
        }
        #expect(start("/Users/tester/Work/a.md") == "/Users/tester/Work" && start("/Users/tester/Work", .isDirectory) == "/Users/tester/Work")
        #expect(start("/Volumes/Backup/2026/a.md") == "/Volumes/Backup/2026" && start("/Volumes/Backup", .isDirectory) == "/Volumes/Backup")
        #expect(start("/opt/tools/a.md") == "/opt/tools" && start("/opt/tools", .isDirectory) == "/opt/tools" && start("/Users/tester2/a.md") == "/Users/tester2")
    }

    @MainActor @Test func anItemThatIsClosedIsNotHandedOver() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try write("closed.md")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        #expect(!StoreFolders.mayOpen(file) && StoreFolders.mayOpen(folder))
        let suite = "store-folders-" + UUID().uuidString
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let folders = StoreFolders(defaults: try #require(UserDefaults(suiteName: suite)), library: StoreLibrary(folder: folder), sandboxed: false)
        // The app is nowhere, so that nothing opens when the check is gone.
        let editor = StoreDestination(id: "editor", title: "Editor", name: "Editor", application: folder.appending(path: "Nowhere.app"), bundleID: "com.example.nowhere", kind: .editor)
        await #expect(throws: StoreFolders.Closed(item: file)) { try await editor.open([file], with: folders) }
    }
}
