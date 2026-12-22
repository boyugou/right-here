import Foundation
import RightHereCore
import Synchronization

/// Where releases come from; the tests have one of their own.
public protocol ReleaseSource: Sendable {
    /// The newest release, or `nil` when the newest is none that can be installed.
    func latest() async throws -> AppRelease?
    /// Writes the disk image of `release` to `file`.
    func download(_ release: AppRelease, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws
}

/// The releases of the public repository on GitHub, over HTTPS. A request carries no account, no cookie, no identifier and not the version that asks.
public struct GitHubReleases: ReleaseSource {
    static let answerLimit = 1 << 20

    private let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
    }

    public func latest() async throws -> AppRelease? {
        try refuseUnderTest()
        var request = URLRequest(url: AppRelease.latestURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let session = Self.session(resourceTimeout: 20)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: RedirectGuard())
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unreachable }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                guard data.count <= Self.answerLimit else { throw UpdateError.unreachable }
            }
            return AppRelease(gitHubAnswer: data)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw UpdateError.unreachable
        }
    }

    public func download(_ release: AppRelease, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try refuseUnderTest()
        let session = Self.session(resourceTimeout: 30 * 60)
        defer { session.finishTasksAndInvalidate() }
        let watcher = DownloadWatcher(size: Int64(release.size), progress: progress)
        do {
            let (temporary, response) = try await session.download(for: URLRequest(url: release.imageURL), delegate: watcher)
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unreachable }
            try FileManager.default.moveItem(at: temporary, to: file)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as UpdateError {
            throw error
        } catch {
            throw watcher.grewTooLarge ? UpdateError.incomplete : UpdateError.unreachable
        }
    }

    /// A test never asks GitHub: `rh` under test has `RH_NO_UI`.
    private func refuseUnderTest() throws {
        guard environment["RH_NO_UI"] == nil else { throw UpdateError.unreachable }
    }

    private static func session(resourceTimeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        // Without one of its own, the system sends the name and the build number of the app and the version of macOS.
        configuration.httpAdditionalHeaders = ["User-Agent": "Right-Here"]
        return URLSession(configuration: configuration)
    }
}

/// Follows a redirect only over HTTPS and only to a host of GitHub: a release's file is served from another host than its address names.
class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static func allows(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return host == "github.com" || host == "api.github.com" || host.hasSuffix(".githubusercontent.com")
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        Self.allows(request.url) ? request : nil
    }
}

/// Says how far a download is, and stops one that is larger than it said.
private final class DownloadWatcher: RedirectGuard, @unchecked Sendable {
    private let size: Int64
    private let progress: @Sendable (Double) -> Void
    private let state = Mutex<(observation: NSKeyValueObservation?, tooLarge: Bool)>((nil, false))

    init(size: Int64, progress: @escaping @Sendable (Double) -> Void) {
        self.size = size
        self.progress = progress
    }

    var grewTooLarge: Bool { state.withLock { $0.tooLarge } }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let observation = task.observe(\.countOfBytesReceived) { [weak self] task, _ in
            guard let self else { return }
            let received = task.countOfBytesReceived
            if received > size {
                state.withLock { $0.tooLarge = true }
                task.cancel()
            } else {
                progress(Double(received) / Double(size))
            }
        }
        state.withLock { $0.observation = observation }
    }
}
