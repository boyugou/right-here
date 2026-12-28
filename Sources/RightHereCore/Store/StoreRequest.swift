import Foundation

/// What the Finder extension of the store edition asks of its app, as a link that only this app opens. A link can come from anywhere, so it can suggest and
/// never act: the person saves in macOS's own panel, and sends what an agent is asked in the agent's window.
public enum StoreRequest: Equatable, Sendable {
    public static let scheme = "righthere-finder"

    /// Show the Save panel for a template, starting in a folder.
    case newFile(StoreNewFileRequest)
    /// Show the window.
    case window
    /// Do what the extension left under this number.
    case handover(UUID)

    public var url: URL? {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        switch self {
        case .newFile(let request):
            parts.host = "new-file"
            parts.path = "/" + request.templateID
            parts.queryItems = [URLQueryItem(name: "folder", value: request.directory.path)]
        case .window: parts.host = "window"
        case .handover(let id):
            parts.host = "handover"
            parts.path = "/" + id.uuidString
        }
        return parts.url
    }

    public init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme == Self.scheme,
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil else { return nil }
        switch parts.host {
        case "window" where parts.path.isEmpty && parts.query == nil: self = .window
        case "handover" where parts.query == nil:
            guard parts.path.hasPrefix("/"), let id = UUID(uuidString: String(parts.path.dropFirst())) else { return nil }
            self = .handover(id)
        case "new-file":
            guard parts.path.hasPrefix("/"), let items = parts.queryItems, items.count == 1,
                  items[0].name == "folder", let path = items[0].value,
                  path.utf8.first == UInt8(ascii: "/"), !path.hasPrefix("//"), !path.utf8.contains(0),
                  let request = StoreNewFileRequest(templateID: String(parts.path.dropFirst()), directory: URL(filePath: path, directoryHint: .isDirectory)) else { return nil }
            self = .newFile(request)
        default: return nil
        }
    }
}

/// A Finder request can suggest a template and a starting folder for the system Save panel.
/// Only the URL returned by that panel is a destination for writing.
public struct StoreNewFileRequest: Equatable, Sendable {
    /// Of a built-in template or of one of the person's own, which the app looks up.
    public let templateID: String
    public let directory: URL

    public init?(templateID: String, directory: URL) {
        guard Self.isTemplateID(templateID), directory.isLocalStoreItem, !directory.path.hasPrefix("//"), !directory.path.utf8.contains(0) else { return nil }
        self.templateID = templateID
        self.directory = URL(filePath: directory.path, directoryHint: .isDirectory)
    }

    static func isTemplateID(_ id: String) -> Bool {
        (1...64).contains(id.utf8.count) && id.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 == UInt8(ascii: "-") }
    }
}
