import AppKit
import RightHereCore

/// A sandbox-native destination accepts documents or a vendor URL. Its application is explicit,
/// so a different default handler cannot receive a project path.
public struct StoreDestination: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let application: URL
    let kind: Kind

    enum Kind: Sendable {
        case editor, files, terminal
        case agent(AgentDescriptor.Link)
    }

    @MainActor public static func installed() -> [Self] {
        let workspace = NSWorkspace.shared
        var result: [Self] = []
        for app in KnownApps.editors where ["vscode", "cursor", "zed", "xcode", "sublime", "textedit"].contains(app.id) {
            guard let url = app.bundleIDs.lazy.compactMap({ workspace.urlForApplication(withBundleIdentifier: $0) }).first else { continue }
            result.append(Self(id: app.id, title: app.name, symbol: "pencil.and.outline", application: url,
                               kind: app.id == "textedit" ? .files : .editor))
        }
        if let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            result.append(Self(id: "terminal", title: "Terminal", symbol: "terminal", application: url, kind: .terminal))
        }
        let localizer = Localizer.system
        let agents = [
            ("claude-link", "com.anthropic.claude-code-url-handler", KnownAgents.claude.terminalLink, localizer.render(.menuAgentLink("Claude Code"))),
            ("claude-desktop", "com.anthropic.claudefordesktop", KnownAgents.claude.desktopLink, localizer.render(.menuAgentDesktop("Claude"))),
            ("codex-desktop", "com.openai.codex", KnownAgents.codex.desktopLink, localizer.render(.menuAgentDesktop("Codex")))
        ]
        for (id, bundleID, link, title) in agents {
            guard let link, let url = URL(string: Planner.expand(link, directory: URL(fileURLWithPath: "/"), prompt: "")),
                  let app = workspace.urlsForApplications(toOpen: url).first(where: { Bundle(url: $0)?.bundleIdentifier == bundleID }) else { continue }
            result.append(Self(id: id, title: title, symbol: "arrow.up.forward.app", application: app, kind: .agent(link)))
        }
        return result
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
        let documents: [URL]
        switch kind {
        case .editor, .files:
            documents = urls
        case .terminal, .agent:
            // hasDirectoryPath is only a presentation hint. Recheck the actual item at dispatch.
            let folder = urls[0].resolvingSymlinksInPath()
            let facts = LiveSystemFacts()
            let context = HereContext(origin: .container, container: folder)
            guard context.workingDirectory(facts: facts)?.path == folder.lexicallyNormalized.path,
                  facts.isDirectory(folder) == true, !facts.isPackage(folder) else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            if case .agent(let link) = kind {
                guard let url = URL(string: Planner.expand(link, directory: folder, prompt: "")) else { throw CocoaError(.fileReadInvalidFileName) }
                documents = [url]
            } else {
                documents = [folder]
            }
        }
        return documents
    }

    @MainActor public func open(_ urls: [URL]) async throws {
        let documents = try documents(for: urls)
        _ = try await NSWorkspace.shared.open(documents, withApplicationAt: application, configuration: .init())
    }
}
