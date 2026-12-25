import Foundation
import Testing
@testable import AppModel

/// What ⌘Q does with a field that was typed in and not left. The field itself is SwiftUI's; `script/desktop_check.sh` types in one in the real window.
@Suite("What was typed when the app is asked to quit")
@MainActor
struct UnsavedFieldsTests {
    @Test func aFieldsChangeIsMadeOnceAndTheAppMayQuit() async {
        let fields = UnsavedFields()
        #expect(fields.isEmpty)
        var made = 0
        fields.hold(UUID()) { made += 1; return true }
        #expect(!fields.isEmpty)
        #expect(await fields.finish())
        #expect(made == 1 && fields.isEmpty)
    }

    @Test func aFieldThatWasLeftOrGivenUpAsksForNothing() async {
        let fields = UnsavedFields()
        let id = UUID()
        var made = 0
        fields.hold(id) { made += 1; return true }
        fields.release(id)
        #expect(fields.isEmpty)
        #expect(await fields.finish())
        #expect(made == 0)
    }

    /// The window says why a change was refused, so it has to stay. A person who wants to quit all the same must be able to.
    @Test func aRefusedChangeStopsTheFirstQuitAndNotTheNext() async {
        let fields = UnsavedFields()
        let refused = UUID()
        var others = 0
        fields.hold(refused) { false }
        fields.hold(UUID()) { others += 1; return true }
        #expect(await fields.finish() == false)
        #expect(others == 1, "the other field's change is made whatever becomes of this one")
        #expect(await fields.finish())
        // Typed in again later, it is a new change.
        fields.release(refused)
        fields.hold(refused) { false }
        #expect(await fields.finish() == false)
    }

    @Test func aChangeOfAPageThatWentAwayIsWaitedFor() async {
        let fields = UnsavedFields()
        var written = false
        fields.leave {
            try? await Task.sleep(for: .milliseconds(60))
            written = true
        }
        #expect(!fields.isEmpty)
        #expect(await fields.finish())
        #expect(written && fields.isEmpty)
    }

    /// The Mac sleeps, or the app is busy, for longer than the whole wait: the change still gets its turn.
    @Test func aPauseLongerThanTheWaitDoesNotCostTheChange() async {
        func pause() { Thread.sleep(forTimeInterval: 1.2) }
        let fields = UnsavedFields()
        var written = false
        fields.leave {
            try? await Task.sleep(for: .milliseconds(60))
            written = true
        }
        fields.leave { pause() }
        #expect(await fields.finish(waits: 50))
        #expect(written && fields.isEmpty)
    }

    @Test func aWriteThatNeverEndsDoesNotKeepTheAppOpen() async {
        let fields = UnsavedFields()
        fields.leave { try? await Task.sleep(for: .seconds(600)) }
        #expect(await fields.finish(waits: 3))
        #expect(!fields.isEmpty, "the app may quit while the write still runs")
    }
}
