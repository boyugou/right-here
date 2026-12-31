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

    private var library: StoreLibrary { StoreLibrary(folder: folder.appending(path: "library", directoryHint: .isDirectory)) }

    /// - Parameter apps: Of `KnownApps`. They are installed nowhere, so that no test opens one.
    private func model(apps: Set<String> = []) -> StoreModel {
        let clipboard = clipboard
        let nowhere = folder.appending(path: "Nowhere.app", directoryHint: .isDirectory)
        let installed = Dictionary(uniqueKeysWithValues: KnownApps.all.filter { apps.contains($0.id) }.map { ($0.bundleIDs[0], nowhere) })
        let destinations = StoreDestination.installed(facts: FakeSystemFacts(applications: installed), localizer: .english).filter { apps.contains($0.id) }
        return StoreModel(.init(library: library, folders: StoreFolders(defaults: defaults, library: library, sandboxed: false),
                                defaults: defaults, facts: LiveSystemFacts(), localizer: .english, destinations: { _ in destinations }, agents: { [] }, isExtensionEnabled: { true },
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

    @Test(arguments: ["absolute", "name", "parent", "shell", "fileURL", "markdown"])
    func settingsFromThePublishedStoreEditionSurviveAnUpgrade(_ saved: String) {
        defer { finish() }
        defaults.set(saved, forKey: "copyPathFormat")
        #expect(model().format.rawValue == saved)
    }

    @Test func aSecondCopyOfAnEditorRestoresTheExistingChoice() throws {
        defer { finish() }
        let model = model(apps: ["zed"])
        let editor = try #require(model.destinations.first)
        let copy = folder.appending(path: "Another.app", directoryHint: .isDirectory)
        let contents = copy.appending(path: "Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": editor.bundleID, "CFBundlePackageType": "APPL"]
        try PropertyListEncoder().encode(info).write(to: contents.appending(path: "Info.plist"))
        model.setHidden(true, editor.id)
        model.addApp(copy)
        #expect(model.settings.apps.isEmpty && model.settings.hidden.isEmpty)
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
        try await wait { model.urls == files }
        model.open(try #require(URL(string: "righthere-finder://new-file/md?folder=/tmp")))
        #expect(model.pendingNewFile?.templateID == "md" && model.urls == files)
        model.pendingNewFile = nil
        model.open(try #require(URL(string: "righthere-finder://new-file/md?folder=/tmp&name=x")))
        #expect(model.pendingNewFile == nil)
    }

    @Test func theFinderMenuBringsItsItems() throws {
        defer { finish() }
        let model = model()
        func hand(_ handover: StoreHandover, as id: UUID? = nil) throws {
            try library.leave(handover)
            model.open(try #require(StoreRequest.handover(id ?? handover.id).url))
        }
        try hand(StoreHandover(.window, [try file("a.md")]))
        #expect(model.urls.map(\.lastPathComponent) == ["a.md"] && !model.wantsRequestField)
        try hand(StoreHandover(.ask, [try file("b.md")]), as: UUID())
        #expect(model.urls.map(\.lastPathComponent) == ["a.md"] && !model.wantsRequestField)
        try hand(StoreHandover(.ask, [try file("b.md"), try file("c.md")]))
        #expect(model.urls.map(\.lastPathComponent) == ["b.md", "c.md"] && model.wantsRequestField)
        try hand(StoreHandover(.open("not installed"), [try file("d.md")]))
        #expect(model.urls.map(\.lastPathComponent) == ["d.md"] && model.neededAccess == nil && model.failure == nil)
    }

    @Test func aFileThatIsClosedIsAskedForOnce() async throws {
        defer { finish() }
        let closed = try file("a.md")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed.path)
        let model = model(apps: ["zed"])
        let handover = StoreHandover(.open("zed"), [closed])
        try library.leave(handover)
        model.open(try #require(StoreRequest.handover(handover.id).url))
        try await wait { model.neededAccess != nil }
        let access = try #require(model.neededAccess)
        #expect(access.purpose == .open("zed") && access.folder == closed && model.needsFolder && model.failure == nil)
        model.neededAccess = nil
        model.grant(folder, for: access)
        try await wait { model.failure != nil }
        #expect(model.failure?.contains("a.md") == true && model.neededAccess == nil && !model.needsFolder)
    }

    @Test func anOldPermissionSheetCannotActOnANewSelection() throws {
        defer { finish() }
        let first = try file("first.md")
        let model = model(apps: ["zed"])
        model.select([first], holding: [])
        let access = StoreModel.FolderAccess(purpose: .open("zed"), folder: first, start: folder, selection: model.urls)
        let second = try file("second.md")
        model.select([second], holding: [])
        model.grant(folder, for: access)
        #expect(model.urls == [second] && model.folders.isEmpty && !model.isBusy)
    }

    @Test func aFolderCanBeChosenAheadOfTheFirstAction() throws {
        defer { finish() }
        let model = model()
        #expect(model.needsFolder)
        model.chooseFolder()
        let access = try #require(model.neededAccess)
        #expect(access.purpose == .later && access.folder == nil && access.start == model.around.facts.homeDirectory)
        model.grant(folder, for: access)
        #expect(!model.needsFolder && model.failure == nil && self.model().folders.count == 1)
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
        #expect(!model.canMakeLink)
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
        #expect(model.canMakeLink)
        model.makeLink(.copyRepositoryLink)
        #expect(!model.canMakeLink)
        try await wait { model.copied == .link }
        #expect(model.canMakeLink)
        #expect(clipboard.texts.first?.hasPrefix("https://github.com/ann/site/") == true && clipboard.texts.first?.hasSuffix("/a.md") == true)
        model.makeLink(.openRepositoryPage)
        try await wait { !clipboard.pages.isEmpty }
        #expect(clipboard.pages.map(\.absoluteString) == clipboard.texts)
        model.clear()
        #expect(!model.canMakeLink)
    }

    @Test func theFolderThatIsAskedForIsTheOneThatCounts() throws {
        defer { finish() }
        let model = model()
        let repository = folder.appending(path: "site", directoryHint: .isDirectory)
        let other = folder.appending(path: "other", directoryHint: .isDirectory)
        for each in [repository, other] { try FileManager.default.createDirectory(at: each, withIntermediateDirectories: true) }
        let access = StoreModel.FolderAccess(purpose: .link(.copyRepositoryLink), folder: repository, start: repository)
        model.grant(nil, for: access)
        #expect(model.failure == nil && model.folders.isEmpty)
        model.grant(other, for: access)
        #expect(model.failure?.contains("site") == true && model.folders.isEmpty)
        model.grant(folder, for: access)
        #expect(model.folders.count == 1)
        model.forget(try #require(model.folders.first))
        #expect(model.folders.isEmpty)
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
        #expect(access.folder?.lastPathComponent == "site" && model.failure == nil)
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
