import Foundation
import Testing
@testable import RightHereCore
@testable import RightHereKit

private func action(_ title: String, icon: Icon? = nil) -> MenuNode {
    MenuNode(kind: .action, title: title, icon: icon, actionID: "test." + title, children: [])
}

private func submenu(_ title: String, icon: Icon? = nil, _ children: [MenuNode]) -> MenuNode {
    MenuNode(kind: .submenu, title: title, icon: icon, actionID: nil, children: children)
}

/// What a person reads in the preview: the title of a line, `-` for a separator.
private func titles(_ rows: [MenuPreviewRow]) -> [String] {
    rows.map { $0.kind == .separator ? "-" : $0.title }
}

/// Run, Open With (a terminal, a separator, an editor), a separator, Copy Path.
private let sample: [MenuNode] = [
    action("Run"),
    submenu("Open With", icon: .symbol("arrow.up.forward.app"), [action("Terminal"), .separator, action("Zed")]),
    .separator,
    submenu("Copy Path", [action("Full Path"), action("File Name")]),
]

@Suite("MenuPreview rows")
struct MenuPreviewRowTests {
    @Test func aMenuWithoutSubmenusIsOneLevelOfPlainRows() {
        let rows = MenuPreview.rows([action("Run"), .separator, action("Copy Path")])
        #expect(titles(rows) == ["Run", "-", "Copy Path"])
        #expect(rows.map(\.kind) == [.action, .separator, .action])
        #expect(rows.map(\.level) == [0, 0, 0])
        #expect(rows.map(\.hasChildren) == [false, false, false])
        #expect(rows.map(\.isExpanded) == [false, false, false])
    }

    @Test func anEmptyMenuHasNoRows() {
        #expect(MenuPreview.rows([]).isEmpty)
        #expect(MenuPreview.rows([], expanded: ["0"]).isEmpty)
    }

    @Test func aShutSubmenuShowsOnlyItselfAndSaysItHasEntries() {
        let rows = MenuPreview.rows(sample)
        #expect(titles(rows) == ["Run", "Open With", "-", "Copy Path"])
        let openWith = rows[1]
        #expect(openWith.kind == .submenu)
        #expect(openWith.hasChildren)
        #expect(!openWith.isExpanded)
    }

    @Test func anOpenSubmenuShowsItsEntriesRightAfterItOneLevelDeeper() {
        let rows = MenuPreview.rows(sample, expanded: ["1"])
        #expect(titles(rows) == ["Run", "Open With", "Terminal", "-", "Zed", "-", "Copy Path"])
        #expect(rows.map(\.level) == [0, 0, 1, 1, 1, 0, 0])
        #expect(rows.map(\.isExpanded) == [false, true, false, false, false, false, false])
    }

    @Test func aSeparatorInsideASubmenuIsARowOfThatLevel() {
        let rows = MenuPreview.rows(sample, expanded: ["1"])
        let separator = rows[3]
        #expect(separator.kind == .separator)
        #expect(separator.level == 1)
        #expect(separator.title.isEmpty)
        #expect(!separator.hasChildren)
    }

    @Test func severalSubmenusOpenIndependently() {
        let both = MenuPreview.rows(sample, expanded: ["1", "3"])
        #expect(titles(both) == ["Run", "Open With", "Terminal", "-", "Zed", "-", "Copy Path", "Full Path", "File Name"])
        let second = MenuPreview.rows(sample, expanded: ["3"])
        #expect(titles(second) == ["Run", "Open With", "-", "Copy Path", "Full Path", "File Name"])
    }

    @Test func aSubmenuInsideAShutSubmenuStaysHiddenWhateverTheSetSays() {
        let nested = [submenu("More", [action("Continue"), submenu("Presets", [action("Review")])])]
        #expect(titles(MenuPreview.rows(nested, expanded: ["0.1"])) == ["More"])
        #expect(titles(MenuPreview.rows(nested, expanded: ["0"])) == ["More", "Continue", "Presets"])
        let rows = MenuPreview.rows(nested, expanded: ["0", "0.1"])
        #expect(titles(rows) == ["More", "Continue", "Presets", "Review"])
        #expect(rows.map(\.level) == [0, 1, 1, 2])
    }

    @Test func aSubmenuWithNothingInItCannotBeOpened() {
        let rows = MenuPreview.rows([submenu("Empty", [])], expanded: ["0"])
        #expect(titles(rows) == ["Empty"])
        #expect(!rows[0].hasChildren)
        #expect(!rows[0].isExpanded)
    }

    @Test func aLineKeepsTheTitleAndTheIconOfItsEntry() {
        let rows = MenuPreview.rows(sample, expanded: ["1"])
        #expect(rows[1].icon == .symbol("arrow.up.forward.app"))
        #expect(rows[0].icon == nil)
        #expect(rows[2].title == "Terminal")
    }

    @Test func idsAreThePositionsInTheMenuAndUniqueEvenForEqualTitles() {
        let menu = [action("Same"), action("Same"), submenu("Same", [action("Same"), .separator, action("Same")])]
        let rows = MenuPreview.rows(menu, expanded: ["2"])
        #expect(rows.map(\.id) == ["0", "1", "2", "2.0", "2.1", "2.2"])
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    @Test func openingASubmenuLeavesTheIdsOfTheLinesAfterItAlone() {
        let shut = MenuPreview.rows(sample).map(\.id)
        let open = MenuPreview.rows(sample, expanded: ["1"]).map(\.id)
        #expect(shut == ["0", "1", "2", "3"])
        #expect(open.filter { !$0.contains(".") } == shut)
    }
}

private let home = URL(fileURLWithPath: "/Users/tester")

private func machine() -> FakeSystemFacts {
    FakeSystemFacts(
        homeDirectory: home,
        directories: [home.path],
        applications: [
            "com.mitchellh.ghostty": URL(fileURLWithPath: "/Applications/Ghostty.app"),
            "com.apple.Terminal": URL(fileURLWithPath: "/Applications/Terminal.app"),
            "com.microsoft.VSCode": URL(fileURLWithPath: "/Applications/Visual Studio Code.app"),
            "dev.zed.Zed": URL(fileURLWithPath: "/Applications/Zed.app"),
        ]
    )
}

private func loaded(_ config: Config, diagnostics: [ConfigDiagnostic] = []) -> ConfigLoadResult {
    ConfigLoadResult(config: config, diagnostics: diagnostics)
}

private func folderPreview(_ config: ConfigLoadResult, localizer: Localizer) -> [MenuNode] {
    MenuPreview.examples(config, facts: machine(), localizer: localizer, separators: true, editable: false, inFile: nil)[.folder]?.nodes ?? []
}

private let anError = ConfigDiagnostic(severity: .error, path: "", message: "expected ] to close the table", line: 1)
private let aWarning = ConfigDiagnostic(severity: .warning, path: "general.terminl", message: "unknown key")

@Suite("MenuPreview folder menu")
struct MenuPreviewFolderMenuTests {
    private let config = Config(enabledAgents: ["claude", "codex"])

    @Test func thePreviewIsWhatMenuBuilderBuildsForAFolder() {
        let preview = folderPreview(loaded(config), localizer: .english)
        let built = MenuBuilder(config: config, facts: machine(), localizer: .english).build(for: HereContext(origin: .container, container: home))
        #expect(preview == built)
        // Not only equal to itself: the menu a person with this config and these apps sees on a folder.
        #expect(preview.map { $0.kind == .separator ? "-" : $0.title } == [
            "Open in Ghostty", "Open in Visual Studio Code", "Open With", "Claude Code Here", "Codex Here", "More Agent Options", "-", "New File", "Copy Path",
        ])
    }

    @Test func everyEntryOfTheBuiltMenuIsOnSomeLineOfItsRows() {
        let preview = folderPreview(loaded(config), localizer: .english)
        var expanded: Set<String> = []
        while let next = MenuPreview.rows(preview, expanded: expanded).first(where: { $0.hasChildren && !$0.isExpanded }) { expanded.insert(next.id) }
        let all = MenuPreview.rows(preview, expanded: expanded)
        func titles(_ nodes: [MenuNode]) -> [String] { nodes.flatMap { [$0.kind == .separator ? "" : $0.title] + titles($0.children) } }
        #expect(all.map(\.title) == titles(preview))
        #expect(all.count > preview.count)
    }

    @Test func eachSampleMatchesFinderIncludingTheNumberOfFilesAndTheInstalledApps() throws {
        var config = Config(enabledAgents: ["claude"], menuItems: ["presets", "new-file", "open-with"])
        config.presets = [AgentPreset(id: "solo", title: "One at a time", prompt: "Read {files}", maxFiles: 1)]
        var facts = machine()
        let files = ["a.txt", "b.txt"].map { home.appendingPathComponent($0, isDirectory: false) }
        facts.files = Set(files.map(\.path))
        // An actual directory with the example's name must not change the preview's regular file into a folder.
        facts.directories.insert("/Menu Preview/Notes.txt")
        let examples = MenuPreview.examples(loaded(config), facts: facts, localizer: .english, separators: false, editable: true, inFile: config.menuItems)
        let selections: [(MenuPreviewSample, [URL], [String])] = [
            (.folder, [], ["New File", "Open With"]),
            (.oneFile, [files[0]], ["Agent Presets", "New File", "Open With"]),
            (.twoFiles, files, ["Open With"]),
        ]
        for (sample, selected, titles) in selections {
            let example = try #require(examples[sample])
            let finder = HereContext.finder(kind: selected.isEmpty ? .container : .items, selected: selected, targeted: home)
            let actual = MenuBuilder(config: config, facts: facts).build(for: finder)
            #expect(example.nodes == FinderMenuPresentation.nodes(actual, separators: false))
            #expect(example.nodes.map(\.title) == titles)
            let editor = try #require(example.editor)
            #expect(editor.rows.map(\.entry) == config.menuItems)
            #expect(editor.rows.flatMap(\.nodes) == actual)
            #expect(editor.isExact)
        }
    }

    @Test func findingThePresetBranchesLeavesUnrelatedAndTopLevelActionsAlone() {
        let config = Config(enabledAgents: ["claude"], menuItems: ["open-with", "agents-more", "new-file", "preset.review"])
        let examples = MenuPreview.examples(loaded(config), facts: machine(), localizer: .english, separators: true, editable: false, inFile: nil)
        let menu = examples[.oneFile]?.nodes ?? []
        let open = MenuPreview.presetSubmenus(menu)
        let rows = MenuPreview.rows(menu, expanded: open)
        #expect(rows.filter(\.isExpanded).map(\.title) == ["More Agent Options", "Agent Presets"])
        #expect(rows.contains { $0.title == "Review" && $0.level == 2 })
        #expect(examples[.oneFile]?.editor == nil)
    }

    @Test func itFollowsTheLanguageItIsGiven() {
        let german = folderPreview(loaded(config), localizer: Localizer(languages: ["de"]))
        #expect(german.first?.title == "In Ghostty öffnen")
        #expect(german.contains { $0.title == "Neue Datei" })
    }

    @Test func anErrorInASettingShowsTheRestOfTheMenuAndAFileLeftOutShowsNothing() {
        // The extension shows what is valid in a config with an error in a setting: that is the menu, and the problems say what is wrong.
        let anErrorInASetting = ConfigDiagnostic(severity: .error, path: "general.terminal", message: "unknown terminal \"nonsense\"")
        let menu = folderPreview(loaded(config), localizer: .english)
        #expect(!menu.isEmpty && folderPreview(loaded(config, diagnostics: [aWarning, anErrorInASetting]), localizer: .english) == menu)
        // A file that is not TOML is left out, and the menu would be the defaults whatever the file says.
        var leftOut = loaded(config, diagnostics: [anError])
        leftOut.fileLeftOut = true
        #expect(folderPreview(leftOut, localizer: .english).isEmpty)
    }

    @Test func aWarningAloneStillShowsTheMenu() {
        let menu = folderPreview(loaded(config, diagnostics: [aWarning]), localizer: .english)
        #expect(!menu.isEmpty)
    }

    @Test func aMenuWithNothingInItShowsNothing() {
        let empty = Config(menuItems: [])
        #expect(folderPreview(loaded(empty), localizer: .english).isEmpty)
    }

    private func paths(in directory: URL) -> RHPaths {
        RHPaths(environment: ["RH_CONFIG_DIR": directory.path], home: home)
    }

    @Test func aConfigFileThatDoesNotParseShowsNothing() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try "[general\nterminal = \"ghostty\"\n".write(to: paths(in: directory).configFile, atomically: true, encoding: .utf8)
        let result = ConfigStore.load(paths: paths(in: directory)).result
        #expect(result.hasErrors)
        #expect(folderPreview(result, localizer: .english).isEmpty)
    }

    @Test func noConfigFileMeansTheDefaultMenu() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = ConfigStore.load(paths: paths(in: directory)).result
        let menu = folderPreview(result, localizer: .english)
        #expect(menu.map(\.title).contains("Copy Path"))
        #expect(menu == MenuBuilder(config: .default, facts: machine()).build(for: HereContext(origin: .container, container: home)))
    }
}
