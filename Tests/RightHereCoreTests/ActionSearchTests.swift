import Foundation
import Testing
@testable import RightHereCore

@Suite("The panel's list of actions")
struct ActionSearchTests {
    private func action(_ id: String, _ title: String) -> MenuNode { MenuNode(kind: .action, title: title, icon: nil, actionID: id, children: []) }
    private func submenu(_ title: String, _ children: [MenuNode]) -> MenuNode {
        MenuNode(kind: .submenu, title: title, icon: .symbol("folder"), actionID: nil, children: children)
    }

    private var search: ActionSearch {
        ActionSearch(menu: [
            action("open.terminal", "Open in Ghostty"),
            action("agent.claude", "Claude Code Here"),
            .separator,
            submenu("Open With", [action("open.app.terminal", "Terminal"), action("open.app.zed", "Zed")]),
            submenu("New File", [action("new-file.txt", "Text File"), action("new-file.md", "Markdown File")]),
            submenu("Copy Path", [action("copy-path.absolute", "Absolute Path"), action("copy-path.git-relative", "Path From Git Root")])
        ])
    }

    private func ids(_ query: String) -> [String] { search.rows(matching: query).map(\.actionID) }

    @Test func theLinesOfTheMenuComeBeforeWhatIsInItsSubmenus() {
        let mixed = ActionSearch(menu: [submenu("Open With", [action("open.app.zed", "Zed"), submenu("More", [action("open.app.nova", "Nova")])]), action("agent.claude", "Claude Code Here")])
        #expect(mixed.rows.map(\.actionID) == ["agent.claude", "open.app.zed", "open.app.nova"])
        #expect(mixed.rows.last?.path == ["Open With", "More"])
    }

    @Test func everyActionIsARowInTheOrderOfTheMenu() {
        #expect(search.rows.map(\.actionID) == ["open.terminal", "agent.claude", "open.app.terminal", "open.app.zed", "new-file.txt", "new-file.md",
                                                "copy-path.absolute", "copy-path.git-relative"])
        #expect(search.rows.first?.path == [])
        #expect(search.rows.last?.path == ["Copy Path"])
        #expect(search.rows.last?.icon == .symbol("folder"), "an action without a picture has its submenu's")
        #expect(ids("") == search.rows.map(\.actionID))
        #expect(ids("  \n ") == search.rows.map(\.actionID))
    }

    @Test func anActionThatIsInTheMenuTwiceIsOneRowAndTheShortWayToIt() {
        let twice = ActionSearch(menu: [submenu("Open With", [action("open.app.zed", "Zed")]), action("open.app.zed", "Open in Zed"), action("open.app.zed", "Again")])
        #expect(twice.rows == [.init(actionID: "open.app.zed", title: "Open in Zed")])
    }

    @Test func theClosestIsFirst() {
        #expect(ids("term") == ["open.app.terminal", "open.terminal"], "the start of a title before a word of an id")
        #expect(ids("open") == ["open.terminal", "open.app.terminal", "open.app.zed"], "the start of a title before the name of a submenu")
        #expect(ids("path").first == "copy-path.git-relative", "a title that starts with it before one that has it later")
        #expect(ids("cch") == ["agent.claude"], "the first letters of the words")
    }

    @Test func aWordTypedToItsEndIsCloserThanOneThatGoesOn() {
        let menu = ActionSearch(menu: [submenu("Open With", [action("open.app.textedit", "TextEdit"), action("open.app.docs", "My Texts")]),
                                       submenu("New File", [action("new-file.txt", "Text Document"), action("new-file.rtf", "Rich Text")])])
        #expect(menu.rows(matching: "text").map(\.actionID) == ["new-file.txt", "open.app.textedit", "new-file.rtf", "open.app.docs"])
        #expect(menu.rows(matching: "texte").map(\.actionID) == ["open.app.textedit"])
    }

    @Test func everyWordHasToBeFoundAnywhereInTheRow() {
        #expect(ids("copy git") == ["copy-path.git-relative"])
        #expect(ids("GIT   Copy") == ["copy-path.git-relative"])
        #expect(ids("copy zed") == [])
        #expect(ids("nothing like it") == [])
    }

    @Test("Accents, case and the width of letters make no difference", arguments: [("oeffnen", false), ("offnen", true), ("ÖFFNEN", true), ("ｏｆｆｎｅｎ", true)])
    func accents(query: String, found: Bool) {
        let german = ActionSearch(menu: [action("open.terminal", "In Ghostty öffnen")])
        #expect(german.rows(matching: query).isEmpty == !found)
    }

    @Test func aMenuInAnotherLanguageIsFoundByItsWordsAndByTheEnglishIds() {
        let chinese = ActionSearch(menu: [action("open.terminal", "在 Ghostty 中打开"), submenu("拷贝路径", [action("copy-path.absolute", "绝对路径")])])
        #expect(chinese.rows(matching: "打开").map(\.actionID) == ["open.terminal"])
        #expect(chinese.rows(matching: "路径").map(\.actionID) == ["copy-path.absolute"])
        #expect(chinese.rows(matching: "terminal").map(\.actionID) == ["open.terminal"])
    }

    @Test func theInvisibleMarksAroundANameAreNotInTheWay() {
        let marked = ActionSearch(menu: [action("open.terminal", "Open in \u{2068}Ghostty\u{2069}")])
        #expect(marked.rows(matching: "open in ghostty").map(\.actionID) == ["open.terminal"])
    }

    @Test func aPastedFileIsNotSearchedForWhole() {
        #expect(ids("zed " + String(repeating: " ", count: 300) + "nothing") == ["open.app.zed"])
    }

    @Test func theListHasEveryActionOfTheRealMenu() {
        let facts = FakeSystemFacts(directories: ["/Users/tester/code"],
                                    applications: ["com.apple.Terminal": URL(fileURLWithPath: "/Applications/Terminal.app")])
        let menu = MenuBuilder(config: ConfigParser.parse("").config, facts: facts)
            .build(for: HereContext(origin: .container, container: URL(fileURLWithPath: "/Users/tester/code")))
        let search = ActionSearch(menu: menu)
        #expect(!search.rows.isEmpty)
        #expect(Set(search.rows.map(\.actionID)) == Set(menu.flatMap(\.actionIDs)))
    }
}
