import Foundation
import RightHereCore
import RightHereKit

/// Puts a release in the place of the installed app.
///
/// The image is downloaded beside the app's volume and its signature is checked before it is opened. The app is copied out of it, and that copy is what is checked and
/// what is put in place, in one step: whoever opens the app finds the old one or the new one. A failure before that step leaves the installed app untouched, and one after
/// it puts the old one back.
public struct UpdateInstaller: Sendable {
    public enum Phase: Sendable, Equatable {
        case downloading(Double)
        case installing
    }

    private let app: URL
    private let source: any ReleaseSource
    private let verifier: (any UpdateVerifier)?
    private let runner: any ProcessRunner
    private let lockFile: URL
    private let system: AppVersion?
    private let environment: [String: String]

    /// - Parameters:
    ///   - app: The bundle to replace: the one that is running, or the one the running `rh` is in.
    ///   - verifier: `nil` for a build that has no developer to compare with, which then installs nothing.
    public init(app: URL, source: any ReleaseSource = GitHubReleases(), verifier: (any UpdateVerifier)? = DeveloperSignature.ofThisProcess(),
                runner: any ProcessRunner = LiveProcessRunner(), lockFile: URL, system: AppVersion? = nil, environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.app = app.standardizedFileURL
        self.source = source
        self.verifier = verifier
        self.runner = runner
        self.lockFile = lockFile
        let current = ProcessInfo.processInfo.operatingSystemVersion
        self.system = system ?? AppVersion("\(current.majorVersion).\(current.minorVersion).\(current.patchVersion)")
        self.environment = environment
    }

    /// Whether this app can be replaced where it is: signed by a developer, not in a disk image or in the temporary copy macOS makes of a download, in a folder the
    /// person may change.
    public var canInstall: Bool {
        verifier != nil && app.pathExtension == "app"
            && InstallError.problem(runningFrom: app.appendingPathComponent("Contents/Helpers/\(AppIdentity.cliName)").path) == nil
            && FileManager.default.isWritableFile(atPath: app.path) && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Whether `release` runs on this Mac.
    public func supports(_ release: AppRelease) throws {
        guard let minimum = release.minimumSystem, let system, system < minimum else { return }
        throw UpdateError.needsSystem(version: release.version, system: minimum.description)
    }

    /// - Parameter running: The version that is replaced: an older or the same one is not installed.
    public func install(_ release: AppRelease, over running: String = AppIdentity.version, progress: @escaping @Sendable (Phase) -> Void = { _ in }) async throws {
        // A test that forgot its made-up app would replace the person's own.
        try RealHomeGuard.checkSystemWide(environment: environment)
        guard canInstall, let verifier else { throw UpdateError.notReplaceable }
        guard AppRelease.isNewer(release.version, than: running) else { throw UpdateError.untrusted }
        try supports(release)
        let lock: FileLock
        do { lock = try await FileLock.acquire(lockFile, timeout: .zero) } catch { throw UpdateError.busy }
        defer { lock.release() }

        guard let work = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw UpdateError.notReplaceable }
        let image = work.appendingPathComponent("update.dmg")
        let mount = work.appendingPathComponent("image")
        let staged = work.appendingPathComponent(app.lastPathComponent)
        defer { Self.remove(work, unlessMounted: mount) }

        progress(.downloading(0))
        try await source.download(release, to: image) { progress(.downloading(min(max($0, 0), 1))) }
        progress(.installing)
        let size = (try? FileManager.default.attributesOfItem(atPath: image.path))?[.size] as? Int
        guard size == release.size else { throw UpdateError.incomplete }
        try verifier.verifyImage(image)
        try await copyApp(from: image, mountedAt: mount, to: staged)
        try check(staged, is: release, with: verifier)
        try Task.checkCancellation()
        try exchange(staged, with: verifier)
    }

    // MARK: Steps

    private func copyApp(from image: URL, mountedAt mount: URL, to staged: URL) async throws {
        do {
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: false)
            let opened = DiskImage(file: image, mount: mount, runner: runner)
            guard await opened.attach() else { throw UpdateError.incomplete }
            let copied = Result { try FileManager.default.copyItem(at: mount.appendingPathComponent(AppIdentity.productName + ".app"), to: staged) }
            await opened.detach()
            try copied.get()
        } catch let error as UpdateError {
            throw error
        } catch {
            throw UpdateError.notReplaceable
        }
    }

    /// The app that was copied is Right Here of the version that was offered, signed as the running one is.
    private func check(_ staged: URL, is release: AppRelease, with verifier: any UpdateVerifier) throws {
        // A link would be checked at the place it leads to and put in place as a link.
        guard (try? staged.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false else { throw UpdateError.untrusted }
        try verifier.verifyApp(staged)
        let plist = staged.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist), let information = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              information["CFBundleIdentifier"] as? String == AppIdentity.hostBundleID,
              information["CFBundleShortVersionString"] as? String == release.version else { throw UpdateError.untrusted }
        if let minimum = (information["LSMinimumSystemVersion"] as? String).flatMap({ AppVersion($0) }), let system, system < minimum {
            throw UpdateError.needsSystem(version: release.version, system: minimum.description)
        }
    }

    /// Exchanges the two bundles in one step (`RENAME_SWAP`), then looks at what is in place now.
    private func exchange(_ staged: URL, with verifier: any UpdateVerifier) throws {
        guard Self.swap(staged, app) else { throw UpdateError.notReplaceable }
        do {
            try verifier.verifyApp(app)
        } catch {
            _ = Self.swap(staged, app)
            throw error
        }
    }

    private static func swap(_ one: URL, _ other: URL) -> Bool {
        renamex_np(one.path, other.path, UInt32(RENAME_SWAP)) == 0
    }

    /// Never deletes through a volume that is still there. What is left behind is in the system's folder for temporary items.
    private static func remove(_ work: URL, unlessMounted mount: URL) {
        func device(_ url: URL) -> dev_t? {
            var status = stat()
            return stat(url.path, &status) == 0 ? status.st_dev : nil
        }
        if let mounted = device(mount), mounted != device(work) { return }
        try? FileManager.default.removeItem(at: work)
    }
}
