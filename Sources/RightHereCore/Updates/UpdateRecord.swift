import Foundation

/// What Right Here remembers of the search for updates, in `update.json` beside the config: `rh` writes it, and the Finder extension, which has no network, reads it.
///
/// It is not trusted. It holds a version number and no address, and an installation asks GitHub again.
public struct UpdateRecord: Sendable, Equatable, Codable {
    /// When the next check is due; none was made yet when it is `nil`.
    public var nextCheck: Date?
    /// The newest version at the last check that got an answer.
    public var newest: String?
    /// The version the person does not want to be offered.
    public var skipped: String?

    public init(nextCheck: Date? = nil, newest: String? = nil, skipped: String? = nil) {
        self.nextCheck = nextCheck
        self.newest = newest
        self.skipped = skipped
    }

    public static let interval: TimeInterval = 24 * 60 * 60
    /// After a check that got no answer.
    public static let retry: TimeInterval = 4 * 60 * 60

    /// Whether a check is due. A date further away than the interval was written by a clock that was wrong.
    public func isDue(at now: Date) -> Bool {
        guard let nextCheck else { return true }
        return nextCheck <= now || nextCheck > now.addingTimeInterval(Self.interval)
    }

    /// The version to offer to a person who runs `running`.
    public func offer(to running: String) -> String? {
        guard let newest, newest != skipped, AppRelease.isNewer(newest, than: running) else { return nil }
        return newest
    }
}

/// The last line of the Finder menu while an update waits. It is not an action of the config: no id of `rh actions` names it, and the extension opens the window itself.
public enum UpdateMenuEntry {
    /// `ActionRef` does not parse it, so it cannot stand for an action.
    public static let id = "update"

    /// `nodes` with the line at the end, after a separator. A menu with nothing in it stays empty.
    public static func adding(_ version: String?, to nodes: [MenuNode], localizer: Localizer) -> [MenuNode] {
        guard let version, !nodes.isEmpty else { return nodes }
        return nodes + [.separator, MenuNode(kind: .action, title: localizer.render(.updateMenuEntry(version)), icon: .symbol("arrow.down.circle"), actionID: id, children: [])]
    }
}
