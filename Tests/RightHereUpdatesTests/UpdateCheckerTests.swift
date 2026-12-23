import Foundation
import RightHereCore
import RightHereKit
@testable import RightHereUpdates
import Synchronization
import Testing

/// Counts how often it is asked.
private final class CountingSource: ReleaseSource {
    private let answers: Mutex<Int> = Mutex(0)
    let answer: FakeSource

    init(_ answer: FakeSource) { self.answer = answer }

    var asked: Int { answers.withLock { $0 } }

    func latest() async throws -> AppRelease? {
        answers.withLock { $0 += 1 }
        return try await answer.latest()
    }

    func download(_ release: AppRelease, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws {}
}

@Suite("The check for updates")
struct UpdateCheckerTests {
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent("rh-check-\(UUID().uuidString)")
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var store: UpdateRecordStore { UpdateRecordStore(paths: RHPaths(environment: [:], home: home), environment: [:]) }

    private func check(_ source: CountingSource, at time: Date, allowed: Bool?) async {
        await UpdateChecker(source: source, store: store, now: { time }).checkIfDue(allowed: allowed)
    }

    @Test(arguments: [nil, false]) func nothingIsAskedWithoutThePersonsYes(allowed: Bool?) async {
        let source = CountingSource(FakeSource(release: AppRelease(version: "1.5.0", size: 5)))
        await check(source, at: start, allowed: allowed)
        #expect(source.asked == 0)
        #expect(!FileManager.default.fileExists(atPath: home.path))
    }

    @Test func itAsksOnceADay() async {
        defer { try? FileManager.default.removeItem(at: home) }
        let source = CountingSource(FakeSource(release: AppRelease(version: "1.5.0", size: 5)))
        await check(source, at: start, allowed: true)
        await check(source, at: start.addingTimeInterval(23 * 3600), allowed: true)
        #expect(source.asked == 1)
        #expect(store.read().newest == "1.5.0")
        await check(source, at: start.addingTimeInterval(24 * 3600), allowed: true)
        #expect(source.asked == 2)
    }

    @Test func aCheckWithoutAnAnswerKeepsWhatIsKnownAndIsMadeAgainInFourHours() async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try store.update { $0.newest = "1.5.0" }
        let source = CountingSource(FakeSource(error: .unreachable))
        await check(source, at: start, allowed: true)
        #expect(store.read().newest == "1.5.0")
        await check(source, at: start.addingTimeInterval(3 * 3600), allowed: true)
        #expect(source.asked == 1)
        await check(source, at: start.addingTimeInterval(4 * 3600), allowed: true)
        #expect(source.asked == 2)
    }

    @Test func severalClicksAtOnceMakeOneRequest() async {
        defer { try? FileManager.default.removeItem(at: home) }
        let source = CountingSource(FakeSource(release: AppRelease(version: "1.5.0", size: 5)))
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<12 { group.addTask { await check(source, at: start, allowed: true) } }
        }
        #expect(source.asked == 1)
    }

    @Test func aReleaseThatWasTakenBackIsNoLongerOffered() async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try store.update { $0.newest = "1.5.0" }
        _ = try await UpdateChecker(source: FakeSource(release: nil), store: store).check()
        #expect(store.read().newest == nil)
    }

    @Test func rhUnderTestNeverAsksGitHub() async {
        await #expect(throws: UpdateError.unreachable) { try await GitHubReleases(environment: ["RH_NO_UI": "1"]).latest() }
        await #expect(throws: UpdateError.unreachable) {
            try await GitHubReleases(environment: ["RH_NO_UI": "1"]).download(AppRelease(version: "1.5.0", size: 5), to: home) { _ in }
        }
    }

    @Test func aRedirectLeadsOnlyToGitHubOverHTTPS() {
        func allows(_ text: String) -> Bool { RedirectGuard.allows(URL(string: text)) }
        #expect(allows("https://release-assets.githubusercontent.com/x"))
        #expect(allows("https://github.com/x"))
        #expect(!allows("http://github.com/x"))
        #expect(!allows("https://api.github.com/x"))
        #expect(!allows("https://github.com.example.org/x"))
        #expect(!allows("https://examplegithubusercontent.com/x"))
        #expect(!allows("file:///etc/passwd"))
    }
}
