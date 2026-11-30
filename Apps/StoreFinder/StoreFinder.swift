import AppKit
import FinderSync
import Synchronization
import RightHereCore
import RightHereKit

/// Finder may return a menu item to a different extension instance. Encode the menu
/// origin and action in its tag, and resolve both again at click time.
final class StoreFinder: FIFinderSync {
    private let localizer = Localizer.system
    private static let tags = Mutex(ActionTags())
    private static let destinations = Mutex<[StoreDestination]>([])

    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
        Task { @MainActor in
            let apps = StoreDestination.installed()
            Self.destinations.withLock { $0 = apps }
        }
    }

    override var toolbarItemName: String { "Right Here for Finder" }
    override var toolbarItemToolTip: String { localizer.string(.storeIntro) }
    override var toolbarItemImage: NSImage {
        NSImage(named: "rh-toolbar") ?? NSImage(systemSymbolName: "cursorarrow", accessibilityDescription: toolbarItemName) ?? NSImage()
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
        let urls = urls(for: kind)
        guard !urls.isEmpty else { return nil }
        let menu = NSMenu()
        func item(_ title: String, symbol: String, id: String) -> NSMenuItem {
            let result = NSMenuItem(title: title, action: #selector(runStoreAction(_:)), keyEquivalent: "")
            result.target = self
            result.tag = Self.tags.withLock { $0.tag(for: id, kind: kind) }
            result.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return result
        }
        let copy = NSMenuItem(title: localizer.string(.groupCopyPath), action: nil, keyEquivalent: "")
        copy.image = NSImage(systemSymbolName: "document.on.document", accessibilityDescription: nil)
        let formats = NSMenu()
        for format in StorePathFormat.allCases {
            formats.addItem(item(format.title(in: localizer), symbol: "textformat", id: format.rawValue))
        }
        copy.submenu = formats
        menu.addItem(copy)
        if urls.count == 1 {
            let create = NSMenuItem(title: localizer.string(.groupNewFile), action: nil, keyEquivalent: "")
            create.image = NSImage(systemSymbolName: "document.badge.plus", accessibilityDescription: nil)
            let templates = NSMenu()
            for template in NewFileTemplate.builtIn {
                templates.addItem(item(template.localizedTitle(localizer), symbol: "document", id: "new-file." + template.id))
            }
            create.submenu = templates
            menu.addItem(create)
        }
        let available = Self.destinations.withLock { $0.filter { $0.accepts(urls) } }
        if !available.isEmpty {
            let open = NSMenuItem(title: localizer.string(.groupOpenWith), action: nil, keyEquivalent: "")
            open.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil)
            let apps = NSMenu()
            for app in available {
                apps.addItem(item(app.title, symbol: app.symbol, id: app.id))
            }
            open.submenu = apps
            menu.addItem(open)
        }
        return menu
    }

    @objc private func runStoreAction(_ item: NSMenuItem) {
        guard let entry = Self.tags.withLock({ $0.resolve(item.tag) }) else { return }
        let urls = urls(for: entry.kind)
        if let format = StorePathFormat(rawValue: entry.actionID) {
            guard let text = format.text(for: urls) else { NSSound.beep(); return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        } else if let template = NewFileTemplate.builtIn.first(where: { entry.actionID == "new-file." + $0.id }) {
            guard urls.count == 1, let item = urls.first else { NSSound.beep(); return }
            let folder = entry.kind == .container ? item : StoreNewFileRequest.directory(near: item)
            guard let link = StoreNewFileRequest(templateID: template.id, directory: folder)?.url else { NSSound.beep(); return }
            // Address the host containing this extension, even when another copy handles the same URL scheme.
            let host = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            Task { @MainActor in
                do { _ = try await NSWorkspace.shared.open([link], withApplicationAt: host, configuration: .init()) }
                catch { NSSound.beep() }
            }
        } else {
            Task { @MainActor in
                guard let app = Self.destinations.withLock({ $0.first { $0.id == entry.actionID } }) else { NSSound.beep(); return }
                do { try await app.open(urls) } catch { NSSound.beep() }
            }
        }
    }
}
