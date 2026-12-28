import Foundation

func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("rh-model-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// A repository with the file `a.md` in a commit that its remote `https://github.com/ann/site` has too. git reads no settings of the account.
func makePushedRepository(at folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("Text".utf8).write(to: folder.appending(path: "a.md"))
    for arguments in [["init", "-q", "-b", "main"], ["add", "a.md"], ["-c", "user.name=Test", "-c", "user.email=test", "commit", "-q", "-m", "One"],
                      ["remote", "add", "origin", "https://github.com/ann/site.git"], ["update-ref", "refs/remotes/origin/main", "HEAD"]] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", folder.path] + arguments
        process.environment = ["HOME": folder.path, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0"]
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
    }
}
