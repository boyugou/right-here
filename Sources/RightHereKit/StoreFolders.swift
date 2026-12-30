import Foundation
import RightHereCore
import Synchronization

/// The folders that the store edition may open. The sandbox opens a folder only after the person chose it in macOS's own panel, and no item that Finder shows its
/// extension comes with a permission (docs/decisions/0055). The app shows the panel and keeps a bookmark, which opens the folder again the next time. A bookmark that
/// keeps a permission works only in the program that made it, so the app also leaves a plain one of each folder in the shared folder. The extension opens the folder with
/// that and makes its own.
public struct StoreFolders: Sendable {
    /// An item that this program may not open. macOS hands another app only what the program that sends it may open itself.
    public struct Closed: LocalizedFailure, Equatable {
        public let item: URL
        public var sentences: [LocalizedMessage] { [.storeFolderClosed(item.lastPathComponent)] }
    }

    private struct Bookmark: Codable, Equatable {
        let path: String
        let data: Data
    }

    // Startup refresh and an edit can overlap in the app. The extension can also refresh
    // its own bookmarks both on launch and when an item is clicked.
    private static let updates = Mutex(())
    private static let limit = 1 << 20
    private static let key = "folders"
    /// Any thread may use the defaults (Apple's documentation of `UserDefaults`), which the compiler does not know.
    private nonisolated(unsafe) let defaults: UserDefaults
    private let shared: URL
    private let options: (create: URL.BookmarkCreationOptions, resolve: URL.BookmarkResolutionOptions)

    /// - Parameter library: Has the folder that app and extension share.
    /// - Parameter sandboxed: Whether bookmarks carry the permission. A program outside the sandbox, such as a test, cannot make those.
    public init(defaults: UserDefaults = .standard, library: StoreLibrary, sandboxed: Bool = true) {
        self.defaults = defaults
        shared = library.sharedFolders
        // With the permission to write: an editor in a sandbox of its own can save a file only when the program that hands it over could.
        options = sandboxed ? (.withSecurityScope, .withSecurityScope) : ([], [])
    }

    private var kept: [Bookmark] {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Bookmark].self, from: $0) } ?? [] }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.key) }
    }

    private static func resolve(_ bookmark: Bookmark, _ options: URL.BookmarkResolutionOptions, isStale: UnsafeMutablePointer<Bool>? = nil) -> URL? {
        var stale = false
        defer { isStale?.pointee = stale }
        // Without a question to mount a disk that is not there.
        return try? URL(resolvingBookmarkData: bookmark.data, options: options.union([.withoutUI, .withoutMounting]), relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    /// The folders that can still be found, in the order they were chosen.
    public var all: [URL] { kept.compactMap { Self.resolve($0, options.resolve) } }

    /// Runs `body` while every folder that was chosen is open.
    public func whileOpen<T>(_ body: () throws -> T) rethrows -> T {
        let opened = all.filter { $0.startAccessingSecurityScopedResource() }
        defer { opened.forEach { $0.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    @MainActor public func whileOpen<T>(_ body: @MainActor () async throws -> T) async rethrows -> T {
        let opened = all.filter { $0.startAccessingSecurityScopedResource() }
        defer { opened.forEach { $0.stopAccessingSecurityScopedResource() } }
        return try await body()
    }

    // MARK: In the app

    /// Keeps the folder. One that is inside it needs no place of its own any more.
    public func add(_ folder: URL) throws {
        let bookmark = Bookmark(path: folder.path, data: try folder.bookmarkData(options: options.create))
        try Self.updates.withLock { _ in
            let others = kept.filter { old in
                Self.resolve(old, options.resolve).map { !Self.contains(folder, $0) } ?? (old.path != folder.path)
            }
            try publish(others + [bookmark])
        }
    }

    public func remove(_ folder: URL) throws {
        try Self.updates.withLock { _ in
            try publish(kept.filter { Self.resolve($0, options.resolve)?.lexicallyNormalized.path != folder.lexicallyNormalized.path })
        }
    }

    /// Refresh the plain bookmarks when the app starts. An offline volume keeps its place in the private list.
    public func share() throws {
        try Self.updates.withLock { _ in try publish(kept) }
    }

    /// Update the extension before committing an edit locally. If the write fails, Settings
    /// must not say that access was revoked when the extension can still use it.
    private func publish(_ bookmarks: [Bookmark]) throws {
        var current: [Bookmark] = []
        var plain: [Bookmark] = []
        for old in bookmarks {
            var stale = false
            guard let folder = Self.resolve(old, options.resolve, isStale: &stale) else {
                current.append(old)
                continue
            }
            let opened = folder.startAccessingSecurityScopedResource()
            defer { if opened { folder.stopAccessingSecurityScopedResource() } }
            if stale || folder.path != old.path {
                current.append(Bookmark(path: folder.path, data: try folder.bookmarkData(options: options.create)))
            } else {
                current.append(old)
            }
            plain.append(Bookmark(path: folder.path, data: try folder.bookmarkData()))
        }
        let data = try JSONEncoder().encode(plain)
        guard data.count <= Self.limit else { throw CocoaError(.fileWriteOutOfSpace) }
        try FileManager.default.createDirectory(at: shared.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: shared, options: .atomic)
        if current != kept { kept = current }
    }

    // MARK: In the extension

    /// Takes over what the app left: the folders that are new to this program, and none that the person removed.
    public func adopt() {
        Self.updates.withLock { _ in adoptCurrentList() }
    }

    private func adoptCurrentList() {
        guard case .data(let data) = BoundedRead.read(shared, limit: Self.limit),
              let left = try? JSONDecoder().decode([Bookmark].self, from: data) else {
            if !kept.isEmpty { kept = [] }
            return
        }
        let own = kept
        let adopted = left.compactMap { bookmark -> Bookmark? in
            if let old = own.first(where: { $0.path == bookmark.path }),
               let resolved = Self.resolve(old, options.resolve), resolved.path == bookmark.path { return old }
            guard let folder = Self.resolve(bookmark, []), let data = try? folder.bookmarkData(options: options.create) else { return nil }
            return Bookmark(path: folder.path, data: data)
        }
        if adopted != own { kept = adopted }
    }

    // MARK: Items

    /// Whether this program may read the item now. macOS may ask the person first, as for the Documents folder.
    public static func mayOpen(_ item: URL) -> Bool {
        let descriptor = open(item.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }

    /// Whether `item` is `folder` or in it.
    public static func contains(_ folder: URL, _ item: URL) -> Bool {
        let folder = folder.resolvingSymlinksInPath().pathComponents
        return item.resolvingSymlinksInPath().pathComponents.starts(with: folder)
    }

    /// Start with the requested folder or the file's parent. A broader grant is an explicit choice.
    public static func suggestion(for item: URL) -> URL {
        item.hasDirectoryPath ? item : item.deletingLastPathComponent()
    }
}
