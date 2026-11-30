import Foundation

/// Formats available without inspecting the selected file or its enclosing repository.
public enum StorePathFormat: String, CaseIterable, Sendable {
    case absolute, name, parent, shell, fileURL, markdown

    private var style: PathStyle {
        switch self {
        case .absolute: .absolute
        case .name: .name
        case .parent: .parent
        case .shell: .shellQuoted
        case .fileURL: .fileURL
        case .markdown: .markdownLink
        }
    }

    public func title(in localizer: Localizer) -> String { localizer.copyPath(style) }

    public func text(for urls: [URL]) -> String? {
        guard !urls.isEmpty, urls.allSatisfy(\.isLocalStoreItem) else { return nil }
        let paths = urls.map { $0.lexicallyNormalized.path }
        if self == .shell && paths.contains(where: ShellQuoting.containsControlCharacter) { return nil }
        return paths.map { path in
            switch self {
            case .absolute: return path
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
}

extension URL {
    public var isLocalStoreItem: Bool {
        isFileURL && (host == nil || host == "" || host?.lowercased() == "localhost") && path.utf8.first == UInt8(ascii: "/")
    }
}
