import Foundation

/// One terminal, editor or other app of the "Open With" page of the window: every one that is installed, and every one the config adds.
public struct OpenWithRowState: Sendable, Equatable, Identifiable {
    /// Where the Finder menu has the app.
    public enum Place: Sendable, Equatable {
        /// A line of the submenu.
        case submenu
        /// Left out of the submenu by `open_with.hidden`.
        case hidden
        /// On a line of its own, as the default terminal or editor or named by its id, so the submenu does not repeat it.
        case ownLine
        /// The config adds it, and it is not installed on this Mac.
        case notInstalled
    }

    public var id: String
    public var name: String
    public var role: AppDescriptor.Role
    public var icon: Icon?
    public var place: Place
    /// The config adds it, so it has a page of its own to edit.
    public var isOwn: Bool

    public init(id: String, name: String, role: AppDescriptor.Role, icon: Icon?, place: Place, isOwn: Bool) {
        self.id = id
        self.name = name
        self.role = role
        self.icon = icon
        self.place = place
        self.isOwn = isOwn
    }
}

/// The "Open With" submenu as something to edit.
public struct OpenWithState: Sendable, Equatable {
    /// The apps in the order of the submenu: the terminals, then the others.
    public var rows: [OpenWithRowState]
    /// The ids `open_with.hidden` names, and whether the config writes that list at all.
    public var hidden: [String]
    public var writesHidden: Bool

    public init(rows: [OpenWithRowState] = [], hidden: [String] = [], writesHidden: Bool = false) {
        self.rows = rows
        self.hidden = hidden
        self.writesHidden = writesHidden
    }

    public func row(id: String) -> OpenWithRowState? { rows.first { $0.id == id } }
}

public enum OpenWithOptions {
    public static let hiddenKey = "open_with.hidden"

    /// The apps of `config` as the "Open With" page lists them, found by the code that makes the menu.
    public static func state(config: Config, facts: any SystemFacts, localizer: Localizer) -> OpenWithState {
        let own = Set(config.apps.map(\.id))
        let rows = MenuBuilder(config: config, facts: facts, localizer: localizer).openWithApps().compactMap { found -> OpenWithRowState? in
            guard found.installed || own.contains(found.app.id) else { return nil }
            let place: OpenWithRowState.Place = !found.installed ? .notInstalled : found.onOwnLine ? .ownLine : config.openWith.hidden.contains(found.app.id) ? .hidden : .submenu
            return OpenWithRowState(id: found.app.id, name: found.app.name, role: found.app.role, icon: found.icon, place: place, isOwn: own.contains(found.app.id))
        }
        return OpenWithState(rows: rows, hidden: config.openWith.hidden, writesHidden: config.openWith.writesHidden)
    }

    /// Whether the submenu offers an app: its id taken out of `open_with.hidden`, or added. The list as the window showed it is expected, so that a change made meanwhile is refused.
    public static func operations(settingShown shown: Bool, of row: OpenWithRowState, in state: OpenWithState) -> [ConfigOperation] {
        let expected: ConfigOperation = .expect(state.writesHidden ? state.hidden : nil, in: hiddenKey)
        switch (shown, row.place) {
        case (true, .hidden):
            // Every time the list names it, the last first so that the places of the others stay: one left behind keeps it hidden.
            let places = state.hidden.indices.filter { state.hidden[$0] == row.id }.reversed()
            return places.isEmpty ? [] : [expected] + places.map { .remove(at: $0 + 1, from: hiddenKey) }
        case (false, .submenu):
            return [expected, .insert(row.id, into: hiddenKey)]
        default:
            return []
        }
    }
}
