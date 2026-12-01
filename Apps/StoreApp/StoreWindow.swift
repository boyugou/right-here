import AppKit
import SwiftUI

/// Finder can deliver a request before SwiftUI's window becomes the app's main window.
struct StoreWindow: NSViewRepresentable {
    let report: @MainActor (NSWindow?) -> Void

    func makeNSView(context: Context) -> Probe { Probe(report: report) }
    func updateNSView(_ view: Probe, context: Context) { view.report = report }

    @MainActor final class Reference {
        weak var value: NSWindow?
    }

    final class Probe: NSView {
        var report: @MainActor (NSWindow?) -> Void

        init(report: @escaping @MainActor (NSWindow?) -> Void) {
            self.report = report
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI may still be mounting the view when AppKit attaches it.
            Task { @MainActor [weak self] in
                guard let self else { return }
                report(window)
            }
        }
    }
}
