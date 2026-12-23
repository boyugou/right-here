import SwiftUI

/// The small spinner of something under way. The preview draws one of its own: ImageRenderer draws a `ProgressView` as a "prohibited"
/// sign, which the pictures of the window (the website's among them) would show. The stand-in has the small spinner's measures on macOS 27.2
/// (`preview_setup.sh --real-controls`): 16 points across, twelve thin spokes.
struct Spinner: View {
    var body: some View {
        #if STANDINS
        ZStack {
            ForEach(0..<12) { index in
                Capsule()
                    .fill(Color.secondary.opacity(0.2 + 0.8 * Double(index) / 11))
                    .frame(width: 1.4, height: 4)
                    .offset(y: -5.5)
                    .rotationEffect(.degrees(Double(index) * 30))
            }
        }
        .frame(width: 16, height: 16)
        #else
        ProgressView()
            .controlSize(.small)
        #endif
    }
}
