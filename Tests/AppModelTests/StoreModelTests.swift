import Foundation
import RightHereCore
import RightHereKit
import Testing
@testable import AppModel

@MainActor @Suite("The store edition's window")
struct StoreModelTests {
    private let folder: URL
    private let defaults: UserDefaults
    private let suite = "store-model-" + UUID().uuidString

    private final class Clipboard { var texts: [String] = []; var pages: [URL] = [] }
    private let clipboard = Clipboard()

    init() throws {
        folder = try makeTemporaryDirectory()
        defaults = try #require(UserDefaults(suiteName: suite))
    }

    private func model() -> StoreModel {
        let clipboard = clipboard
        return StoreModel(.init(library: StoreLibrary(folder: folder.appending(path: "library", directoryHint: .isDirectory)), folders: StoreFolders(defaults: defaults, sandboxed: false),
                                defaults: defaults, facts: LiveSystemFacts(), localizer: .english, destinations: { _ in [] }, agents: { [] }, isExtensionEnabled: { false },
                                copy: { clipboard.texts.append($0); return true }, openPage: { clipboard.pages.append($0); return true }))
    }

    private func finish() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String) throws -> URL {
        let file = folder.appending(path: name)
        try Data("Text".utf8).write(to: file)
        return file
    }

    private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(done())
    }

    @Test func thePathsFollowTheSelectionAndTheForm() throws {
        defer { finish() }
        let model = model()
        let files = [try file("a.md"), try file("b c.md")]
        #expect(model.pathText == nil && !model.select([], holding: []))
        #expect(model.select(files, holding: []))
        model.format = .name
        #expect(model.pathText == "a.md\nb c.md")
        model.copyPaths()
        #expect(model.copied == .path && clipboard.texts == ["a.md\nb c.md"])
        model.format = .parent
        #expect(model.copied == nil)
        // The next window has the form that was chosen.
        #expect(self.model().format == .parent)
        model.clear()
        #expect(model.urls.isEmpty && model.pathText == nil)
    }

    @Test func aFormThatCannotBeCopiedSaysWhy() {
        defer { finish() }
        let model = model()
        model.format = .mention
        model.select([URL(filePath: "/tmp/line\nbreak.md")], holding: [])
        #expect(model.pathText == nil && model.pathRefusal?.contains("line") == true && model.pathRefusal?.contains("\n") == false)
        model.copyPaths()
        #expect(clipboard.texts.isEmpty)
    }

    @Test func theFilesOfOneSelectionArriveOneByOne() async throws {
        defer { finish() }
        let model = model()
        let files = [try file("a.md"), try file("b.md"), try file("c.md")]
        files.forEach(model.open)
        model.open(try #require(StoreRequest.ask.url))
        #expect(model.wantsRequestField)
        try await wait { model.urls == files }
        model.open(try #require(URL(string: "righthere-finder://new-file/md?folder=/tmp")))
        #expect(model.pendingNewFile?.templateID == "md" && model.urls == files)
        model.pendingNewFile = nil
        model.open(try #require(URL(string: "righthere-finder://new-file/md?folder=/tmp&name=x")))
        #expect(model.pendingNewFile == nil)
    }

    @Test func settingsAreKept() throws {
        defer { finish() }
        let model = model()
        model.addTemplates([try file("Weekly report.docx")])
        let template = try #require(model.settings.templates.first)
        #expect(try model.document(template.id)?.contents == Data("Text".utf8))
        #expect(try model.document(template.id)?.name == "Weekly report" && model.document("md")?.fileExtension == "md" && model.document("none") == nil)
        model.setHidden(true, "zed")
        model.setHidden(true, "zed")
        #expect(self.model().settings == model.settings && model.settings.hidden == ["zed"])
        model.setHidden(false, "zed")
        model.removeTemplate(template)
        #expect(self.model().settings == StoreSettings())
        model.addTemplates([folder])
        #expect(model.failure != nil && model.settings.templates.isEmpty)
    }

    @Test func anItemInNoRepositoryHasNoLink() async throws {
        defer { finish() }
        let model = model()
        model.select([try file("a.md")], holding: [])
        #expect(!model.isInRepository)
        model.makeLink(.copyRepositoryLink)
        try await wait { model.failure != nil }
        #expect(clipboard.texts.isEmpty && model.failure?.contains("a.md") == true)
    }

    @Test func aLinkIsCopiedAndItsPageOpened() async throws {
        defer { finish() }
        let repository = folder.appending(path: "site", directoryHint: .isDirectory)
        try makePushedRepository(at: repository)
        let model = model()
        model.select([repository.appending(path: "a.md")], holding: [])
        #expect(model.isInRepository)
        model.makeLink(.copyRepositoryLink)
        try await wait { model.copied == .link }
        #expect(clipboard.texts.first?.hasPrefix("https://github.com/ann/site/") == true && clipboard.texts.first?.hasSuffix("/a.md") == true)
        model.makeLink(.openRepositoryPage)
        try await wait { !clipboard.pages.isEmpty }
        #expect(clipboard.pages.map(\.absoluteString) == clipboard.texts)
    }

    @Test func theFolderThatIsAskedForIsTheOneThatCounts() throws {
        defer { finish() }
        let model = model()
        let repository = folder.appending(path: "site", directoryHint: .isDirectory)
        let other = folder.appending(path: "other", directoryHint: .isDirectory)
        for each in [repository, other] { try FileManager.default.createDirectory(at: each, withIntermediateDirectories: true) }
        let access = StoreModel.RepositoryAccess(folder: repository, action: .copyRepositoryLink)
        model.grant(nil, for: access)
        #expect(model.failure == nil && model.repositoryFolders.isEmpty)
        model.grant(other, for: access)
        #expect(model.failure?.contains("site") == true && model.repositoryFolders.isEmpty)
        model.grant(folder, for: access)
        #expect(model.repositoryFolders.count == 1)
        model.forget(try #require(model.repositoryFolders.first))
        #expect(model.repositoryFolders.isEmpty)
    }

    @Test func aFolderThatStaysClosedIsAskedForOnce() async throws {
        defer { finish() }
        let repository = folder.appending(path: "site", directoryHint: .isDirectory)
        try makePushedRepository(at: repository)
        let git = repository.appending(path: ".git").path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: git)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git) }
        let model = model()
        model.select([repository.appending(path: "a.md")], holding: [])
        model.makeLink(.copyRepositoryLink)
        try await wait { model.neededAccess != nil }
        let access = try #require(model.neededAccess)
        #expect(access.folder.lastPathComponent == "site" && model.failure == nil)
        model.neededAccess = nil
        model.grant(repository, for: access)
        try await wait { model.failure != nil }
        #expect(model.neededAccess == nil && clipboard.texts.isEmpty)
    }

    @Test func aTemplateGoesWithTheSettingsThatNameIt() throws {
        defer { finish() }
        let library = folder.appending(path: "library", directoryHint: .isDirectory)
        let templates = library.appending(path: "Templates", directoryHint: .isDirectory)
        let model = model()
        model.addTemplates([try file("Letter.txt")])
        let template = try #require(model.settings.templates.first)
        // The settings cannot be saved in a folder that takes no new file.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.path) }
        model.addTemplates([try file("Invoice.txt")])
        model.removeTemplate(template)
        #expect(model.failure != nil && model.settings.templates == [template])
        #expect(try FileManager.default.contentsOfDirectory(atPath: templates.path) == [template.storedName])
    }
}
