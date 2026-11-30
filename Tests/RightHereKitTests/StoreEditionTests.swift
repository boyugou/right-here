import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

struct StoreEditionTests {
    private func destination(_ kind: StoreDestination.Kind) -> StoreDestination {
        StoreDestination(id: "fixture", title: "Fixture", symbol: "folder", application: URL(filePath: "/app"), kind: kind)
    }

    @Test func terminalRechecksTheItemBeforeDispatch() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "notes.command")
        try Data().write(to: file)
        let disguised = folder.appending(path: "shortcut", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(atPath: disguised.path, withDestinationPath: file.path)
        let package = folder.appending(path: "Example.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
        let terminal = destination(.terminal)
        #expect(try terminal.documents(for: [folder]).first?.path == folder.resolvingSymlinksInPath().path)
        for path in [file, disguised, package] {
            let reportedFolder = URL(fileURLWithPath: path.path, isDirectory: true)
            #expect(throws: (any Error).self) { try terminal.documents(for: [reportedFolder]) }
        }
        #expect(throws: (any Error).self) { try terminal.documents(for: [folder, file]) }
    }

    @Test func editorPreservesURLsAndShellCopyRejectsControls() throws {
        let files = [URL(filePath: "/tmp/Field Notes.md"), URL(filePath: "/tmp/second & third")]
        #expect(try destination(.editor).documents(for: files) == files)
        #expect(StorePathFormat.name.text(for: files) == "Field Notes.md\nsecond & third")
        #expect(StorePathFormat.shell.text(for: files) == "'/tmp/Field Notes.md' '/tmp/second & third'")
        #expect(StorePathFormat.shell.text(for: [URL(filePath: "/tmp/line\nbreak")]) == nil)
        let remote = try #require(URL(string: "file://server/tmp/path"))
        #expect(StorePathFormat.absolute.text(for: [remote]) == nil)
        #expect(!destination(.editor).accepts([remote]))
        #expect(!destination(.editor).accepts([]))
    }

    @Test func copiedMarkdownLinksKeepLocalDestinationsAndSelectionOrder() throws {
        let files = ["/tmp/Review [2] #1).md", "/work/a\nb%.md"].map { URL(filePath: $0, directoryHint: .notDirectory) }
        let markdown = try #require(StorePathFormat.markdown.text(for: files))
        let links = markdown.components(separatedBy: "\n")
        #expect(links.count == files.count)
        #expect(links.first?.hasPrefix(#"[Review \[2\] #1).md](<"#) == true)
        #expect(links.last?.hasPrefix(#"[a\\nb%.md](<"#) == true)
        for (link, file) in zip(links, files) {
            let parsed = try AttributedString(markdown: link)
            let url = try #require(parsed.link)
            #expect(url.isFileURL && url.path == file.path)
        }
        #expect(StorePathFormat.parent.text(for: files) == "/tmp\n/work")
        #expect(StorePathFormat.parent.text(for: [URL(filePath: "/")]) == "/")
    }

    @Test func agentReceivesOneDirectoryQueryValue() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appending(path: "R&D #3?mode=edit", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let link = try #require(KnownAgents.codex.desktopLink)
        let url = try #require(destination(.agent(link)).documents(for: [project]).first)
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "codex")
        #expect(parts.queryItems == [URLQueryItem(name: "path", value: project.resolvingSymlinksInPath().path)])
    }
}
