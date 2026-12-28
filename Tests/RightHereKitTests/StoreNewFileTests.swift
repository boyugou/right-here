import Foundation
import Testing
import RightHereCore
import RightHereKit

struct StoreNewFileTests {
    @Test func finderRequestsPreserveFolderNamesForEveryBuiltInTemplate() throws {
        for path in ["/", "/Projects/R&D #1?50% + 2", "/\u{301}Notes/预算", "/tmp/literal%2Fnewline\n"] {
            for template in NewFileTemplate.builtIn {
                let directory = URL(filePath: path, directoryHint: .isDirectory)
                let request = try #require(StoreNewFileRequest(templateID: template.id, directory: directory))
                let url = try #require(StoreRequest.newFile(request).url)
                guard case .newFile(let received)? = StoreRequest(url: url) else { Issue.record("not a request"); return }
                #expect(received.templateID == template.id)
                #expect(received.directory.path.utf8.elementsEqual(path.utf8))
            }
        }
    }

    @Test(arguments: [
        "https://new-file/md?folder=/tmp", "righthere-finder://open/md?folder=/tmp",
        "righthere-finder://new-file/../md?folder=/tmp", "righthere-finder://new-file/a/b?folder=/tmp", "righthere-finder://new-file/?folder=/tmp",
        "righthere-finder://new-file/md?folder=relative", "righthere-finder://window?q=hello", "righthere-finder://window/tmp", "righthere-finder://window#x",
        "righthere-finder://handover", "righthere-finder://handover/latest", "righthere-finder://handover/B1E0F5A4-0D0E-4E6B-9C39-9C2B6E0B7F11?item=/tmp",
        "righthere-finder://new-file/md?folder=/tmp&folder=/", "righthere-finder://new-file/md?folder=/tmp&name=x",
        "righthere-finder://new-file/md?folder=/tmp%00x", "righthere-finder://new-file/md?folder=//server/share",
        "righthere-finder://new-file/md?folder=/tmp#fragment", "righthere-finder://name@new-file/md?folder=/tmp",
    ])
    func onlyASingleFolderHintAndAPlainTemplateNameAreAccepted(_ raw: String) throws {
        #expect(StoreRequest(url: try #require(URL(string: raw))) == nil)
    }

    @Test func theOtherRequestsNameNoItem() throws {
        for request in [StoreRequest.window, .handover(UUID())] { #expect(StoreRequest(url: try #require(request.url)) == request) }
    }

    @Test func newFilesGoInsideFoldersAndBesideFilesOrPackages() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "draft.md", directoryHint: .notDirectory)
        try Data().write(to: file)
        let package = directory.appending(path: "Sample.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
        for item in [directory, file, package] {
            #expect(StoreNewFileRequest.directory(near: item).path == directory.path)
        }
    }
}
