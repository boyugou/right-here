import AppIntents
import AppKit
import RightHereCore
import RightHereKit
import UniformTypeIdentifiers

// Actions for Shortcuts and Spotlight. What they are called is read by the system by key from this app's bundle: titles, descriptions and parameter names from
// `AppIntents.xcstrings` (each resource names its table, written out because the build reads these initializers statically), the forms of a path from
// `Localizable.xcstrings`.

struct IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    var text: String
    var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: text) }

    static func because(_ error: any Error) -> Self {
        let localizer = Localizer.system
        return Self(text: localizer.render(.intentFailed(localizer.describe(error)), isolatingValues: true))
    }

    static func because(_ reason: LocalizedMessage) -> Self {
        let localizer = Localizer.system
        return Self(text: localizer.render(.intentFailed(localizer.render(reason)), isolatingValues: true))
    }
}

private func locations(of files: [IntentFile]) throws -> [URL] {
    try files.map { file in
        guard let url = file.fileURL, url.isLocalStoreItem else { throw IntentFailure.because(.intentNoFileLocation) }
        return url
    }
}

struct CopyPathIntent: AppIntent {
    static let title = LocalizedStringResource("intent.copyPath.title", defaultValue: "Copy Path", table: "AppIntents")
    static let description = IntentDescription(LocalizedStringResource("intent.copyPath.description", defaultValue: "Copies the path of a file or folder to the clipboard.", table: "AppIntents"))

    @Parameter(title: LocalizedStringResource("intent.param.item", defaultValue: "File or Folder", table: "AppIntents"), supportedContentTypes: [.item])
    var item: [IntentFile]

    @Parameter(title: LocalizedStringResource("intent.param.style", defaultValue: "Path Style", table: "AppIntents"), default: .absolute)
    var style: PathStyleChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Copy \(\.$style) of \(\.$item)", table: "AppIntents")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let urls = try locations(of: item)
        let facts = LiveSystemFacts()
        if let refusal = style.format.refusal(for: urls, facts: facts) { throw IntentFailure.because(refusal.escapingValues()) }
        guard let text = style.format.text(for: urls, facts: facts) else { throw IntentFailure.because(.intentNoFileLocation) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        return .result(value: text, dialog: IntentDialog(stringLiteral: Localizer.system.string(.intentCopied)))
    }
}

struct OpenInTerminalIntent: AppIntent {
    static let title = LocalizedStringResource("intent.openTerminal.title", defaultValue: "Open in Terminal", table: "AppIntents")
    static let description = IntentDescription(LocalizedStringResource("intent.openTerminal.description", defaultValue: "Opens a folder in your terminal app.", table: "AppIntents"))

    @Parameter(title: LocalizedStringResource("intent.param.folder", defaultValue: "Folder", table: "AppIntents"), supportedContentTypes: [.folder])
    var folder: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$folder) in your terminal", table: "AppIntents")
    }

    @MainActor func perform() async throws -> some IntentResult {
        let settings = StoreLibrary.shared.settings()
        let apps = StoreDestination.installed(settings: settings, facts: LiveSystemFacts(), localizer: .system)
        guard let terminal = StoreMenu.defaultTerminal(settings, apps) else { throw IntentFailure.because(.appFixTerminalWindow) }
        // The person says that it is a folder by choosing it for this parameter. The terminal's own check reads the disk.
        let urls = try locations(of: [folder]).map { URL(filePath: $0.path, directoryHint: .isDirectory) }
        do { try await terminal.open(urls, with: StoreFolders(library: .shared)) } catch { throw IntentFailure.because(error) }
        return .result()
    }
}

struct AskAgentIntent: AppIntent {
    static let title = LocalizedStringResource("intent.askAgent.title", defaultValue: "Ask an Agent", table: "AppIntents")
    static let description = IntentDescription(LocalizedStringResource("intent.askAgent.description", defaultValue: "Opens an AI agent with your request and the names of the items filled in. You send it there.", table: "AppIntents"))

    @Parameter(title: LocalizedStringResource("intent.param.agent", defaultValue: "Agent", table: "AppIntents"))
    var agent: AgentEntity

    @Parameter(title: LocalizedStringResource("intent.param.item", defaultValue: "File or Folder", table: "AppIntents"), supportedContentTypes: [.item])
    var item: [IntentFile]

    @Parameter(title: LocalizedStringResource("intent.param.prompt", defaultValue: "Prompt", table: "AppIntents"))
    var prompt: String

    static var parameterSummary: some ParameterSummary {
        Summary("Ask \(\.$agent) about \(\.$item)", table: "AppIntents") { \.$prompt }
    }

    @MainActor func perform() async throws -> some IntentResult {
        let urls = try locations(of: item)
        guard let installed = StoreAgent.installed().first(where: { $0.id == agent.id }) else { throw IntentFailure.because(.storeNotOpened(agent.name)) }
        do { try await installed.ask(prompt, about: urls) } catch { throw IntentFailure.because(error) }
        return .result()
    }
}

struct NewFileIntent: AppIntent {
    static let title = LocalizedStringResource("intent.newFile.title", defaultValue: "Create New File", table: "AppIntents")
    static let description = IntentDescription(LocalizedStringResource("intent.makeFile.description", defaultValue: "Makes a new file from a template. Use the Save File action after it to choose where it goes.", table: "AppIntents"))

    @Parameter(title: LocalizedStringResource("intent.param.template", defaultValue: "Template", table: "AppIntents"))
    var template: TemplateEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Create \(\.$template)", table: "AppIntents")
    }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let library = StoreLibrary.shared
        do {
            guard let document = try StoreDocument(id: template.id, settings: library.settings(), library: library, localizer: .system) else { throw CocoaError(.fileNoSuchFile) }
            return .result(value: IntentFile(data: document.contents, filename: document.name + "." + document.fileExtension, type: UTType(filenameExtension: document.fileExtension)))
        } catch {
            throw IntentFailure.because(error)
        }
    }
}

// MARK: Entities

struct AgentEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("intent.type.agent", defaultValue: "AI Agent", table: "AppIntents"))
    static let defaultQuery = AgentQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: LocalizedStringResource(stringLiteral: name))
    }
}

struct AgentQuery: EntityQuery {
    func suggestedEntities() async throws -> [AgentEntity] {
        StoreAgent.installed().map { AgentEntity(id: $0.id, name: $0.title(.system)) }
    }

    func entities(for identifiers: [String]) async throws -> [AgentEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }
}

struct TemplateEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("intent.type.template", defaultValue: "File Template", table: "AppIntents"))
    static let defaultQuery = TemplateQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: LocalizedStringResource(stringLiteral: name))
    }
}

struct TemplateQuery: EntityQuery {
    func suggestedEntities() async throws -> [TemplateEntity] {
        NewFileTemplate.builtIn.map { TemplateEntity(id: $0.id, name: $0.localizedTitle(.system)) }
            + StoreLibrary.shared.settings().templates.map { TemplateEntity(id: $0.id, name: $0.title) }
    }

    func entities(for identifiers: [String]) async throws -> [TemplateEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }
}

enum PathStyleChoice: String, AppEnum {
    case absolute, tilde, project, name, parent, shell, fileURL, markdown, mention

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: LocalizedStringResource("intent.type.pathStyle", defaultValue: "Path Style", table: "AppIntents"))
    static let caseDisplayRepresentations: [PathStyleChoice: DisplayRepresentation] = [
        .absolute: DisplayRepresentation(title: LocalizedStringResource("copyPath.absolute", defaultValue: "Full Path")),
        .tilde: DisplayRepresentation(title: LocalizedStringResource("copyPath.tilde", defaultValue: "Path from Home (~)")),
        .project: DisplayRepresentation(title: LocalizedStringResource("copyPath.gitRelative", defaultValue: "Path from Git Root")),
        .name: DisplayRepresentation(title: LocalizedStringResource("copyPath.name", defaultValue: "File Name")),
        .parent: DisplayRepresentation(title: LocalizedStringResource("copyPath.parent", defaultValue: "Parent Folder Path")),
        .shell: DisplayRepresentation(title: LocalizedStringResource("copyPath.shellQuoted", defaultValue: "Quoted Path")),
        .fileURL: DisplayRepresentation(title: LocalizedStringResource("copyPath.fileURL", defaultValue: "File URL")),
        .markdown: DisplayRepresentation(title: LocalizedStringResource("copyPath.markdownLink", defaultValue: "Markdown Link")),
        .mention: DisplayRepresentation(title: LocalizedStringResource("copyPath.aiMention", defaultValue: "@ Mention for AI"))
    ]

    /// Stops the build when a form is added there and not here.
    var format: StorePathFormat {
        switch self {
        case .absolute: .absolute
        case .tilde: .tilde
        case .project: .project
        case .name: .name
        case .parent: .parent
        case .shell: .shell
        case .fileURL: .fileURL
        case .markdown: .markdown
        case .mention: .mention
        }
    }
}
