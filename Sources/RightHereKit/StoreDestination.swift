import AppKit
import Foundation
import RightHereCore

/// Installed apps that can receive documents or folders through Launch Services.
public struct StoreDestination: Identifiable, Sendable {
    public let id: String
    public let title: String
    /// Without where it opens, for a button that is about one folder anyway: "Claude Code" for "Claude Code in Last-Used Terminal".
    public let name: String
    public let application: URL
    public let bundleID: String
    let kind: Kind

    enum Kind: Sendable {
        case editor, files, terminal(AppDescriptor)
        case agent(AgentDescriptor.Link)
    }

    public var icon: Icon { StoreAgent.icon(of: bundleID) }

    public enum Role: Sendable { case terminal, editor, agent }

    public var role: Role {
        switch kind {
        case .editor, .files: .editor
        case .terminal: .terminal
        case .agent: .agent
        }
    }

    /// The terminals that open a window in a folder they are handed, or have a link for it. WezTerm, kitty and Alacritty take the folder as an argument of their
    /// command, which a sandboxed app cannot pass.
    private static let terminals = ["terminal", "ghostty", "iterm", "warp", "cmux"]
    /// They open the files they are handed, and no folder.
    private static let onlyFiles = ["textedit", "typora"]

    /// - Parameter includingHidden: Also the apps that the person left out of the menu, for the list where they are chosen.
    public static func installed(settings: StoreSettings = StoreSettings(), facts: any SystemFacts, localizer: Localizer, includingHidden: Bool = false) -> [Self] {
        let terminals = Self.terminals.compactMap(KnownApps.terminal(id:)).compactMap { app in
            find(app, facts: facts) { .init(id: app.id, title: app.name, name: app.name, application: $1, bundleID: $0, kind: .terminal(app)) }
        }
        let editors = KnownApps.editors.compactMap { app in
            find(app, facts: facts) {
                .init(id: app.id, title: app.name, name: app.name, application: $1, bundleID: $0, kind: onlyFiles.contains(app.id) ? .files : .editor)
            }
        }
        let known = Set((terminals + editors).map { $0.bundleID.lowercased() })
        let own = settings.apps.filter { !known.contains($0.id.lowercased()) }.compactMap { app -> Self? in
            // An app that says it runs shell scripts is handed a folder and never a file, which it would run.
            let descriptor = AppDescriptor(id: app.id, name: app.name, bundleIDs: [app.id], role: facts.runsShellScripts(bundleID: app.id) ? .terminal : .general)
            return find(descriptor, facts: facts) {
                .init(id: app.id, title: app.name, name: app.name, application: $1, bundleID: $0,
                      kind: descriptor.role == .terminal ? .terminal(descriptor) : .editor)
            }
        }
        let agents = StoreAgent.installed().map { agent in
            Self(id: agent.id, title: agent.title(localizer), name: agent.name, application: agent.application, bundleID: agent.bundleID,
                 kind: .agent(agent.link))
        }
        return (terminals + editors + own + agents).filter { includingHidden || !settings.hidden.contains($0.id) }
    }

    private static func find(_ app: AppDescriptor, facts: any SystemFacts, _ make: (String, URL) -> Self) -> Self? {
        guard let id = app.installedBundleID(facts: facts), let url = facts.applicationURL(bundleID: id) else { return nil }
        return make(id, url)
    }

    public func accepts(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty, urls.allSatisfy(\.isLocalStoreItem) else { return false }
        switch kind {
        case .editor: return true
        case .files: return urls.allSatisfy { !$0.hasDirectoryPath }
        case .terminal, .agent: return urls.count == 1 && urls[0].hasDirectoryPath
        }
    }

    func documents(for urls: [URL]) throws -> [URL] {
        guard accepts(urls) else { throw CocoaError(.fileReadUnsupportedScheme) }
        switch kind {
        case .editor, .files:
            return urls
        case .terminal(let app):
            let folder = try folder(urls[0])
            let steps = try TerminalAdapters.adapter(for: app).steps(for: TerminalSession(directory: folder), bundleID: bundleID, facts: LiveSystemFacts())
            // Its folder, or its link with the folder in it. Any other step would start a command, which the sandbox does not allow.
            guard steps.count == 1, case .open(let step) = steps[0] else { throw CocoaError(.featureUnsupported) }
            return try step.targets.map { target in
                guard target.hasPrefix("/") else {
                    guard let link = URL(string: target) else { throw CocoaError(.fileReadInvalidFileName) }
                    return link
                }
                return folder
            }
        case .agent(let link):
            guard let url = URL(string: Planner.expand(link, directory: try folder(urls[0]), prompt: "")) else { throw CocoaError(.fileReadInvalidFileName) }
            return [url]
        }
    }

    /// `hasDirectoryPath` is only a presentation hint. The actual item is checked again when it is handed over.
    private func folder(_ url: URL) throws -> URL {
        let folder = url.resolvingSymlinksInPath()
        let facts = LiveSystemFacts()
        let context = HereContext(origin: .container, container: folder)
        guard context.workingDirectory(facts: facts)?.path == folder.lexicallyNormalized.path,
              facts.isDirectory(folder) == true, !facts.isPackage(folder) else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        return folder
    }

    /// Opens the items while the folders that the person chose are open.
    /// - Throws: `StoreFolders.Closed` for an item that is in none of them, before macOS shows a message about it. A link needs no folder.
    @MainActor public func open(_ urls: [URL], with folders: StoreFolders) async throws {
        let documents = try documents(for: urls)
        let application = application
        try await folders.whileOpen {
            // macOS may ask the person about the Documents folder here, and the program answers Finder meanwhile.
            let closed = await Task.detached { documents.first { $0.isFileURL && !StoreFolders.mayOpen($0) } }.value
            if let closed { throw StoreFolders.Closed(item: closed) }
            _ = try await NSWorkspace.shared.open(documents, withApplicationAt: application, configuration: .init())
        }
    }
}

/// An agent that can be asked through its own link: the handler of Claude Code's command, or a desktop app.
public struct StoreAgent: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let application: URL
    let bundleID: String
    let link: AgentDescriptor.Link
    private let isDesktop: Bool

    public var icon: Icon { Self.icon(of: bundleID) }

    private static let commandHandler = "com.anthropic.claude-code-url-handler"
    /// The app that answers to the link of Claude Code has no icon of its own.
    static func icon(of bundleID: String) -> Icon { bundleID == commandHandler ? .symbol("terminal") : .app(bundleID) }

    /// "Claude Code in Last-Used Terminal", "Codex in Desktop App".
    public func title(_ localizer: Localizer) -> String { localizer.render(isDesktop ? .menuAgentDesktop(name) : .menuAgentLink(name)) }

    /// Those whose own app answers to the link. Another app that claims the scheme is not handed what a person asks.
    public static func installed() -> [Self] {
        let known: [(String, String, String, AgentDescriptor.Link?, Bool)] = [
            ("claude-link", "Claude Code", commandHandler, KnownAgents.claude.terminalLink, false),
            ("claude-desktop", "Claude", "com.anthropic.claudefordesktop", KnownAgents.claude.desktopLink, true),
            ("codex-desktop", "Codex", "com.openai.codex", KnownAgents.codex.desktopLink, true)
        ]
        return known.compactMap { id, name, bundleID, link, isDesktop in
            guard let link, let url = URL(string: Planner.expand(link, directory: URL(fileURLWithPath: "/"), prompt: "")),
                  let app = NSWorkspace.shared.urlsForApplications(toOpen: url).first(where: { Bundle(url: $0)?.bundleIdentifier == bundleID }) else { return nil }
            return Self(id: id, name: name, application: app, bundleID: bundleID, link: link, isDesktop: isDesktop)
        }
    }

    /// Opens the agent with the request filled in. It is the person who sends it, there.
    @MainActor public func ask(_ request: String, about items: [URL]) async throws(AgentLinkRequest.Refusal) {
        let facts = LiveSystemFacts()
        guard let folder = Self.folder(of: items, facts: facts) else { throw .nothingAsked }
        let url = try AgentLinkRequest.url(link, of: name, asking: request, about: items, in: folder, facts: facts).get()
        do { _ = try await NSWorkspace.shared.open([url], withApplicationAt: application, configuration: .init()) } catch { throw .notOpened(name) }
    }

    /// Where the agent starts: the one folder that is selected, else the folder of the first item.
    static func folder(of items: [URL], facts: any SystemFacts) -> URL? {
        guard let first = items.first else { return nil }
        if let folder = HereContext(origin: .items, items: items).workingDirectory(facts: facts) { return folder }
        // The sandbox may show nothing of an item, and its name is enough here.
        return items.count == 1 && first.hasDirectoryPath ? first : first.deletingLastPathComponent()
    }
}
