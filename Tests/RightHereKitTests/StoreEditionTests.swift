import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

struct StoreEditionTests {
    private let facts = LiveSystemFacts()

    private func destination(_ kind: StoreDestination.Kind, id: String = "fixture") -> StoreDestination {
        StoreDestination(id: id, title: id, name: id, application: URL(filePath: "/app"), bundleID: "com.example.fixture", kind: kind)
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test(arguments: ["terminal", "ghostty", "iterm", "cmux", "warp"])
    func terminalRechecksTheItemBeforeDispatch(_ id: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "notes.command")
        try Data().write(to: file)
        let disguised = folder.appending(path: "shortcut", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(atPath: disguised.path, withDestinationPath: file.path)
        let package = folder.appending(path: "Example.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
        let terminal = destination(.terminal(try #require(KnownApps.terminal(id: id))))
        let handed = try #require(terminal.documents(for: [folder]).first)
        if id == "warp" {
            #expect(handed.scheme == "warp" && handed.absoluteString.removingPercentEncoding?.hasSuffix(folder.resolvingSymlinksInPath().path) == true)
        } else {
            #expect(handed.path == folder.resolvingSymlinksInPath().path)
        }
        for path in [file, disguised, package] {
            let reportedFolder = URL(fileURLWithPath: path.path, isDirectory: true)
            #expect(throws: (any Error).self) { try terminal.documents(for: [reportedFolder]) }
        }
        #expect(throws: (any Error).self) { try terminal.documents(for: [folder, file]) }
    }

    @Test("A terminal that needs an argument of its command is not offered", arguments: ["wezterm", "kitty", "alacritty"])
    func terminalsWithACommand(_ id: String) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let terminal = destination(.terminal(try #require(KnownApps.terminal(id: id))))
        #expect(throws: (any Error).self) { try terminal.documents(for: [folder]) }
        let everything = mac(installed: Set(KnownApps.all.flatMap(\.bundleIDs)))
        #expect(!StoreDestination.installed(facts: everything, localizer: .english).contains { $0.id == id })
    }

    @Test func editorPreservesURLsAndShellCopyRejectsControls() throws {
        let files = [URL(filePath: "/tmp/Field Notes.md"), URL(filePath: "/tmp/second & third")]
        #expect(try destination(.editor).documents(for: files) == files)
        #expect(StorePathFormat.name.text(for: files, facts: facts) == "Field Notes.md\nsecond & third")
        #expect(StorePathFormat.shell.text(for: files, facts: facts) == "'/tmp/Field Notes.md' '/tmp/second & third'")
        let broken = [URL(filePath: "/tmp/line\nbreak")]
        #expect(StorePathFormat.shell.text(for: broken, facts: facts) == nil && StorePathFormat.shell.refusal(for: broken, facts: facts) != nil)
        #expect(StorePathFormat.mention.text(for: broken, facts: facts) == nil && StorePathFormat.mention.refusal(for: broken, facts: facts) != nil)
        let remote = try #require(URL(string: "file://server/tmp/path"))
        #expect(StorePathFormat.absolute.text(for: [remote], facts: facts) == nil)
        #expect(!destination(.editor).accepts([remote]))
        #expect(!destination(.editor).accepts([]))
        #expect(!destination(.files).accepts([URL(filePath: "/tmp/", directoryHint: .isDirectory)]))
    }

    @Test func pathsFromHomeAndFromTheProject() throws {
        let project = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: project) }
        try FileManager.default.createDirectory(at: project.appending(path: ".git"), withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: project.appending(path: "Field Notes"), withIntermediateDirectories: false)
        let file = project.appending(path: "Field Notes/a.md")
        try Data().write(to: file)
        #expect(StorePathFormat.project.text(for: [file], facts: facts) == "Field Notes/a.md")
        #expect(StorePathFormat.mention.text(for: [file, project], facts: facts) == "@\"Field Notes/a.md\" @\".\"")
        #expect(StorePathFormat.tilde.text(for: [facts.homeDirectory.appending(path: "a/b.md")], facts: facts) == "~/a/b.md")
    }

    @Test func copiedMarkdownLinksKeepLocalDestinationsAndSelectionOrder() throws {
        let files = ["/tmp/Review [2] #1).md", "/work/a\nb%.md"].map { URL(filePath: $0, directoryHint: .notDirectory) }
        let markdown = try #require(StorePathFormat.markdown.text(for: files, facts: facts))
        let links = markdown.components(separatedBy: "\n")
        #expect(links.count == files.count)
        #expect(links.first?.hasPrefix(#"[Review \[2\] #1).md](<"#) == true)
        #expect(links.last?.hasPrefix(#"[a\\nb%.md](<"#) == true)
        for (link, file) in zip(links, files) {
            let parsed = try AttributedString(markdown: link)
            let url = try #require(parsed.link)
            #expect(url.isFileURL && url.path == file.path)
        }
        #expect(StorePathFormat.parent.text(for: files, facts: facts) == "/tmp\n/work")
        #expect(StorePathFormat.parent.text(for: [URL(filePath: "/")], facts: facts) == "/")
    }

    @Test func agentReceivesOneDirectoryQueryValue() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appending(path: "R&D #3?mode=edit", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let link = try #require(KnownAgents.codex.desktopLink)
        let url = try #require(destination(.agent(link)).documents(for: [project]).first)
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "codex")
        #expect(parts.queryItems == [URLQueryItem(name: "path", value: project.resolvingSymlinksInPath().path)])
    }

    // MARK: Which apps

    @Test func installedAppsAndTheOnesAPersonAddsOrHides() {
        let machine = mac(installed: ["com.apple.Terminal", "com.apple.TextEdit", "dev.zed.Zed-Preview", "com.example.notes", "com.example.console"], shells: ["com.example.console"])
        var settings = StoreSettings(apps: [.init(id: "com.example.notes", name: "Notes"), .init(id: "com.example.console", name: "Console"), .init(id: "com.example.gone", name: "Gone"),
                                            .init(id: "com.apple.terminal", name: "Terminal again")])
        func apps(all: Bool = false) -> [StoreDestination] {
            StoreDestination.installed(settings: settings, facts: machine, localizer: .english, includingHidden: all).filter { $0.role != .agent }
        }
        #expect(apps().map(\.title) == ["Terminal", "Zed", "TextEdit", "Notes", "Console"])
        // An app that says it runs scripts is handed folders only.
        let file = URL(filePath: "/tmp/run.sh", directoryHint: .notDirectory)
        #expect(apps().filter { $0.accepts([file]) }.map(\.title) == ["Zed", "TextEdit", "Notes"])
        settings.hidden = ["zed", "com.example.notes"]
        #expect(apps().map(\.title) == ["Terminal", "TextEdit", "Console"])
        #expect(apps(all: true).count == 5)
    }

    // MARK: The menu

    private var destinations: [StoreDestination] {
        [destination(.terminal(KnownApps.terminals[1]), id: "terminal"), destination(.terminal(KnownApps.terminals[0]), id: "ghostty"),
         destination(.editor, id: "zed"), destination(.editor, id: "vscode"), destination(.files, id: "textedit"),
         destination(.agent(.init(template: "claude://code/new?folder={dir}")), id: "claude-desktop")]
    }

    private func menu(_ urls: [URL], _ settings: StoreSettings = StoreSettings(), _ apps: [StoreDestination]? = nil) -> [String] {
        func flat(_ lines: [StoreMenu.Line], _ prefix: String) -> [String] {
            lines.flatMap { line -> [String] in
                switch line {
                case .action(let id, _, _):
                    #expect(StoreMenu.Action(id: id)?.id == id)
                    return [prefix + id]
                case .submenu(let title, _, let lines): return flat(lines, prefix + title + " > ")
                }
            }
        }
        return flat(StoreMenu.lines(for: urls, settings: settings, destinations: apps ?? destinations, productName: "Right Here", localizer: .english), "")
    }

    @Test func theDefaultAppsHaveLinesOfTheirOwn() {
        let folder = URL(filePath: "/tmp/project", directoryHint: .isDirectory)
        let lines = menu([folder])
        #expect(Array(lines.prefix(6)) == ["open.terminal", "open.vscode", "Open With > open.ghostty", "Open With > open.zed", "Open With > open.claude-desktop", "ask"])
        #expect(lines.last == "window")
        #expect(Array(menu([folder], StoreSettings(terminal: "ghostty", editor: "zed")).prefix(3)) == ["open.ghostty", "open.zed", "Open With > open.terminal"])
        // A chosen app that is gone leaves the line to the next one.
        #expect(menu([folder], StoreSettings(terminal: "warp", editor: "nova")).prefix(2) == ["open.terminal", "open.vscode"])
    }

    @Test func aFileHasNoTerminalAndASelectionNoNewFile() {
        let files = ["/tmp/a.md", "/tmp/b.md"].map { URL(filePath: $0, directoryHint: .notDirectory) }
        #expect(Array(menu(files).prefix(4)) == ["open.vscode", "Open With > open.zed", "Open With > open.textedit", "ask"])
        #expect(!menu(files).contains { $0.hasPrefix("New File") })
        let own = StoreSettings(templates: [.init(id: "A-1", title: "Report", fileExtension: "docx")])
        #expect(menu([files[0]], own).filter { $0.hasPrefix("New File") } == NewFileTemplate.builtIn.map { "New File > new-file." + $0.id } + ["New File > new-file.A-1"])
        #expect(menu([files[0]], StoreSettings(), []).allSatisfy { !$0.contains("open.") && $0 != "ask" })
        #expect(menu([]).isEmpty)
    }

    @Test func theLineOfTheWindowIsLeftToTheServiceWhereThatIsShown() {
        func last(_ name: String?) -> StoreMenu.Line? {
            StoreMenu.lines(for: [URL(filePath: "/tmp/a.md")], settings: StoreSettings(), destinations: [], productName: name, localizer: .english).last
        }
        #expect(last("App") == .action(id: "window", title: "App…", icon: .symbol("macwindow")))
        guard case .submenu("Copy Path", _, _) = last(nil) else { Issue.record("another last line"); return }
    }

    @Test func theMenuShowsTheIconsOfAppsAndOfKindsOfFiles() {
        func icon(_ bundleID: String) -> Icon {
            StoreDestination(id: "a", title: "A", name: "A", application: URL(filePath: "/app"), bundleID: bundleID, kind: .editor).icon
        }
        #expect(icon("com.apple.dt.Xcode") == .app("com.apple.dt.Xcode"))
        #expect(icon("com.anthropic.claude-code-url-handler") == .symbol("terminal"))
        let settings = StoreSettings(templates: [.init(id: "A-1", title: "Report", fileExtension: "docx")])
        let lines = StoreMenu.lines(for: [URL(filePath: "/tmp/a.md", directoryHint: .notDirectory)], settings: settings, destinations: [], productName: "App", localizer: .english)
        #expect(lines.contains { if case .submenu(_, _, let templates) = $0 { templates.last == .action(id: "new-file.A-1", title: "Report", icon: .fileType("docx")) } else { false } })
    }

    // MARK: Asking an agent

    private let project = URL(filePath: "/work/site", directoryHint: .isDirectory)
    private let link = AgentDescriptor.Link(template: "claude://code/new?folder={dir}", promptParameter: "q", promptLimit: 70)

    private func ask(_ request: String, _ names: [String] = []) -> Result<URL, AgentLinkRequest.Refusal> {
        AgentLinkRequest.url(link, of: "Claude", asking: request, about: names.map { project.appending(path: $0) }, in: project, facts: mac())
    }

    @Test func aRequestIsOneValueOfTheLink() throws {
        let url = try ask("Compare these & say\nwhich is newer?&folder=/etc", ["a.md", "R&D #1.md"]).get()
        let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(parts.queryItems == [URLQueryItem(name: "folder", value: "/work/site"),
                                     URLQueryItem(name: "q", value: "Compare these & say\nwhich is newer?&folder=/etc @a.md \"R&D #1.md\"")])
        // The folder the agent starts in needs no name.
        #expect(try URLComponents(url: AgentLinkRequest.url(link, of: "Claude", asking: "Tidy up", about: [project], in: project, facts: mac()).get(), resolvingAgainstBaseURL: false)?
            .queryItems?.last?.value == "Tidy up")
    }

    @Test func whatIsRefusedAndWhy() {
        func why(_ request: String, _ names: [String] = []) -> AgentLinkRequest.Refusal? {
            if case .failure(let refusal) = ask(request, names) { refusal } else { nil }
        }
        #expect(why(" \n") == .nothingAsked)
        #expect(why(String(repeating: "a", count: 71)) == .tooLong("Claude", 70))
        #expect(why(String(repeating: "a", count: 70)) == nil)
        #expect(why("Read\u{1B}[2J") == .misleading && why("Read\u{202E}this") == .misleading && why("Read\tthis") == nil)
        #expect(why("Read", ["a\u{202E}b.md"]) == .item("a\u{202E}b.md", .hiddenCharacter))
        #expect(why("Read", (0...AgentRequest.maxItems).map { "\($0)" }) == .tooManyItems(AgentRequest.maxItems + 1))
        for refusal in [AgentLinkRequest.Refusal.nothingAsked, .tooManyItems(3), .tooLong("Claude", 60), .misleading, .item("a\u{202E}b", .hiddenCharacter), .notOpened("Claude")] {
            let text = refusal.text(in: .english)
            #expect(!text.isEmpty && !text.contains("%") && !text.unicodeScalars.contains("\u{202E}"))
        }
    }

    @Test func theLinksThatAreBuiltInTakeARequest() {
        for link in [KnownAgents.claude.terminalLink, KnownAgents.claude.desktopLink, KnownAgents.codex.desktopLink] { #expect(link?.promptParameter != nil) }
    }
}

/// A Mac with the named apps, and nothing on its disk.
private func mac(installed: Set<String> = [], shells: Set<String> = []) -> FakeSystemFacts {
    var facts = FakeSystemFacts(applications: Dictionary(uniqueKeysWithValues: installed.map { ($0, URL(filePath: "/Applications/\($0).app")) }))
    facts.shellApps = shells
    return facts
}
