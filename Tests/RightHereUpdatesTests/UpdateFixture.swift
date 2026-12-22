import Foundation
import RightHereCore
import RightHereKit
@testable import RightHereUpdates
import Synchronization

/// A made-up Mac for an update: an installed app, a release and the disk image that holds it, all in a temporary folder.
final class UpdateFixture: Sendable {
    let folder: URL
    let app: URL

    init(installed: String = "1.4.6") throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("rh-update-\(UUID().uuidString)").resolvingSymlinksInPath()
        app = folder.appendingPathComponent("Applications/Right Here.app")
        try Self.makeApp(at: app, version: installed)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var lockFile: URL { folder.appendingPathComponent("install.lock") }

    static func makeApp(at app: URL, version: String, identifier: String = AppIdentity.hostBundleID, minimumSystem: String = "15.0") throws {
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let information = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "LSMinimumSystemVersion": minimumSystem]
        try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
    }

    static func version(of app: URL) -> String? {
        let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        return data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }?["CFBundleShortVersionString"] as? String
    }

    var installedVersion: String? { Self.version(of: app) }

    /// The names in the folder of the app: nothing of an update is left beside it.
    var besideTheApp: [String] { (try? FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path)) ?? [] }
}

/// Answers with one release, and "downloads" the bytes it was given.
struct FakeSource: ReleaseSource {
    var release: AppRelease?
    var image = Data("image".utf8)
    var error: UpdateError?

    func latest() async throws -> AppRelease? {
        if let error { throw error }
        return release
    }

    func download(_ release: AppRelease, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        if let error { throw error }
        progress(0.5)
        try image.write(to: file)
    }
}

/// Stands in for `hdiutil` and `diskutil`: attaching puts `contents` at the mount point.
final class FakeImages: ProcessRunner {
    private let contents: URL
    private let attachStatus: Int32
    /// A Mac on which `hdiutil` is no longer there.
    private let onlyDiskutil: Bool
    private let log = Mutex<[[String]]>([])

    init(contents: URL, attachStatus: Int32 = 0, onlyDiskutil: Bool = false) {
        self.contents = contents
        self.attachStatus = attachStatus
        self.onlyDiskutil = onlyDiskutil
    }

    var commands: [[String]] { log.withLock { $0 } }

    func run(_ step: ProcessStep, timeout: Duration?) async throws -> ProcessResult {
        if onlyDiskutil, step.executable.hasSuffix("/hdiutil") { throw CocoaError(.fileNoSuchFile) }
        log.withLock { $0.append(step.arguments) }
        let attaches = step.arguments.contains("attach")
        // `hdiutil` names the mount point last, and `diskutil image attach` before the image.
        let named = step.arguments.firstIndex(of: "--mountPoint").map { step.arguments[$0 + 1] } ?? step.arguments.last { !$0.hasPrefix("-") }
        let mount = URL(fileURLWithPath: named ?? "/nowhere")
        if attaches {
            guard attachStatus == 0 else { return ProcessResult(status: attachStatus) }
            for name in try FileManager.default.contentsOfDirectory(atPath: contents.path) {
                try FileManager.default.copyItem(at: contents.appendingPathComponent(name), to: mount.appendingPathComponent(name))
            }
        } else {
            for name in try FileManager.default.contentsOfDirectory(atPath: mount.path) { try FileManager.default.removeItem(at: mount.appendingPathComponent(name)) }
        }
        return ProcessResult(status: 0)
    }
}

/// Counts what it is asked and refuses what the test names.
final class FakeVerifier: UpdateVerifier {
    let refusesImage: Bool
    /// The checks of an app that fail, by their number from 1: the first is of the copy, the second of what is in place.
    let refusesApp: Set<Int>
    private let checked = Mutex<(images: Int, apps: [String])>((0, []))

    init(refusesImage: Bool = false, refusesApp: Set<Int> = []) {
        self.refusesImage = refusesImage
        self.refusesApp = refusesApp
    }

    var images: Int { checked.withLock { $0.images } }
    var apps: [String] { checked.withLock { $0.apps } }

    func verifyImage(_ file: URL) throws {
        checked.withLock { $0.images += 1 }
        if refusesImage { throw UpdateError.untrusted }
    }

    func verifyApp(_ bundle: URL) throws {
        let count = checked.withLock { $0.apps.append(bundle.path); return $0.apps.count }
        if refusesApp.contains(count) { throw UpdateError.untrusted }
    }
}
