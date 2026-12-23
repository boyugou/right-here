import Foundation
import RightHereCore

/// The settings of macOS's services daemon that say which services a person switched on. A test has its own.
public protocol ServicesSettings: Sendable {
    /// `NSServicesStatus`: an entry for each service whose settings are not the default ones.
    func status() -> [String: Any]
    func setStatus(_ status: [String: Any]) throws
}

public struct LiveServicesSettings: ServicesSettings {
    private static var key: CFString { "NSServicesStatus" as CFString }
    private static var domain: CFString { "pbs" as CFString }

    public init() {}

    public func status() -> [String: Any] {
        CFPreferencesAppSynchronize(Self.domain)
        return CFPreferencesCopyAppValue(Self.key, Self.domain) as? [String: Any] ?? [:]
    }

    public func setStatus(_ status: [String: Any]) throws {
        try RealHomeGuard.checkSystemWide()
        CFPreferencesSetAppValue(Self.key, status.isEmpty ? nil : status as CFDictionary, Self.domain)
        guard CFPreferencesAppSynchronize(Self.domain) else { throw CocoaError(.fileWriteUnknown) }
    }
}

/// Switches the Quick Actions of Right Here on in Finder. macOS does not show a new one: it waits in Quick Actions › Customize… with its switch off (seen on macOS 15
/// and 26), so a person who set Right Here up found an empty submenu. The switch is an entry of `NSServicesStatus`.
///
/// Each is switched on once, when it is first installed. A person who switches one off leaves no trace of it in the settings (macOS removes the entry), so what was
/// switched on is written down, and is never switched on again.
public struct QuickActionSwitches: Sendable {
    /// What System Settings writes when a person switches one on. The numbers are integers: macOS does not take the text "1".
    static var switchedOn: [String: Int] { ["ContextMenu": 1, "FinderPreview": 1, "ServicesMenu": 1, "TouchBar": 0] }
    static let modes = "presentation_modes"

    private let record: URL
    private let settings: any ServicesSettings

    public init(installer: Installer, settings: any ServicesSettings) {
        record = installer.locations.applicationScripts.appendingPathComponent("switched-on-services.json")
        self.settings = settings
    }

    /// The name macOS gives a service of a workflow: a bundle without an identifier, the title in the menu, the message.
    static func key(_ title: String) -> String { "(null) - \(title) - runWorkflowAsService" }

    /// Whether they were ever switched on: not on a Mac that was set up by a version before 1.5.1.
    public var haveBeenSwitchedOn: Bool { recorded() != nil }

    /// The title each action had when it was switched on, by the action's id.
    private func recorded() -> [String: String]? {
        guard case .data(let data) = BoundedRead.read(record, limit: 1024 * 1024) else { return nil }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }

    private static func wanted(_ specs: [ServiceSpec]) -> [String: String] {
        Dictionary(specs.map { ($0.actionID, $0.title) }, uniquingKeysWith: { first, _ in first })
    }

    public func areCurrent(for specs: [ServiceSpec]) -> Bool { recorded() == Self.wanted(specs) }

    /// Switches on what is new among `specs`, the Quick Actions that are installed or about to be. One whose title changed (another language, another terminal) keeps
    /// the switch and the keyboard shortcut it had, and what is no longer installed leaves no entry behind.
    /// - Returns: Whether the settings changed, which Finder has to hear of.
    @discardableResult
    public func update(for specs: [ServiceSpec]) throws -> Bool {
        let before = recorded() ?? [:]
        let wanted = Self.wanted(specs)
        guard before != wanted || !haveBeenSwitchedOn else { return false }
        var status = settings.status()
        var changed = false
        var renamed: [String: Any] = [:]
        for (id, title) in before where wanted[id] != title {
            guard let entry = status.removeValue(forKey: Self.key(title)) else { continue }
            changed = true
            if wanted[id] != nil { renamed[id] = entry }
        }
        for (id, title) in wanted where before[id] != title {
            let key = Self.key(title)
            if before[id] != nil {
                guard status[key] == nil, let entry = renamed[id] else { continue }
                status[key] = entry
            } else {
                var entry = status[key] as? [String: Any] ?? [:]
                // The person has settled this one, here or under Keyboard Shortcuts.
                if entry[Self.modes] != nil || ["enabled_context_menu", "enabled_services_menu"].contains(where: { entry[$0] as? Bool == false }) { continue }
                entry[Self.modes] = Self.switchedOn
                status[key] = entry
            }
            changed = true
        }
        if changed { try settings.setStatus(status) }
        try FileManager.default.createDirectory(at: record.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try AtomicFile.write(encoder.encode(wanted), to: record)
        return changed
    }

    /// Takes the entries out again, when the Quick Actions are removed.
    public func remove() throws {
        guard haveBeenSwitchedOn else { return }
        try update(for: [])
        try FileManager.default.removeItem(at: record)
    }
}
