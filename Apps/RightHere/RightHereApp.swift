import AppKit
import RightHereCore
import RightHereKit
import SwiftUI

/// The window is only for setup and status; the Finder extension runs without the app. Closing the
/// window therefore quits it, so nothing stays resident.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The text of the Config page has changes that are not saved: closing the window quits the app, and they would be gone.
    var hasUnsavedText = false
    /// The window's model, for an update that is being put in place when the app quits.
    weak var model: SetupModel?
    /// The language of the window, for the question asked when it quits.
    var localizer = Localizer.system

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// What was typed in a field is written first, as it is when the field is left (`UnsavedFields`).
    ///
    /// The launch test restarts the Finder extension by switching it off and on again, a second apart. Quitting between the two leaves Finder without its menu, so
    /// the app waits for that second (the command line guards it with `InterruptGuard`).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if hasUnsavedText {
            let l10n = localizer
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = l10n.string(.appQuitUnsavedTitle)
            alert.informativeText = l10n.string(.appQuitUnsavedMessage)
            // The first button is the default one: keeping the text is what a Return does.
            alert.addButton(withTitle: l10n.string(.appCancel))
            alert.addButton(withTitle: l10n.string(.appQuitAnyway)).hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        let fields = model?.unsavedFields
        guard mustFinish || fields?.isEmpty == false else { return .terminateNow }
        Task { @MainActor in
            // A change that was refused, or that would let an agent start without asking, is said in the window: the person sees it and decides. With the window closed there is nobody to ask.
            if await fields?.finish() == false, sender.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
                return sender.reply(toApplicationShouldTerminate: false)
            }
            // The two `pluginkit` calls are stopped after 30 seconds each, so this ends; the limit is for a bug that would keep the app from ever quitting.
            for _ in 0..<700 {
                guard mustFinish else { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// What must not be left half done: the extension that is switched off for a second, and a new version that is being copied and put in place.
    private var mustFinish: Bool {
        if ProbeActivity.shared.isSwitching { return true }
        guard let updates = model?.updates, case .installing = updates.state else { return false }
        return !updates.opensAgain
    }

    /// The new version took this one's place: it opens as this process ends.
    func applicationWillTerminate(_ notification: Notification) {
        guard let updates = model?.updates, updates.opensAgain else { return }
        let step = UpdateModel.reopening(Bundle.main.bundleURL, from: updates.running)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: step.executable)
        process.arguments = step.arguments
        guard (try? process.run()) != nil else { return }
        process.waitUntilExit()
    }
}

@main
struct RightHereApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = SetupModel()

    var body: some Scene {
        Window(AppIdentity.productName, id: "main") {
            SetupView(model: model)
                .onAppear { delegate.model = model }
                .onChange(of: model.textHasChanges, initial: true) { _, unsaved in delegate.hasUnsavedText = unsaved }
                .onChange(of: model.localizer, initial: true) { _, localizer in delegate.localizer = localizer }
        }
        // The sidebar runs to the top of the window, with the window's buttons in its corner; there is no bar with the app's name above it.
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 860, height: 580)
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(model.localizer.string(.updateCheckNow)) { Task { await model.checkForUpdates() } }
                    .disabled(model.updates.isBusy || model.updates.opensAgain)
            }
            // The settings are the window itself; what ⌘, opens is the file they are kept in.
            CommandGroup(replacing: .appSettings) {
                Button(model.localizer.string(.appOpenConfig)) { Task { await model.openConfig() } }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(!model.configIsThere || model.isWorking)
                Button(model.localizer.string(.appInstallOrRepair)) { Task { await model.repair() } }
                    .disabled(!model.configIsThere || model.isWorking || !model.canSetUp)
            }
            CommandGroup(after: .toolbar) {
                Button(model.localizer.string(.appRefresh)) { Task { await model.refresh() } }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.isRefreshing)
            }
            CommandGroup(after: .textEditing) {
                Button(model.localizer.string(.appFindFolders)) { model.findFolders() }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(!model.canFindFolders)
            }
            // The Help menu had only macOS's search: the guide on the website, in the window's language.
            CommandGroup(replacing: .help) {
                Button(model.localizer.render(.appHelpMenu(AppIdentity.productName))) {
                    NSWorkspace.shared.open(AppIdentity.guideURL(language: model.localizer.resolvedLanguage))
                }
            }
        }
    }
}
