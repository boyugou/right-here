import AppKit
import RightHereCore
import RightHereKit
import SwiftUI
import Testing
@testable import AppModel

@MainActor
struct StorePathPreviewTests {
    private final class ButtonPosition {
        var frame = CGRect.null
    }

    private struct MeasureButton: ButtonStyle {
        let position: ButtonPosition

        func makeBody(configuration: Configuration) -> some View {
            configuration.label.onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named("preview"))
            } action: { frame in
                position.frame = frame
            }
        }
    }

    @Test func theCopyButtonStaysInReachWhenReadingTheEndOfALongSelection() async throws {
        _ = NSApplication.shared
        let position = ButtonPosition()
        let urls = (0..<300).map { URL(filePath: "/Example/Notes-\($0).md", directoryHint: .notDirectory) }
        let preview = StorePathPreview(text: StorePathFormat.markdown.text(for: urls, facts: LiveSystemFacts()), refusal: nil, format: .constant(.markdown), copied: false,
                                       localizer: .english, copy: {}) {
            Text(verbatim: "Selection").frame(height: 90)
        }
        .buttonStyle(MeasureButton(position: position))
        .coordinateSpace(name: "preview")

        let host = NSHostingView(rootView: preview)
        let rect = CGRect(x: 0, y: 0, width: 500, height: 340)
        // AppKit lays out the scroll document in a window. The fixture never orders it on screen.
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        let clock = ContinuousClock()
        let firstDeadline = clock.now + .seconds(3)
        while position.frame.isNull && clock.now < firstDeadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(15))
        }
        try #require(!position.frame.isNull)
        let initial = position.frame
        let scroll = try #require(scrollView(in: host))
        let document = try #require(scroll.documentView)
        try #require(document.bounds.height > 3 * rect.height)

        let deadline = clock.now + .seconds(3)
        repeat {
            let end = document.isFlipped ? document.bounds.maxY - scroll.contentView.bounds.height : document.bounds.minY
            scroll.contentView.scroll(to: NSPoint(x: 0, y: end))
            scroll.reflectScrolledClipView(scroll.contentView)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(15))
        } while position.frame == initial && clock.now < deadline

        #expect(position.frame.maxY < initial.minY)
        #expect(rect.contains(position.frame))
        #expect(!window.isVisible)
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap(scrollView(in:)).first
    }
}
