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
                let url = try #require(request.url)
                let received = try #require(StoreNewFileRequest(url: url))
                #expect(received.template == template)
                #expect(received.directory.path.utf8.elementsEqual(path.utf8))
            }
        }
    }

    @Test(arguments: [
        "https://new-file/md?folder=/tmp", "righthere-finder://open/md?folder=/tmp",
        "righthere-finder://new-file/other?folder=/tmp", "righthere-finder://new-file/md?folder=relative",
        "righthere-finder://new-file/md?folder=/tmp&folder=/", "righthere-finder://new-file/md?folder=/tmp&name=x",
        "righthere-finder://new-file/md?folder=/tmp%00x", "righthere-finder://new-file/md?folder=//server/share",
        "righthere-finder://new-file/md?folder=/tmp#fragment", "righthere-finder://name@new-file/md?folder=/tmp",
    ])
    func onlyASingleFolderHintAndAKnownTemplateAreAccepted(_ raw: String) throws {
        #expect(StoreNewFileRequest(url: try #require(URL(string: raw))) == nil)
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
