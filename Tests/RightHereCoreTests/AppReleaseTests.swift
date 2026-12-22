import Foundation
@testable import RightHereCore
import Testing

@Suite("Releases and the record of updates")
struct AppReleaseTests {
    private func answer(tag: String = "v1.5.0", asset: String = "Right-Here-1.5.0.dmg", size: Int = 15_000_000, extra: String = "", body: String = "- New.") throws -> AppRelease? {
        let text = try String(decoding: JSONEncoder().encode(body), as: UTF8.self)
        return AppRelease(gitHubAnswer: Data("""
        {"tag_name": "\(tag)", "body": \(text)\(extra), "assets": [
          {"name": "Right-Here.dmg", "size": 1, "browser_download_url": "https://example.org/a"},
          {"name": "\(asset)", "size": \(size), "browser_download_url": "https://example.org/b"}]}
        """.utf8))
    }

    @Test func theAddressesAreMadeFromTheVersionAndNotTakenFromTheAnswer() throws {
        let release = try #require(try answer())
        #expect(release.version == "1.5.0")
        #expect(release.size == 15_000_000)
        #expect(release.imageURL.absoluteString == "https://github.com/boyugou/right-here/releases/download/v1.5.0/Right-Here-1.5.0.dmg")
        #expect(release.pageURL.absoluteString == "https://github.com/boyugou/right-here/releases/tag/v1.5.0")
    }

    @Test func aReleaseThatCannotBeInstalledIsNone() throws {
        #expect(try answer(extra: ", \"draft\": true") == nil)
        #expect(try answer(extra: ", \"prerelease\": true") == nil)
        #expect(try answer(tag: "1.5.0") == nil)
        #expect(try answer(asset: "Right-Here-1.4.6.dmg") == nil)
        #expect(try answer(size: 0) == nil)
        #expect(try answer(size: AppRelease.largestImage + 1) == nil)
        #expect(AppRelease(gitHubAnswer: Data("no".utf8)) == nil)
    }

    @Test(arguments: ["1.5", "1.5.0.1", "1.5.0-beta", "1.05.0", "1..0", "../1.0", "1.5.0 ", "１.5.0", "12345.0.0", ""]) func aVersionIsThreeNumbers(text: String) throws {
        #expect(!AppRelease.isVersion(text))
        #expect(try answer(tag: "v" + text, asset: "Right-Here-\(text).dmg") == nil)
    }

    @Test func theNotesEndWhereTheLinesOnHowToUpdateBegin() throws {
        let release = try #require(try answer(body: "- One.\r\n- Two.\r\n\r\n<!-- right-here macos=15.0 -->\r\nTo update, quit Right Here."))
        #expect(release.notes == "- One.\n- Two.")
        #expect(release.minimumSystem == AppVersion("15.0"))
        let plain = try #require(try answer(body: "- One."))
        #expect(plain.notes == "- One.")
        #expect(plain.minimumSystem == nil)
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
