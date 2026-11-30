import Foundation

/// Formats available without inspecting the selected file or its enclosing repository.
public enum StorePathFormat: String, CaseIterable, Sendable {
    case absolute, name, shell, fileURL

    private var style: PathStyle {
        switch self {
        case .absolute: .absolute
        case .name: .name
        case .shell: .shellQuoted
        case .fileURL: .fileURL
        }
    }

    public func title(in localizer: Localizer) -> String { localizer.copyPath(style) }

    public func text(for urls: [URL]) -> String? {
        guard !urls.isEmpty, urls.allSatisfy(\.isLocalStoreItem) else { return nil }
        let paths = urls.map { $0.lexicallyNormalized.path }
        if self == .shell && paths.contains(where: ShellQuoting.containsControlCharacter) { return nil }
        return paths.map { path in
            switch self {
            case .absolute: path
            case .name: (path as NSString).lastPathComponent
            case .shell: PathRenderer.shellQuotedForAnyShell(path)
            case .fileURL: PathRenderer.fileURLString(path)
            }
        }.joined(separator: style.separator)
    }
}

extension URL {
    public var isLocalStoreItem: Bool {
        isFileURL && (host == nil || host == "" || host?.lowercased() == "localhost") && path.hasPrefix("/")
    }
}
