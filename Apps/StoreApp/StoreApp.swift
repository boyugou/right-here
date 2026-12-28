import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

@main
struct StoreApp: App {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? AppIdentity.productName

    @NSApplicationDelegateAdaptor private var delegate: StoreAppDelegate

    var body: some Scene {
        Window(Self.displayName, id: "main") {
            StoreWorkspace(model: delegate.model)
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 660, height: 540)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .help) {
                Button(Localizer.system.string(.storePrivacyPolicy)) {
                    var url = URLComponents(string: "https://boyugou.github.io/right-here/privacy.html")
                    url?.queryItems = [URLQueryItem(name: "lang", value: Localizer.system.resolvedLanguage)]
                    url?.fragment = "p-store"
                    if let policy = url?.url { NSWorkspace.shared.open(policy) }
                }
            }
        }
        Settings { StoreSettingsView(model: delegate.model) }
    }
}

@MainActor
final class StoreAppDelegate: NSObject, NSApplicationDelegate {
    let model = StoreModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        let folders = model.around.folders
        Task.detached { folders.share() }
    }

    /// The person may come back from System Settings, where the Finder extension is switched on.
    func applicationDidBecomeActive(_ notification: Notification) {
        model.refresh()
    }

    /// The service "Right Here for Finder…". macOS hands over the selected items with the permission to read them, in iCloud Drive too, where Finder asks no
    /// extension for a menu.
    @objc func showSelection(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let items = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard model.select(items, holding: []), let link = StoreRequest.window.url else { return }
        // SwiftUI opens the window for a link when the person has closed it.
        NSWorkspace.shared.open([link], withApplicationAt: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
    }
}
