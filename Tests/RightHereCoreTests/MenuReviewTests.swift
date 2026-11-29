import AppKit
import CoreText
import Foundation
import Testing
@testable import RightHereCore

// What an independent review of what the Finder menu offers and how it titles it found (2026-11-13), each kept as the test that failed on the
// code it was found in.

private let code = "/Users/tester/code"

private func reviewMachine(installed: [String] = ["com.mitchellh.ghostty", "com.apple.Terminal", "com.microsoft.VSCode", "dev.zed.Zed"],
                          directories: [String] = [], files: [String] = [], packages: Set<String> = []) -> FakeSystemFacts {
    var facts = FakeSystemFacts(
        directories: Set([code] + directories),
        files: Set(files),
        applications: Dictionary(uniqueKeysWithValues: installed.map { ($0, URL(fileURLWithPath: "/Applications/\($0).app")) }),
        bundleVersions: ["com.mitchellh.ghostty": "1.3.1"]
    )
    facts.packages = packages
    return facts
}

private let folderBackground = HereContext.finder(kind: .container, selected: [], targeted: URL(fileURLWithPath: code))

private func everyNode(_ nodes: [MenuNode]) -> [MenuNode] {
    nodes.flatMap { [$0] + everyNode($0.children) }
}

/// The submenu that holds the action `id`, wherever it is.
private func submenu(holding id: String, in nodes: [MenuNode]) -> MenuNode? {
    everyNode(nodes).first { $0.kind == .submenu && $0.children.contains { $0.actionID == id } }
}

private func titlesShownTwice(_ nodes: [MenuNode]) -> [String] {
    let titles = nodes.filter { $0.kind != .separator }.map(\.title)
    return Set(titles.filter { title in titles.filter { $0 == title }.count > 1 }).sorted()
}

/// Whether CoreText draws `name`, where it stands in `text`, in one piece from left to right (the bidirectional algorithm applied, the
/// paragraph direction taken from the first strong character, as AppKit draws a menu item's title). Nothing is shown.
private func drawsInOnePiece(_ name: String, in text: String) -> Bool {
    let font = CTFontCreateWithName("Helvetica" as CFString, 13, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .ligature: 0]))
    var order: [Int] = []
    for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
        var indices = [CFIndex](repeating: 0, count: CTRunGetGlyphCount(run))
        CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
        order += indices
    }
    var drawnAt: [Int: Int] = [:]
    for (drawn, offset) in order.enumerated() { drawnAt[offset] = drawn }
    let range = (text as NSString).range(of: name)
    guard range.location != NSNotFound else { return false }
    let drawn = (range.location..<(range.location + range.length)).compactMap { drawnAt[$0] }
    return drawn.count == range.length && zip(drawn, drawn.dropFirst()).allSatisfy { $1 == $0 + 1 }
}



@Suite("The Finder menu, after an independent review")
struct MenuReviewTests {
    /// Finder names a target that is no file URL and nothing is selected: a right-click on a server or a share in the sidebar, or in a
    /// window that shows one (`smb://server/share`). `HereContext.finder` leaves such a URL out, rightly (its path would read as a folder
    /// of this Mac), so the context has neither items nor a folder (FinderContext.swift:21-35). The menu is the whole folder menu anyway:
    /// the default terminal and editor, Open With, the agents, New File and Copy Path. `rh run` refuses each of them ("There is no folder
    /// or selection to act on."), and Copy Path, which the extension does itself, copies nothing and says nothing
    /// (FinderSyncExtension.swift:217-218). Only the presets mirror the refusal (ActionRegistry.swift:128-129). The extension adds to it:
    /// a context without items counts as a single folder there and is served the cached folder menu (FinderSyncExtension.swift:114-117).
    /// `rh menu` already refuses to preview a container or sidebar menu without a folder (Actions.swift:90-99). With nothing to act on,
    /// the menu should offer nothing that `rh run` refuses for want of a target.
    @Test func aMenuWithNothingToActOnOffersNothingThatRunRefusesForWantOfATarget() throws {
        let facts = reviewMachine()
        let config = Config(enabledAgents: ["claude"])
        let share = try #require(URL(string: "smb://server/share"))
        for kind in [FinderMenuKind.sidebar, .container, .toolbar] {
            let context = HereContext.finder(kind: kind, selected: [], targeted: share)
            try #require(context.items.isEmpty && context.container == nil)
            let ids = everyNode(MenuBuilder(config: config, facts: facts).build(for: context)).compactMap(\.actionID)
            let refused = ids.filter { id in
                guard let ref = ActionRef(parsing: id) else { return false }
                do {
                    _ = try Planner(config: config, facts: facts).plan(ref, context: context)
                    return false
                } catch {
                    return (error as? PlanError) == .noTarget
                }
            }
            #expect(refused.isEmpty, "\(kind.rawValue) menu with nothing to act on offers \(refused.count) entries that `rh run` refuses with \"There is no folder or selection to act on.\": \(refused)")
        }
    }


    /// The person keeps an app (`Foo.app`) or a package document (`Notes.rtfd`) in the Favorites of Finder's sidebar and right-clicks it
    /// there. Finder names the sidebar item as the menu's target, and `HereContext.finder` makes a sidebar target the container, the
    /// folder being viewed (FinderContext.swift:30-31); `HereContext.workingDirectory` keeps a container that is a package as the folder on
    /// purpose, for one the person opened with Show Package Contents (HereContext.swift:41-46). So the menu offers New File, and the click
    /// makes `untitled.txt` inside the app, which breaks its signature: what ADR 0008 fixed for a selected package
    /// (`NewFileOpeningTests.aSelectedPackageIsOneItemAndAnOpenedOneIsAFolder`), reached through the sidebar. Open in Terminal and the
    /// agents start inside the bundle as well. A package the sidebar names is one item, as a selected one is: if New File is offered, the
    /// file goes next to it.
    @Test func aPackageInTheSidebarIsOneItemAndGetsNoFileInsideIt() throws {
        let app = "/Applications/Foo.app"
        let facts = reviewMachine(directories: ["/Applications", app], packages: [app])
        var config = Config()
        config.newFile.then = .nothing
        let sidebar = HereContext.finder(kind: .sidebar, selected: [], targeted: URL(fileURLWithPath: app))
        let offered = everyNode(MenuBuilder(config: config, facts: facts).build(for: sidebar)).compactMap(\.actionID)
        guard offered.contains("new-file.txt") else { return }
        let plan = try Planner(config: config, facts: facts).plan(.newFile("txt"), context: sidebar)
        guard case .createFile(let made)? = plan.steps.first else {
            Issue.record("New File makes no file: \(plan.steps)")
            return
        }
        #expect(!made.path.hasPrefix(app + "/"), "the menu offers New File on a package in the sidebar, and the click makes \(made.path), inside the package")
        // Every action starts in the folder around it, as for a selected package: a terminal opens /Applications, not the inside of the app.
        #expect(sidebar.workingDirectory(facts: facts)?.path == "/Applications")
    }

    /// A config adds a preset of its own, under another id, with the title of a built-in one: "Review", or on a German Mac "Überprüfen",
    /// which is what the built-in Review is called there. The parser accepts it (ConfigBuilder+Presets.swift:26-75 holds the id to be
    /// unique, not the title), and the Agent Presets submenu has two lines "Review" that type two different prompts into the agent, with
    /// nothing to tell them apart. Two templates of one title do the same in New File. Apps, agents and an agent's start options are each
    /// held to a title of their own ("the menu tells them apart by their titles"), a start option even against every translation of a
    /// built-in title (ConfigBuilder+Agents.swift:98-112, 165-171); presets and templates are not.
    @Test func twoPresetsOrTwoTemplatesNeverShareATitleInOneSubmenu() throws {
        let file = "\(code)/a.swift"
        let facts = reviewMachine(files: [file])
        let oneFile = HereContext(origin: .items, items: [URL(fileURLWithPath: file)])
        for (language, title) in [("en", "Review"), ("de", "Überprüfen")] {
            let toml = "[general]\nagents = [\"claude\"]\n[[preset]]\nid = \"fix\"\ntitle = \"\(title)\"\nprompt = \"Fix the bugs in {files}.\"\n"
            let config = ConfigParser.parse(toml).config
            let menu = MenuBuilder(config: config, facts: facts, localizer: Localizer(languages: [language])).build(for: oneFile)
            let presets = try #require(submenu(holding: "preset.review", in: menu))
            #expect(titlesShownTwice(presets.children).isEmpty,
                    "\(language): the presets submenu shows \(presets.children.map { "\($0.title) (\($0.actionID ?? ""))" })")
        }
        let templates = "[[new_file.template]]\nid = \"note\"\ntitle = \"Note\"\nextension = \"md\"\n[[new_file.template]]\nid = \"plain\"\ntitle = \"Note\"\nextension = \"txt\"\n"
        let newFile = everyNode(MenuBuilder(config: ConfigParser.parse(templates).config, facts: facts).build(for: folderBackground))
            .filter { $0.actionID?.hasPrefix("new-file.") == true }
        #expect(titlesShownTwice(newFile).isEmpty, "New File shows \(newFile.map { "\($0.title) (\($0.actionID ?? ""))" })")
    }

    /// The setup window's menu editor offers under Add every action that can run and that `menu.items` does not list in those very words
    /// (MenuEditor.swift:81). Several of them are in the menu already through a group: "Open in Ghostty" (`open.terminal`,
    /// `open.terminal@ghostty`) through `open-terminal`, "Open in Visual Studio Code" (`open.editor`, `open.app.vscode`) through
    /// `open-editor`, "Claude Code Here" (`agent.claude`) through `agents`, and "Copy Path: Full Path" (`copy-path.absolute`), which the
    /// menu then titles "Copy Path" (MenuBuilder.swift:139-140) next to the "Copy Path" submenu. The person who adds one gets two lines
    /// that read the same; the parser's "listed twice" warning only sees two equal strings (ConfigBuilder+Menu.swift:20-24). An app added
    /// as a line of its own ("Open in Zed") also stays in Open With, which says it leaves out what the menu offers on a line of its own
    /// (MenuBuilder.swift:110-113), and a start option added so ("Claude Code: Continue") stays in More Agent Options, which "offers the
    /// other ways and never the same one twice" (DESIGN.md section 7; MenuBuilder.swift:124 knows only `agents` and `agent.<id>`).
    @Test func whatTheMenuEditorOffersToAddNeverMakesTwoLinesThatReadTheSame() {
        let facts = reviewMachine()
        let config = Config(enabledAgents: ["claude"])
        let state = MenuEditor.state(config: config, facts: facts, localizer: .english, context: HereContext(origin: .container, container: URL(fileURLWithPath: code)), inFile: nil)
        var sameTitle: [String] = []
        var submenuRepeats: [String] = []
        for choice in state.choices where choice.section != .group {
            var added = config
            added.menuItems = MenuBuilder.defaultItems + [choice.entry]
            let menu = MenuBuilder(config: added, facts: facts).build(for: folderBackground)
            let twice = titlesShownTwice(menu)
            if !twice.isEmpty { sameTitle.append("Add \"\(choice.title)\" (\(choice.entry)) -> \(twice)") }
            let ownLines = Set(menu.compactMap(\.actionID))
            for group in ["Open With", "More Agent Options"] {
                let inside = menu.first { $0.kind == .submenu && $0.title == group }.map { everyNode($0.children).compactMap(\.actionID) } ?? []
                if let repeated = inside.first(where: ownLines.contains) { submenuRepeats.append("\(group): \(repeated)") }
            }
        }
        #expect(sameTitle.isEmpty, "adding these from the menu editor gives the menu two lines of one title: \(sameTitle)")
        #expect(submenuRepeats.isEmpty, "a submenu repeats what the menu offers on a line of its own: \(submenuRepeats)")
    }

    /// Two files are selected and the menu names a template by its id (`new-file.md`, which the menu editor offers under Add). The New
    /// File group leaves itself out for several items ("a new file goes next to one item, or into a folder", MenuBuilder.swift:264-266), the
    /// entry named by id is offered, and its click makes the file next to the first item. The comment over named entries says they follow
    /// the groups' rules for the selection (MenuBuilder.swift:129-130).
    @Test func aTemplateNamedByItsIdFollowsTheNewFileRuleForSeveralItems() {
        let names = ["\(code)/a.swift", "\(code)/b.swift"]
        let facts = reviewMachine(files: names)
        let several = HereContext(origin: .items, items: names.map { URL(fileURLWithPath: $0) })
        let byGroup = everyNode(MenuBuilder(config: Config(menuItems: ["new-file"]), facts: facts).build(for: several)).compactMap(\.actionID)
        let byID = everyNode(MenuBuilder(config: Config(menuItems: ["new-file.md"]), facts: facts).build(for: several)).compactMap(\.actionID)
        #expect(byID.contains("new-file.md") == byGroup.contains("new-file.md"), "for two items, the group offers \(byGroup) and the entry named by id \(byID)")
    }

    /// `menu.items` lists the presets (`["presets"]`, or `["agents-more"]`, which holds them) and the menu is empty, with a file selected or
    /// for a folder alike, and `explain` has no note at all: a preset without an enabled agent is dropped before anything is said
    /// (MenuBuilder.swift:221). `explain` promises to say what the menu leaves out of the presets (MenuBuilder.swift:64-66).
    /// - No agent is enabled. No config warning says so; `rh config validate` warns "the Finder menu would be empty for a folder (`rh menu
    ///   --explain` lists each entry)" (ConfigStore.swift:100-104), `rh menu --explain` then prints the empty menu and "Nothing is left out of
    ///   this menu." (Actions.swift:107), and the doctor's row "empty for a folder: no entry is left with this config" has no reason under it
    ///   (Doctor.swift:270-273). `rh run preset.review` would say "No agent is enabled; list one in general.agents, or name an agent in the preset."
    /// - The one preset names an agent that is not enabled. The parser warns about that (ConfigBuilder+Presets.swift:50-52) and `rh run` would
    ///   run the preset; `rh menu --explain` still says "Nothing is left out of this menu." of an empty menu.
    @Test func anEmptyMenuOfPresetsSaysWhy() {
        let file = "\(code)/a.swift"
        let facts = reviewMachine(files: [file])
        let oneFile = HereContext(origin: .items, items: [URL(fileURLWithPath: file)])
        var agentNotEnabled = Config(enabledAgents: ["claude"], menuItems: ["presets"])
        agentNotEnabled.presets = [AgentPreset(id: "look", title: "Look", agent: "codex", prompt: "Look at {files}.")]
        let cases: [(String, Config)] = [
            ("presets, no agent enabled", Config(menuItems: ["presets"])),
            ("agents-more, no agent enabled", Config(menuItems: ["agents-more"])),
            ("presets, the preset's agent is not enabled", agentNotEnabled)
        ]
        for (label, config) in cases {
            let explained = MenuBuilder(config: config, facts: facts).explain(for: oneFile)
            #expect(!explained.menu.isEmpty || !explained.leftOut.isEmpty,
                    "\(label): the menu is empty and nothing says why: \"\(explained.emptyMenuSummary ?? "")\"")
        }
    }

    /// Six files and fifteen folders are selected. Before it looks at any item the menu counts them all, folders included, against the
    /// preset's `max_files` (ActionRegistry.swift:130; counting without looking is pinned by
    /// `PresetMenuTests.aMenuLooksAtNoItemWhenThereAreMoreItemsThanMaxFiles`), so it leaves the presets out, and the reason `rh menu
    /// --explain` gives is "Too many files are selected: 21. This preset takes at most 20 (max_files)." Six files are selected, and
    /// `rh run preset.review` on the same selection runs, on those six. The menu may keep its bound; what it says has to be true.
    @Test func whyAPresetIsLeftOutSaysHowManyFilesAreSelected() throws {
        let files = (1...6).map { "\(code)/f\($0).swift" }
        let folders = (1...15).map { "\(code)/d\($0)" }
        let facts = reviewMachine(directories: folders, files: files)
        let config = Config(enabledAgents: ["claude"])
        let selection = HereContext(origin: .items, items: (folders + files).map { URL(fileURLWithPath: $0) })
        let runs = (try? Planner(config: config, facts: facts).plan(.preset(id: "review", terminal: nil), context: selection)) != nil
        try #require(runs, "rh run preset.review runs on this selection")
        let explained = MenuBuilder(config: config, facts: facts).explain(for: selection)
        let offered = everyNode(explained.menu).compactMap(\.actionID).contains("preset.review")
        let said = explained.leftOut.map(\.line).filter { $0.contains("Review") }
        #expect(offered || !said.contains { $0.contains("Too many files are selected: 21") },
                "6 files and 15 folders are selected, `rh run preset.review` runs, and the menu says: \(said)")
    }

    /// Claude Code and Codex are both in the menu ("Claude Code Here", "Codex Here"). The Agent Presets submenu inside More Agent Options lists
    /// "Review", "Explain" and "Write Tests", which start Claude Code because it is first in `general.agents` (Config.swift:291-293); nothing in
    /// the line says so. The titles leave the agent out whenever the presets that fit all go to one agent (MenuBuilder.swift:227-229), even
    /// with two agents on offer around them; `rh actions` titles the same action "Claude Code: Review". (A judgment against a commented choice:
    /// the comment calls the name noise "with one" agent, meaning one among the presets.)
    @Test func aPresetSaysWhichAgentItStartsWhenSeveralAgentsAreInTheMenu() throws {
        let file = "\(code)/a.swift"
        let facts = reviewMachine(files: [file])
        let oneFile = HereContext(origin: .items, items: [URL(fileURLWithPath: file)])
        let menu = MenuBuilder(config: Config(enabledAgents: ["claude", "codex"]), facts: facts).build(for: oneFile)
        let topLevel = menu.map(\.title)
        try #require(topLevel.contains("Claude Code Here") && topLevel.contains("Codex Here"), "\(topLevel)")
        let presets = try #require(submenu(holding: "preset.review", in: menu))
        #expect(presets.children.allSatisfy { $0.title.contains("Claude Code") }, "with two agents in the menu the presets read \(presets.children.map(\.title))")
    }

    /// The menu names a preset with a terminal as well as without one (`preset.review@terminal` and `preset.review`, as `rh docs actions` and
    /// the parser allow; `menuAndServicesMayNamePresetsAndATypoIsReported` lists `preset.review@ghostty`). Both lines read "Claude Code:
    /// Review", one types into Ghostty and the other into Terminal. An agent entry that names a terminal says so ("Claude Code in
    /// Terminal", ActionRegistry.swift:206-215); a preset's title never takes the terminal it names (ActionRegistry.swift:141-162).
    @Test func aPresetNamedWithATerminalSaysWhichTerminal() throws {
        let file = "\(code)/a.swift"
        let facts = reviewMachine(files: [file])
        let oneFile = HereContext(origin: .items, items: [URL(fileURLWithPath: file)])
        let config = Config(enabledAgents: ["claude"], menuItems: ["preset.review", "preset.review@terminal"])
        let menu = MenuBuilder(config: config, facts: facts).build(for: oneFile)
        try #require(menu.compactMap(\.actionID) == ["preset.review", "preset.review@terminal"], "\(menu.map(\.title))")
        #expect(titlesShownTwice(menu).isEmpty, "\(menu.map { "\($0.title) (\($0.actionID ?? ""))" })")
    }

    /// On a Mac in Arabic, Persian, Hebrew or Urdu the menu writes a name into a right-to-left sentence as it is, without an isolate
    /// (Localizer.swift:69-77; ADR 0006 keeps isolates off for the menu, which "must not carry invisible marks", while these very titles start
    /// with a right-to-left mark of the catalog's own). The bidirectional algorithm then reorders a name that starts with digits, or starts or
    /// ends with punctuation: the default editor "010 Editor" (SweetScape's hex editor) is drawn "Editor 010" in "Open in 010 Editor", and
    /// "C#", "Notepad++" and ".NET CLI" are drawn "#C", "++Notepad" and "NET CLI.". Names of letters, spaces, digits at the end and brackets
    /// ("Claude (work)", "TextMate 2", "Code - OSS") come out right. Measured with CoreText for "Open in %@" and "%@ Here" in all four
    /// languages: with the value in an isolate (U+2068 … U+2069) each of these names is drawn in one piece.
    @Test(arguments: ["ar", "fa", "he", "ur"])
    func aNameInARightToLeftTitleIsDrawnInOnePiece(language: String) throws {
        let toml = "[general]\neditor = \"hex\"\n[[app]]\nid = \"hex\"\nname = \"010 Editor\"\nbundle_id = \"com.sweetscape.010Editor\"\nrole = \"editor\"\n"
        let parsed = ConfigParser.parse(toml)
        try #require(!parsed.hasErrors, "\(parsed.diagnostics.map(\.message))")
        let facts = reviewMachine(installed: ["com.apple.Terminal", "com.sweetscape.010Editor"])
        // The Finder menu and the window's picture of it isolate the names they draw (`Localizer.isolatingNames`).
        let menu = MenuBuilder(config: parsed.config, facts: facts, localizer: Localizer(languages: [language]).isolatingNames()).build(for: folderBackground)
        let title = try #require(menu.first { $0.actionID == "open.editor" }?.title)
        #expect(drawsInOnePiece("010 Editor", in: title), "\(language): \(title.debugDescription) draws the name out of order")
        // A title that becomes the name of a Service or a file carries no invisible mark of this kind (ADR 0006).
        let plain = try #require(MenuBuilder(config: parsed.config, facts: facts, localizer: Localizer(languages: [language])).build(for: folderBackground).first { $0.actionID == "open.editor" }?.title)
        #expect(!plain.unicodeScalars.contains { $0 == "\u{2068}" || $0 == "\u{2069}" })
    }
}
