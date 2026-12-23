import Foundation

/// A published version of the direct edition, as the file `release.json` of the release describes it.
///
/// The addresses are made here from the version and never taken from the file, so one that somebody changed can name another version of Right Here and no other
/// file. What is downloaded is trusted for its signature alone (`UpdateInstaller`).
public struct AppRelease: Sendable, Equatable {
    /// Three numbers, such as `1.5.0`.
    public var version: String
    /// What changed, as Markdown.
    public var notes: String
    /// The oldest macOS it runs on, when the release says so.
    public var minimumSystem: AppVersion?
    /// The size of the disk image in bytes.
    public var size: Int

    public init(version: String, notes: String = "", minimumSystem: AppVersion? = nil, size: Int) {
        self.version = version
        self.notes = notes
        self.minimumSystem = minimumSystem
        self.size = size
    }

    public static let repository = "boyugou/right-here"
    /// The disk image is about 15 MB. One that says it is larger than this is not downloaded.
    public static let largestImage = 200 << 20
    static let longestNotes = 20_000

    /// A file of the newest release. GitHub's API says the same, but it answers one network address only 60 times an hour, and an office or a proxy shares one
    /// (docs/decisions/0043).
    public static var latestURL: URL { url("https://github.com/\(repository)/releases/latest/download/release.json") }
    public var imageName: String { "Right-Here-\(version).dmg" }
    public var imageURL: URL { Self.url("https://github.com/\(Self.repository)/releases/download/v\(version)/\(imageName)") }
    public var pageURL: URL { Self.url("https://github.com/\(Self.repository)/releases/tag/v\(version)") }

    private static func url(_ text: String) -> URL { URL(string: text) ?? URL(fileURLWithPath: "/") }

    /// Whether `text` is the version of a release: three numbers and nothing else, since it becomes a part of an address, of a path and of a line of the Finder menu.
    public static func isVersion(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { part in
            (1...4).contains(part.count) && part.allSatisfy { $0.isASCII && $0.isNumber } && (part.count == 1 || part.first != "0")
        }
    }

    /// Whether `version` is a release newer than `running`.
    public static func isNewer(_ version: String, than running: String) -> Bool {
        guard isVersion(version), let offered = AppVersion(version), let current = AppVersion(running) else { return false }
        return current < offered
    }

    /// The release that `release.json` describes, or `nil` when it is none that can be installed.
    public init?(description data: Data) {
        guard let answer = try? JSONDecoder().decode(Description.self, from: data), Self.isVersion(answer.version),
              (1...Self.largestImage).contains(answer.size) else { return nil }
        self.init(version: answer.version, notes: String(answer.notes.prefix(Self.longestNotes)).trimmingCharacters(in: .whitespacesAndNewlines),
                  minimumSystem: answer.macos.flatMap { AppVersion($0) }, size: answer.size)
    }

    /// `release.json`. `script/publish_release.sh` writes it.
    private struct Description: Decodable {
        var version: String
        var notes: String
        var macos: String?
        var size: Int
    }
}
