import AppKit
import RightHereCore
import SwiftUI

@main
struct StoreApp: App {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? AppIdentity.productName

    var body: some Scene {
        Window(Self.displayName, id: "main") {
            StoreWorkspace()
                .handlesExternalEvents(preferring: [StoreNewFileRequest.scheme], allowing: [])
        }
        .defaultSize(width: 640, height: 475)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
        .windowToolbarStyle(.unifiedCompact)
    }
}
