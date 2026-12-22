import Foundation
import RightHereCore
import RightHereKit

/// Asks whether there is a newer version, and remembers the answer for the Finder menu and the window.
public struct UpdateChecker: Sendable {
    private let source: any ReleaseSource
    private let store: UpdateRecordStore
    private let now: @Sendable () -> Date

    public init(source: any ReleaseSource = GitHubReleases(), store: UpdateRecordStore, now: @escaping @Sendable () -> Date = { Date() }) {
        self.source = source
        self.store = store
        self.now = now
    }

    /// The daily check, only when the person allowed it (`updates.check`). It says nothing: a Mac without a connection asks again in some hours.
    public func checkIfDue(allowed: Bool?) async {
        guard allowed == true, store.claimCheck(at: now()) else { return }
        _ = try? await check()
    }

    /// Asks now, because the person said so. The release is the newest there is, whether or not it is newer than this one.
    public func check() async throws -> AppRelease? {
        let release = try await source.latest()
        let time = now()
        // A record that cannot be written costs the menu its line and the person nothing else.
        try? store.update { record in
            record.nextCheck = time.addingTimeInterval(UpdateRecord.interval)
            record.newest = release?.version
        }
        return release
    }
}
