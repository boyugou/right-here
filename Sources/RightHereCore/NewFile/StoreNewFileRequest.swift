import Foundation

/// A Finder request can suggest a template and a starting folder for the system Save panel.
/// Only the URL returned by that panel is a destination for writing.
public struct StoreNewFileRequest: Equatable, Sendable {
    public static let scheme = "righthere-finder"
    public let template: NewFileTemplate
    public let directory: URL

    public init?(templateID: String, directory: URL) {
        guard let template = NewFileTemplate.builtIn.first(where: { $0.id == templateID }),
              directory.isLocalStoreItem, !directory.path.hasPrefix("//"), !directory.path.utf8.contains(0) else { return nil }
        self.template = template
        self.directory = URL(filePath: directory.path, directoryHint: .isDirectory)
    }

    public var url: URL? {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = "new-file"
        parts.path = "/" + template.id
        parts.queryItems = [URLQueryItem(name: "folder", value: directory.path)]
        return parts.url
    }

    public init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == Self.scheme, parts.host == "new-file",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              parts.path.hasPrefix("/"), let items = parts.queryItems, items.count == 1,
              items[0].name == "folder", let path = items[0].value,
              path.utf8.first == UInt8(ascii: "/"), !path.hasPrefix("//"), !path.utf8.contains(0) else { return nil }
        self.init(templateID: String(parts.path.dropFirst()), directory: URL(filePath: path, directoryHint: .isDirectory))
    }
}
