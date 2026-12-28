import Foundation
import RightHereCore
import Security

/// Where the store edition keeps what a person chose and the templates they added: a folder that its app and its Finder extension share
/// (docs/decisions/0055). The extension writes nothing there but what it leaves for the app.
public struct StoreLibrary: Sendable {
    /// The most a template may hold. A larger file is not a form that new ones start from.
    public static let largestTemplate = 50 << 20

    /// The file with this name cannot be a template: a folder, a name without an extension, or too large.
    public struct NotATemplate: LocalizedFailure, Equatable {
        public let name: String
        public var sentences: [LocalizedMessage] { [.storeTemplateRefused(name.jsonQuoted, "50 MB")] }
    }

    private let folder: URL
    private var settingsFile: URL { folder.appending(path: "settings.json") }
    /// The bookmarks that the app leaves for the extension (`StoreFolders`).
    var sharedFolders: URL { folder.appending(path: "folders.json") }
    private var handover: URL { folder.appending(path: "handover.json") }
    private var templates: URL { folder.appending(path: "Templates", directoryHint: .isDirectory) }

    public init(folder: URL) { self.folder = folder }

    /// The shared folder, or without one the app's own, which the extension cannot read: its menu then has what is installed, in the order it comes in.
    public static let shared: StoreLibrary = {
        if let group = groupIdentifier, let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return StoreLibrary(folder: folder.appending(path: "Library/Application Support", directoryHint: .isDirectory))
        }
        return StoreLibrary(folder: URL.applicationSupportDirectory)
    }()

    /// The group this program was signed for. Its name starts with the identifier of the developer's team, which is written nowhere in the source.
    private static var groupIdentifier: String? {
        guard let task = SecTaskCreateFromSelf(nil) else { return nil }
        return (SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String])?.first
    }

    /// Nothing chosen yet, or a file that cannot be read, is the same as an empty one.
    public func settings() -> StoreSettings {
        guard let data = try? Data(contentsOf: settingsFile), data.count < 1 << 20 else { return StoreSettings() }
        return (try? JSONDecoder().decode(StoreSettings.self, from: data)) ?? StoreSettings()
    }

    public func save(_ settings: StoreSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(settings).write(to: settingsFile, options: .atomic)
    }

    /// Leaves word for the app. Only the last one counts, since a person waits for what they chose last.
    public func leave(_ handover: StoreHandover) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(handover).write(to: self.handover, options: .atomic)
    }

    /// What was left under this number, once.
    public func take(_ id: UUID) -> StoreHandover? {
        guard let data = try? Data(contentsOf: handover), data.count < 32 << 20, let left = try? JSONDecoder().decode(StoreHandover.self, from: data),
              left.id == id, !left.items.isEmpty, left.items.allSatisfy(\.isLocalStoreItem) else { return nil }
        do { try FileManager.default.removeItem(at: handover) } catch { return nil }
        return left
    }

    /// Keeps a copy of the file, so that a change of it or its removal does not change what new files start with.
    public func addTemplate(_ file: URL) throws -> StoreSettings.Template {
        let name = file.lastPathComponent
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let template = StoreSettings.Template(copyOf: file) else { throw NotATemplate(name: name) }
        guard let size = values.fileSize, size <= Self.largestTemplate else { throw NotATemplate(name: name) }
        try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: true)
        // The contents alone: a copy of the file would bring its tags, its dates and the mark of a download with it.
        try Data(contentsOf: file).write(to: templates.appending(path: template.storedName), options: .withoutOverwriting)
        return template
    }

    public func contents(of template: StoreSettings.Template) throws -> Data {
        try Data(contentsOf: templates.appending(path: template.storedName))
    }

    public func removeTemplate(_ template: StoreSettings.Template) throws {
        try FileManager.default.removeItem(at: templates.appending(path: template.storedName))
    }
}
