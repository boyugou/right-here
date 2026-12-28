import AppKit
import FinderSync
import Synchronization
import RightHereCore
import RightHereKit

/// Finder may return a menu item to a different extension instance. Encode the menu
/// origin and action in its tag, and resolve both again at click time.
final class StoreFinder: FIFinderSync {
    /// What is installed is asked in the background, and again when a menu finds an answer older than this.
    private static let lifetime: Duration = .seconds(30)

    private struct Installed {
        var destinations: [StoreDestination] = []
        var settings = StoreSettings()
        var asked: ContinuousClock.Instant?
    }

    private let localizer = Localizer.system
    private static let tags = Mutex(ActionTags())
    private static let installed = Mutex(Installed())
    private static let icons = IconProvider(facts: LiveSystemFacts())

    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
        Self.refresh(localizer)
    }

    override var toolbarItemName: String { Self.appName }
    override var toolbarItemToolTip: String { localizer.string(.storeIntro) }
    override var toolbarItemImage: NSImage {
        NSImage(named: "rh-toolbar") ?? NSImage(systemSymbolName: "cursorarrow", accessibilityDescription: toolbarItemName) ?? NSImage()
    }

    private static let appName = "Right Here for Finder"

    /// The app this extension is in, even when another copy of it answers to the same links.
    private static var host: URL { Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    private static func refresh(_ localizer: Localizer) {
        let settings = StoreLibrary.shared.settings()
        let isDue = installed.withLock { state in
            let isFresh = state.asked.map { $0.duration(to: .now) < lifetime } ?? false
            guard !isFresh || state.settings != settings else { return false }
            state.asked = .now
            return true
        }
        guard isDue else { return }
        Task { @MainActor in
            let found = StoreDestination.installed(settings: settings, facts: LiveSystemFacts(), localizer: localizer)
            installed.withLock {
                $0.destinations = found
                $0.settings = settings
            }
            Task.detached(priority: .utility) { icons.prewarm(found.map(\.icon)) }
        }
    }

    private func urls(for kind: FinderMenuKind) -> [URL] {
        let finder = FIFinderSyncController.default()
        let items = (finder.selectedItemURLs() ?? []).filter(\.isLocalStoreItem)
        let target = finder.targetedURL().flatMap { $0.isLocalStoreItem ? $0 : nil }
        // Keep Finder's original URLs including directory hints and the attached sandbox grants.
        switch kind {
        case .items: return items
        case .toolbar where !items.isEmpty: return items
        default: return (target ?? items.first).map { [$0] } ?? []
        }
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let kind: FinderMenuKind
        switch menuKind {
        case .contextualMenuForItems: kind = .items
        case .contextualMenuForContainer: kind = .container
        case .contextualMenuForSidebar: kind = .sidebar
        case .toolbarItemMenu: kind = .toolbar
        @unknown default: return nil
        }
        Self.refresh(localizer)
        // An app that was just hidden in the settings is gone from this menu already.
        let settings = StoreLibrary.shared.settings()
        let destinations = Self.installed.withLock { $0.destinations.filter { !settings.hidden.contains($0.id) } }
        let lines = StoreMenu.lines(for: urls(for: kind), settings: settings, destinations: destinations, productName: Self.appName, localizer: localizer)
        return lines.isEmpty ? nil : menu(lines, kind: kind)
    }

    private func menu(_ lines: [StoreMenu.Line], kind: FinderMenuKind) -> NSMenu {
        let menu = NSMenu()
        for line in lines {
            switch line {
            case .action(let id, let title, let icon):
                let item = NSMenuItem(title: title, action: #selector(runStoreAction(_:)), keyEquivalent: "")
                item.target = self
                item.tag = Self.tags.withLock { $0.tag(for: id, kind: kind) }
                item.image = Self.icons.image(for: icon)
                menu.addItem(item)
            case .submenu(let title, let icon, let lines):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.image = Self.icons.image(for: icon)
                item.submenu = self.menu(lines, kind: kind)
                menu.addItem(item)
            }
        }
        return menu
    }

    @objc private func runStoreAction(_ item: NSMenuItem) {
        guard let entry = Self.tags.withLock({ $0.resolve(item.tag) }), let action = StoreMenu.Action(id: entry.actionID) else { return }
        let urls = urls(for: entry.kind)
        guard !urls.isEmpty else { return NSSound.beep() }
        switch action {
        case .copy(let format):
            guard let text = format.text(for: urls, facts: LiveSystemFacts()) else { return NSSound.beep() }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .newFile(let template):
            guard urls.count == 1, let item = urls.first else { return NSSound.beep() }
            let folder = entry.kind == .container ? item : StoreNewFileRequest.directory(near: item)
            guard let request = StoreNewFileRequest(templateID: template, directory: folder) else { return NSSound.beep() }
            handOver([], then: .newFile(request))
        case .open(let app):
            guard let app = Self.installed.withLock({ $0.destinations.first { $0.id == app } }) else { return NSSound.beep() }
            Task { @MainActor in
                do { try await app.open(urls) } catch { NSSound.beep() }
            }
        case .ask: handOver(urls, then: .ask)
        case .window: handOver(urls, then: .selection)
        }
    }

    /// Opens the app with the items, which carries Finder's permission to read them over to it, and then with what it is to do.
    private func handOver(_ urls: [URL], then request: StoreRequest) {
        guard let link = request.url else { return NSSound.beep() }
        Task { @MainActor in
            do {
                if !urls.isEmpty { _ = try await NSWorkspace.shared.open(urls, withApplicationAt: Self.host, configuration: .init()) }
                _ = try await NSWorkspace.shared.open([link], withApplicationAt: Self.host, configuration: .init())
            } catch {
                NSSound.beep()
            }
        }
    }
}
