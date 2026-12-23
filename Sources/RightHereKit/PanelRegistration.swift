import Foundation
import RightHereCore

/// Makes macOS know the service of the action panel. The panel is an app inside the app, and macOS looks for services only in apps that are registered
/// themselves: registering Right Here.app is not enough (docs/decisions/0045-a-panel-where-finder-shows-no-menu.md).
public struct PanelRegistration: Sendable {
    static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    static let servicesDaemon = "/System/Library/CoreServices/pbs"

    private let facts: any SystemFacts
    private let runner: any ProcessRunner
    private let environment: [String: String]

    public init(facts: any SystemFacts, runner: any ProcessRunner = LiveProcessRunner(), environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.facts = facts
        self.runner = runner
        self.environment = environment
    }

    public func isRegistered(in app: URL) -> Bool {
        paths.contains(HostApp.panelURL(in: app).path)
    }

    /// Every panel that macOS knows: that of this app, of another copy, of a build folder.
    public var paths: [String] {
        facts.applicationCopies(bundleID: AppIdentity.panelBundleID).map(\.path)
    }

    /// Also for a panel that is registered: after an update there can be another service in the same place. Every other one is taken out: it offers the same key, and
    /// macOS can start it in place of this one.
    public func register(in app: URL) async throws {
        let panel = HostApp.panelURL(in: app).path
        for other in paths where other != panel { try? await launchServices("-u", other) }
        try await launchServices("-f", panel)
        await readServicesAgain()
    }

    public func unregister(path: String) async throws {
        try await launchServices("-u", path)
        await readServicesAgain()
    }

    private func launchServices(_ option: String, _ path: String) async throws {
        try RealHomeGuard.checkSystemWide(environment: environment)
        let result = try await runner.run(ProcessStep(executable: Self.lsregister, arguments: [option, path]), timeout: .seconds(20))
        guard result.status == 0 else {
            throw ExecutionError.stepFailed(index: 0, step: "register the action panel", message: result.standardError.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func readServicesAgain() async {
        _ = try? await runner.run(ProcessStep(executable: Self.servicesDaemon, arguments: ["-update"]), timeout: .seconds(20))
    }
}

/// The key that opens the panel on this Mac. A person can choose another in System Settings › Keyboard › Keyboard Shortcuts › Services, or switch the service off
/// there; macOS keeps both in the settings of its services daemon.
public enum PanelKeyEquivalent {
    /// `nil` when the person switched the service off or took its key away.
    public static func current() -> String? {
        read(CFPreferencesCopyAppValue("NSServicesStatus" as CFString, "pbs" as CFString) as? [String: Any])
    }

    static let service = "\(AppIdentity.panelBundleID) - \(AppIdentity.panelServiceTitle) - showPanel"

    static func read(_ status: [String: Any]?) -> String? {
        guard let entry = status?[service] as? [String: Any] else { return AppIdentity.panelKey }
        // Two forms of the same switch. System Settings writes the second one for a Quick Action (docs/decisions/0048), and the first is in settings of older systems.
        let switches = [entry["enabled_services_menu"], (entry["presentation_modes"] as? [String: Any])?["ServicesMenu"]]
        if switches.contains(where: { ($0 as? NSNumber)?.boolValue == false }) { return nil }
        guard let key = entry["key_equivalent"] as? String else { return AppIdentity.panelKey }
        return shown(key)
    }

    /// `@$l` (and `@L`) as `⇧⌘L`, in the order macOS writes the modifiers.
    static func shown(_ key: String) -> String? {
        guard let letter = key.last, !"@^~$".contains(letter) || key.count > 1 else { return nil }
        let modifiers = key.dropLast()
        let shift = modifiers.contains("$") || (letter.isUppercase && letter.isLetter)
        return shown(letter.uppercased(), control: modifiers.contains("^"), option: modifiers.contains("~"), shift: shift, command: modifiers.contains("@"))
    }

    /// A key that somebody presses, as `current` writes the one that is set. `nil` for a letter without a modifier: that is typing. A function key needs none.
    public static func shown(_ letter: String, control: Bool, option: Bool, shift: Bool, command: Bool) -> String? {
        let symbols = (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "")
        // AppKit's characters for the keys that write none (`NSF1FunctionKey` and its neighbors).
        switch letter.unicodeScalars.first?.value {
        case nil: return nil
        case let code? where (0xF704...0xF726).contains(code): return symbols + "F\(code - 0xF703)"
        case let code? where (0xF700...0xF703).contains(code): return symbols.isEmpty ? nil : symbols + ["↑", "↓", "←", "→"][Int(code - 0xF700)]
        default: return symbols.isEmpty ? nil : symbols + letter.uppercased()
        }
    }
}
