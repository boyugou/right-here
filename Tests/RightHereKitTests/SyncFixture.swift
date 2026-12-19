import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

/// A config folder and a sync folder inside one throwaway directory; nothing outside it is touched.
struct SyncFixture {
    let root: URL
    let paths: RHPaths
    let remote: URL
    var local: URL { paths.configFile }
    var overlay: URL { paths.localConfigFile }
    var remoteFile: URL { remote.appendingPathComponent("config.toml") }

    init() throws {
        root = try makeTemporaryDirectory()
        let config = root.appendingPathComponent("config")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        paths = RHPaths(environment: ["RH_CONFIG_DIR": config.path], home: root.appendingPathComponent("home"))
        remote = root.appendingPathComponent("remote")
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
    }

    func cleanUp() {
        // Test files only; a test that made a folder unreadable undoes it first.
        for url in [remoteFile, remote.appendingPathComponent("config 2.toml")] {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        }
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ text: String, to file: URL) throws { try text.write(to: file, atomically: true, encoding: .utf8) }
    func read(_ file: URL) throws -> String { try String(contentsOf: file, encoding: .utf8) }
    var sync: ConfigSync { ConfigSync(paths: paths) }
    /// The digest `pull --allow-commands` takes for the copy in the folder now, as the refusal and `status` print it.
    var digest: String? { (try? sync.status())?.remoteDigest }
    /// What is in a folder, not counting the lock of the config, which a pull takes and leaves where it is (`FileLock`).
    func names(in folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0 != ".config.lock" }.sorted() }

    /// A Mac that pushed `local`, after which the folder's copy became `folder` (another Mac, or whoever can write the folder).
    static func synced(local: String, folder: String, overlay: String? = nil) throws -> SyncFixture {
        let f = try SyncFixture()
        try f.write(local, to: f.local)
        try f.sync.enable(folder: f.remote.path)
        try f.sync.push()
        try f.write(folder, to: f.remoteFile)
        if let overlay { try f.write(overlay, to: f.overlay) }
        return f
    }
}

enum SyncSample {
    static let ghostty = "[general]\nterminal = \"ghostty\"\n"
    static let terminal = "[general]\nterminal = \"terminal\"\n"
    static let vscode = "[general]\neditor = \"vscode\"\n"
    static let withCommands = """
    [general]
    terminal = "terminal"

    [[app]]
    id = "terminal"
    name = "Terminal"
    bundle_id = "com.apple.Terminal"
    role = "terminal"
    open_args = ["/usr/bin/id", "-un", "{dir}"]
    run_args = ["/bin/sh", "-c", "{command}"]
    """
}
