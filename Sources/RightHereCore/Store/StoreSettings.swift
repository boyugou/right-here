import Foundation

/// What a person chose in the store edition. The app writes it, and the Finder extension reads it from the folder that the two share
/// (docs/decisions/0055). A value that is missing or that this version does not know is left out, so that the rest still counts.
public struct StoreSettings: Codable, Equatable, Sendable {
    /// An app the person added, by its bundle identifier.
    public struct App: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// A file of the person's that new files are copies of. The copy that is kept has the name `<id>.<fileExtension>`.
    public struct Template: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var fileExtension: String

        public init(id: String, title: String, fileExtension: String) {
            self.id = id
            self.title = title
            self.fileExtension = fileExtension
        }

        /// `nil` for a file whose copy would not say what it is, or whose name could lead out of the folder.
        public init?(copyOf file: URL, id: String = UUID().uuidString) {
            let title = file.deletingPathExtension().lastPathComponent
            self.init(id: id, title: title, fileExtension: file.pathExtension)
            guard isUsable else { return nil }
        }

        public var storedName: String { id + "." + fileExtension }

        var isUsable: Bool {
            StoreNewFileRequest.isTemplateID(id) && !title.isEmpty && !ShellQuoting.containsControlCharacter(title)
                && (1...20).contains(fileExtension.utf8.count) && fileExtension.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0)) }
        }
    }

    /// The app that has a line of its own in the Finder menu; `nil` is the first one that is installed.
    public var terminal: String?
    public var editor: String?
    public var apps: [App]
    /// Apps that are left out of the menu and the window.
    public var hidden: [String]
    public var templates: [Template]
    /// The agent that was asked last.
    public var agent: String?

    public init(terminal: String? = nil, editor: String? = nil, apps: [App] = [], hidden: [String] = [], templates: [Template] = [], agent: String? = nil) {
        self.terminal = terminal
        self.editor = editor
        self.apps = apps
        self.hidden = hidden
        self.templates = templates
        self.agent = agent
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ type: T.Type) -> T? { (try? values.decodeIfPresent(type, forKey: key)) ?? nil }
        self.init(terminal: read(.terminal, String.self), editor: read(.editor, String.self), apps: read(.apps, [App].self) ?? [],
                  hidden: read(.hidden, [String].self) ?? [], templates: (read(.templates, [Template].self) ?? []).filter(\.isUsable), agent: read(.agent, String.self))
    }
}
