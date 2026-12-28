import Foundation
import RightHereCore

/// The folders whose git repositories the store edition may read. The sandbox opens a folder only after the person chose it in macOS's own panel, and the bookmark
/// that is kept here opens it again the next time (docs/decisions/0055).
public struct StoreFolders: Sendable {
    private static let key = "repositoryFolders"
    /// Any thread may use the defaults (Apple's documentation of `UserDefaults`), which the compiler does not know.
    private nonisolated(unsafe) let defaults: UserDefaults
    private let options: (create: URL.BookmarkCreationOptions, resolve: URL.BookmarkResolutionOptions)

    /// - Parameter sandboxed: Whether bookmarks carry the permission. A program outside the sandbox, such as a test, cannot make those.
    public init(defaults: UserDefaults = .standard, sandboxed: Bool = true) {
        self.defaults = defaults
        options = sandboxed ? ([.withSecurityScope, .securityScopeAllowOnlyReadAccess], .withSecurityScope) : ([], [])
    }

    private var bookmarks: [Data] {
        get { defaults.array(forKey: Self.key)?.compactMap { $0 as? Data } ?? [] }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }

    private func resolve(_ bookmark: Data) -> URL? {
        var isStale = false
        // Without a question to mount a disk that is not there.
        return try? URL(resolvingBookmarkData: bookmark, options: options.resolve.union([.withoutUI, .withoutMounting]), relativeTo: nil, bookmarkDataIsStale: &isStale)
    }

    /// The folders that can still be found, in the order they were chosen.
    public var all: [URL] { bookmarks.compactMap(resolve) }

    /// Keeps the folder. One that is inside it needs no place of its own any more.
    public func add(_ folder: URL) throws {
        let bookmark = try folder.bookmarkData(options: options.create)
        bookmarks = bookmarks.filter { kept in resolve(kept).map { !Self.contains(folder, $0) } ?? true } + [bookmark]
    }

    public func remove(_ folder: URL) {
        bookmarks = bookmarks.filter { resolve($0)?.lexicallyNormalized.path != folder.lexicallyNormalized.path }
    }

    /// Runs `body` while every folder that was chosen may be read.
    public func whileOpen<T>(_ body: () throws -> T) rethrows -> T {
        let opened = all.filter { $0.startAccessingSecurityScopedResource() }
        defer { opened.forEach { $0.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    /// Whether `item` is `folder` or in it.
    public static func contains(_ folder: URL, _ item: URL) -> Bool {
        let folder = folder.resolvingSymlinksInPath().pathComponents
        return item.resolvingSymlinksInPath().pathComponents.starts(with: folder)
    }
}
