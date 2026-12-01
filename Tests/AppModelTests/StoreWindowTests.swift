import AppKit
import SwiftUI
import Testing
@testable import AppModel

@MainActor
struct StoreWindowTests {
    @Test func aWindowIsAvailableToAnchorAPanelBeforeTheWindowBecomesMain() async throws {
        _ = NSApplication.shared
        let reference = StoreWindow.Reference()
        let host = NSHostingView(rootView: Color.clear.background {
            StoreWindow { reference.value = $0 }
        })
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 340),
            styleMask: .titled,
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(3)
        while reference.value == nil && clock.now < deadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(reference.value === window)
        #expect(!window.isMainWindow)
        #expect(!window.isVisible)
    }
}
