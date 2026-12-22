import Foundation
import Testing
@testable import RightHereCore

@Suite("OpenWithOptions: the apps of the Open With submenu")
struct OpenWithOptionsTests {
    private let facts = FakeSystemFacts(applications: [
        "com.mitchellh.ghostty": URL(fileURLWithPath: "/Applications/Ghostty.app"),
        "com.apple.Terminal": URL(fileURLWithPath: "/Applications/Terminal.app"),
        "com.microsoft.VSCode": URL(fileURLWithPath: "/Applications/Visual Studio Code.app"),
        "dev.zed.Zed": URL(fileURLWithPath: "/Applications/Zed.app")
    ])
    private let general = "[general]\nterminal = \"ghostty\"\neditor = \"vscode\"\n"

    private func state(_ text: String) -> OpenWithState {
        OpenWithOptions.state(config: ConfigParser.parse(text).config, facts: facts, localizer: .english)
    }

    private func submenu(_ text: String) -> [String] {
        let context = HereContext(origin: .container, container: facts.homeDirectory)
        return MenuBuilder(config: ConfigParser.parse(text).config, facts: facts).build(for: context).first { $0.title == "Open With" }?.children.map { $0.kind == .separator ? "-" : $0.title } ?? []
    }

    @Test func everyInstalledAppIsListedWithItsPlaceInTheMenu() {
        let shown = state(general)
        #expect(shown.rows.map(\.id) == ["ghostty", "terminal", "vscode", "zed"], "the terminals first, as in the submenu")
        #expect(shown.rows.map(\.place) == [.ownLine, .submenu, .ownLine, .submenu])
        #expect(shown.rows.filter { $0.place == .submenu }.map(\.name) == submenu(general).filter { $0 != "-" })
        #expect(shown.rows.allSatisfy { !$0.isOwn })
    }

    @Test func anAppOfTheConfigIsListedAlsoWhenItIsNotInstalled() throws {
        let row = try #require(state(general + "[[app]]\nid = \"tower\"\nname = \"Tower\"\nbundle_id = \"com.fournova.Tower3\"\n").row(id: "tower"))
        #expect(row.place == .notInstalled && row.isOwn)
    }

    @Test func aHiddenAppLeavesTheSubmenuAndStaysAnAction() throws {
        let text = general + "[open_with]\nhidden = [\"zed\"]\n"
        #expect(submenu(general) == ["Terminal", "-", "Zed"])
        #expect(submenu(text) == ["Terminal"])
        #expect(state(text).row(id: "zed")?.place == .hidden)
        let config = ConfigParser.parse(text).config
        #expect(ActionRegistry(config: config, facts: facts).info(.openApp("zed")).available)
        let explained = MenuBuilder(config: config, facts: facts).explain(for: HereContext(origin: .container, container: facts.homeDirectory))
        #expect(explained.leftOut.contains { $0.entry.contains("Zed") && $0.reason.contains("open_with.hidden") })
    }

    @Test func anAppOnALineOfItsOwnIsNotHiddenByTheListOfTheSubmenu() {
        let text = general + "[open_with]\nhidden = [\"ghostty\"]\n"
        #expect(state(text).row(id: "ghostty")?.place == .ownLine)
        #expect(OpenWithOptions.operations(settingShown: true, of: state(text).rows[0], in: state(text)).isEmpty)
    }

    @Test func theChangesOfTheListAreHeldToWhatTheWindowShowed() throws {
        let fresh = state(general)
        let zed = try #require(fresh.row(id: "zed"))
        #expect(OpenWithOptions.operations(settingShown: false, of: zed, in: fresh) == [.expect(nil, in: "open_with.hidden"), .insert("zed", into: "open_with.hidden")])
        #expect(OpenWithOptions.operations(settingShown: true, of: zed, in: fresh).isEmpty)
        // The list is a person's to write, also with a name twice.
        let listed = state(general + "[open_with]\nhidden = [\"zed\", \"xcode\", \"zed\"]\n")
        #expect(OpenWithOptions.operations(settingShown: true, of: try #require(listed.row(id: "zed")), in: listed)
                == [.expect(["zed", "xcode", "zed"], in: "open_with.hidden"), .remove(at: 3, from: "open_with.hidden"), .remove(at: 1, from: "open_with.hidden")])
        // An empty list is a list.
        let empty = state(general + "[open_with]\nhidden = []\n")
        #expect(OpenWithOptions.operations(settingShown: false, of: try #require(empty.row(id: "zed")), in: empty).first == .expect([], in: "open_with.hidden"))
    }

    @Test func aNameThatIsNoAppIsAWarningAndAnAppThatIsNotInstalledIsNot() {
        let parsed = ConfigParser.parse(general + "[open_with]\nhidden = [\"xcode\", \"zde\"]\n")
        #expect(parsed.diagnostics.map(\.severity) == [.warning])
        #expect(parsed.diagnostics.first?.path == "open_with.hidden.2")
    }
}
