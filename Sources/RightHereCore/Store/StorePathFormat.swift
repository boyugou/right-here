import Foundation

/// The forms the store edition copies a path in. Its Markdown link goes to the file where it is, since the note can be in another place than the project.
public enum StorePathFormat: String, CaseIterable, Sendable {
    case absolute, tilde, project, name, parent, shell, fileURL, markdown, mention

    private var style: PathStyle {
        switch self {
        case .absolute: .absolute
        case .tilde: .tilde
        case .project: .gitRelative
        case .name: .name
        case .parent: .parent
        case .shell: .shellQuoted
        case .fileURL: .fileURL
        case .markdown: .markdownLink
        case .mention: .aiMention
        }
    }

    public func title(in localizer: Localizer) -> String { localizer.copyPath(style) }

    /// `nil` when there is nothing to copy, or `refusal` says why not.
    public func text(for urls: [URL], facts: any SystemFacts) -> String? {
        guard !urls.isEmpty, urls.allSatisfy(\.isLocalStoreItem), refusal(for: urls, facts: facts) == nil else { return nil }
        let renderer = PathRenderer(facts: facts)
        return urls.map { url in
            let path = url.lexicallyNormalized.path
            switch self {
            case .absolute: return path
            case .tilde, .project, .mention: return renderer.render(url, style: style)
            case .name: return (path as NSString).lastPathComponent
            case .parent: return (path as NSString).deletingLastPathComponent
            case .shell: return PathRenderer.shellQuotedForAnyShell(path)
            case .fileURL: return PathRenderer.fileURLString(path)
            case .markdown:
                // The note may live anywhere. An absolute file URL keeps its destination after pasting.
                let label = PathRenderer.markdownText((path as NSString).lastPathComponent.withControlCharactersEscaped)
                return "[\(label)](<\(PathRenderer.fileURLString(path))>)"
            }
        }.joined(separator: style.separator)
    }

    /// A shell form and a mention are pasted where a control character is a key press, and an agent can read a mention as another file.
    public func refusal(for urls: [URL], facts: any SystemFacts) -> LocalizedMessage? {
        PathRenderer(facts: facts).refusal(for: urls, style: style)
    }
}

extension URL {
    public var isLocalStoreItem: Bool {
        isFileURL && (host == nil || host == "" || host?.lowercased() == "localhost") && path.utf8.first == UInt8(ascii: "/")
    }
}
