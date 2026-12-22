import Foundation
import Testing
@testable import RightHereCore
@testable import RightHereKit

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
