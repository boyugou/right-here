import Foundation
import Synchronization
import Testing
import RightHereCore
@testable import RightHereKit

/// The settings of the services daemon, in memory: as a property list, which is what the real ones take.
final class FakeServicesSettings: ServicesSettings {
    private let state: Mutex<(data: Data, writes: Int)>

    init(_ status: [String: Any] = [:]) {
        state = Mutex((Self.data(status), 0))
    }

    private static func data(_ status: [String: Any]) -> Data {
        // swiftlint:disable:next force_try
        try! PropertyListSerialization.data(fromPropertyList: status, format: .xml, options: 0)
    }

    func status() -> [String: Any] {
        let data = state.withLock { $0.data }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
    }

    func setStatus(_ status: [String: Any]) throws {
        let data = Self.data(status)
        state.withLock { $0 = (data, $0.writes + 1) }
    }

    var writes: Int { state.withLock { $0.writes } }

    /// What the person does in Quick Actions › Customize…: macOS writes the entry, and removes it again.
    func person(switches title: String, on: Bool) throws {
        var status = status()
        status[QuickActionSwitches.key(title)] = on ? ["presentation_modes": ["ContextMenu": 1, "FinderPreview": 1, "ServicesMenu": 1, "TouchBar": 0]] : nil
        try setStatus(status)
    }

    /// The titles Finder lists.
    var shown: Set<String> {
        Set(status().compactMap { key, entry in
            guard ((entry as? [String: Any])?["presentation_modes"] as? [String: Any])?["FinderPreview"] as? Int == 1 else { return nil }
            return String(key.dropFirst("(null) - ".count).dropLast(" - runWorkflowAsService".count))
        })
    }
}

@Suite("Quick Actions: switched on in Finder")
struct QuickActionSwitchesTests {
    private let home: URL
    private let settings = FakeServicesSettings()

    init() throws { home = try makeTemporaryDirectory() }

    private var switches: QuickActionSwitches { QuickActionSwitches(installer: Installer(home: home), settings: settings) }

    private func spec(_ id: String, _ title: String) -> ServiceSpec { ServiceSpec(title: title, actionID: id, command: "true") }

    /// The entry as System Settings writes it on macOS 15 and 26, numbers and all: with the text "1" macOS showed nothing.
    @Test func theEntryIsTheOneMacOSWrites() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(try switches.update(for: [spec("agent.claude", "Claude Code Here")]))
        let entry = try #require(settings.status()["(null) - Claude Code Here - runWorkflowAsService"] as? [String: Any])
        #expect(entry["presentation_modes"] as? [String: Int] == ["ContextMenu": 1, "FinderPreview": 1, "ServicesMenu": 1, "TouchBar": 0])
    }

    @Test func whatThePersonSwitchedOffStaysOff() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let both = [spec("agent.claude", "Claude Code Here"), spec("open.terminal", "Open in Terminal")]
        try switches.update(for: both)
        try settings.person(switches: "Claude Code Here", on: false)
        #expect(try !switches.update(for: both))
        // Also when something else changes: a new one is switched on, and only that.
        try switches.update(for: both + [spec("agent.codex", "Codex Here")])
        #expect(settings.shown == ["Open in Terminal", "Codex Here"])
        // And under another name: the language changed.
        try switches.update(for: [spec("agent.claude", "Claude Code hier"), spec("open.terminal", "Im Terminal öffnen"), spec("agent.codex", "Codex hier")])
        #expect(settings.shown == ["Im Terminal öffnen", "Codex hier"])
        #expect(settings.status().count == 2, "the old names are gone")
    }

    @Test func whatThePersonSettledBeforeIsNotTouched() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try settings.setStatus([
            QuickActionSwitches.key("Off"): ["enabled_context_menu": false, "enabled_services_menu": false],
            QuickActionSwitches.key("Modes"): ["presentation_modes": ["FinderPreview": 0]],
            QuickActionSwitches.key("Key"): ["key_equivalent": "@$k"],
            "com.apple.Terminal - Open - open": ["key_equivalent": "@t"]
        ])
        try switches.update(for: [spec("a", "Off"), spec("b", "Modes"), spec("c", "Key")])
        #expect(settings.shown == ["Key"])
        #expect((settings.status()[QuickActionSwitches.key("Key")] as? [String: Any])?["key_equivalent"] as? String == "@$k")
        #expect(settings.status()["com.apple.Terminal - Open - open"] != nil)
    }

    @Test func aNewNameKeepsTheKeyboardShortcut() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try switches.update(for: [spec("open.terminal", "Open in Terminal"), spec("open.editor", "Open in TextEdit")])
        var status = settings.status()
        var entry = try #require(status[QuickActionSwitches.key("Open in Terminal")] as? [String: Any])
        entry["key_equivalent"] = "@$t"
        status[QuickActionSwitches.key("Open in Terminal")] = entry
        try settings.setStatus(status)
        try switches.update(for: [spec("open.terminal", "Open in Ghostty"), spec("open.editor", "Open in TextEdit")])
        #expect(settings.shown == ["Open in Ghostty", "Open in TextEdit"])
        #expect((settings.status()[QuickActionSwitches.key("Open in Ghostty")] as? [String: Any])?["key_equivalent"] as? String == "@$t")
    }

    @Test func twoThatTradeNamesKeepTheirOwn() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try switches.update(for: [spec("a", "One"), spec("b", "Two")])
        try settings.person(switches: "One", on: false)
        try switches.update(for: [spec("a", "Two"), spec("b", "One")])
        #expect(settings.shown == ["One"])
    }

    @Test func nothingIsLeftWhenTheyAreRemoved() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try settings.person(switches: "Mine", on: true)
        try switches.remove()
        #expect(settings.shown == ["Mine"])
        try switches.update(for: [spec("agent.claude", "Claude Code Here")])
        try switches.remove()
        #expect(settings.shown == ["Mine"] && !switches.haveBeenSwitchedOn)
        // Installed again, they are new again.
        try switches.update(for: [spec("agent.claude", "Claude Code Here")])
        #expect(settings.shown == ["Mine", "Claude Code Here"])
    }
}
