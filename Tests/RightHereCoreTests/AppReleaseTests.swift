import Foundation
@testable import RightHereCore
import Testing

@Suite("Releases and the record of updates")
struct AppReleaseTests {
    private func release(version: String = "1.5.0", size: Int = 15_000_000, notes: String = "- New.", rest: String = ", \"macos\": \"15.0\"") throws -> AppRelease? {
        let text = try String(decoding: JSONEncoder().encode(notes), as: UTF8.self)
        return AppRelease(description: Data("{\"version\": \"\(version)\", \"notes\": \(text), \"size\": \(size)\(rest)}".utf8))
    }

    @Test func theAddressesAreMadeFromTheVersion() throws {
        let release = try #require(try release())
        #expect(release == AppRelease(version: "1.5.0", notes: "- New.", minimumSystem: AppVersion("15.0"), size: 15_000_000))
        #expect(release.imageURL.absoluteString == "https://github.com/boyugou/right-here/releases/download/v1.5.0/Right-Here-1.5.0.dmg")
        #expect(release.pageURL.absoluteString == "https://github.com/boyugou/right-here/releases/tag/v1.5.0")
        // Not GitHub's API, which refuses an address after 60 questions in an hour, whoever asked them.
        #expect(AppRelease.latestURL.absoluteString == "https://github.com/boyugou/right-here/releases/latest/download/release.json")
    }

    @Test func aReleaseThatCannotBeInstalledIsNone() throws {
        #expect(try release(size: 0) == nil)
        #expect(try release(size: AppRelease.largestImage + 1) == nil)
        #expect(AppRelease(description: Data("no".utf8)) == nil)
        #expect(AppRelease(description: Data("{\"version\": \"1.5.0\"}".utf8)) == nil)
    }

    @Test(arguments: ["1.5", "1.5.0.1", "1.5.0-beta", "1.05.0", "1..0", "../1.0", "1.5.0 ", "１.5.0", "12345.0.0", "v1.5.0", ""]) func aVersionIsThreeNumbers(text: String) throws {
        #expect(!AppRelease.isVersion(text))
        #expect(try release(version: text) == nil)
    }

    @Test func aReleaseCanLeaveOutTheOldestMacOS() throws {
        #expect(try #require(try release(rest: "")).minimumSystem == nil)
    }

    @Test func notesOfAnyLengthAreCut() throws {
        let long = try #require(try release(notes: "\n" + String(repeating: "a", count: AppRelease.longestNotes + 10)))
        #expect(long.notes.count == AppRelease.longestNotes - 1)
    }

    @Test func onlyANewerVersionThatWasNotSkippedIsOffered() {
        #expect(UpdateRecord(newest: "1.5.0").offer(to: "1.4.6") == "1.5.0")
        #expect(UpdateRecord(newest: "1.10.0").offer(to: "1.9.0") == "1.10.0")
        #expect(UpdateRecord(newest: "1.4.6").offer(to: "1.4.6") == nil)
        #expect(UpdateRecord(newest: "1.4.5").offer(to: "1.4.6") == nil)
        #expect(UpdateRecord(newest: "1.5.0", skipped: "1.5.0").offer(to: "1.4.6") == nil)
        #expect(UpdateRecord(newest: "1.5.1", skipped: "1.5.0").offer(to: "1.4.6") == "1.5.1")
        // The file is not trusted: what is no version does not reach the menu.
        #expect(UpdateRecord(newest: "9.9.9 now, click").offer(to: "1.4.6") == nil)
        #expect(UpdateRecord().offer(to: "1.4.6") == nil)
    }

    @Test func aDateThatAWrongClockWroteDoesNotStopTheChecks() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(UpdateRecord().isDue(at: now))
        #expect(UpdateRecord(nextCheck: now).isDue(at: now))
        #expect(!UpdateRecord(nextCheck: now.addingTimeInterval(60)).isDue(at: now))
        #expect(UpdateRecord(nextCheck: now.addingTimeInterval(UpdateRecord.interval + 60)).isDue(at: now))
    }

    @Test func theMenuEndsWithTheUpdateAndAnEmptyMenuStaysEmpty() {
        let line = MenuNode(kind: .action, title: "Open", icon: nil, actionID: "open.terminal", children: [])
        let nodes = UpdateMenuEntry.adding("1.5.0", to: [line], localizer: .english)
        #expect(nodes.map(\.kind) == [.action, .separator, .action])
        #expect(nodes.last?.title == "Update to Right Here 1.5.0…")
        #expect(UpdateMenuEntry.adding(nil, to: [line], localizer: .english) == [line])
        #expect(UpdateMenuEntry.adding("1.5.0", to: [], localizer: .english).isEmpty)
        // It is no action that `rh run` or a config could name.
        #expect(ActionRef(parsing: UpdateMenuEntry.id) == nil)
    }
}
