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
                .focusedSceneValue(delegate.model)
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 660, height: 540)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            RepositoryCommands()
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

/// A shortcut inside a toolbar Menu is not registered while the menu is closed.
/// Only the selection window owns this command, never Settings.
private struct RepositoryCommands: Commands {
    @FocusedValue(StoreModel.self) private var model

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Button(Localizer.system.string(.actionCopyRepositoryLink)) { model?.makeLink(.copyRepositoryLink) }
                .keyboardShortcut("l", modifiers: [.option, .command])
                .disabled(model?.canMakeLink != true)
        }
    }
}

@MainActor
final class StoreAppDelegate: NSObject, NSApplicationDelegate {
    let model = StoreModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        let folders = model.around.folders
        Task {
            do { try await Task.detached(priority: .utility) { try folders.share() }.value }
            catch { model.failure = model.l10n.describe(error) }
        }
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
