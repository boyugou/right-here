import Foundation

/// A published version of the direct edition, as GitHub describes the release.
///
/// The addresses are made here from the version and never taken from the answer, so an answer that somebody changed can name another version of Right Here and no other
/// file. What is downloaded is trusted for its signature alone (`UpdateInstaller`).
public struct AppRelease: Sendable, Equatable {
    /// Three numbers, such as `1.5.0`.
    public var version: String
    /// What changed, as Markdown, without the lines that every release ends with.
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
    /// `script/publish_release.sh` writes this comment, which GitHub does not show, between the changes and the lines on how to update: `<!-- right-here macos=15.0 -->`.
    static let marker = "<!-- right-here"

    public static var latestURL: URL { url("https://api.github.com/repos/\(repository)/releases/latest") }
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

    /// The release in GitHub's answer, or `nil` when it is none that can be installed: a draft, a tag of another form, a release whose disk image is not there (yet).
    public init?(gitHubAnswer data: Data) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), answer.draft != true, answer.prerelease != true,
              answer.tag_name.hasPrefix("v") else { return nil }
        let version = String(answer.tag_name.dropFirst())
        guard Self.isVersion(version) else { return nil }
        self.init(version: version, size: 0)
        guard let image = answer.assets.first(where: { $0.name == imageName }), (1...Self.largestImage).contains(image.size) else { return nil }
        size = image.size
        let body = (answer.body ?? "").replacingOccurrences(of: "\r\n", with: "\n")
        let marker = body.range(of: Self.marker)
        notes = String(body[..<(marker?.lowerBound ?? body.endIndex)].prefix(Self.longestNotes)).trimmingCharacters(in: .whitespacesAndNewlines)
        minimumSystem = marker.flatMap { Self.system(in: body[$0.upperBound...]) }
    }

    private static func system(in text: Substring) -> AppVersion? {
        guard let end = text.range(of: "-->") else { return nil }
        let word = text[..<end.lowerBound].split(separator: " ").first { $0.hasPrefix("macos=") }
        return word.flatMap { AppVersion(String($0.dropFirst("macos=".count))) }
    }

    /// The parts of GitHub's answer that are read.
    private struct Answer: Decodable {
        struct Asset: Decodable {
            var name: String
            var size: Int
        }

        var tag_name: String
        var draft: Bool?
        var prerelease: Bool?
        var body: String?
        var assets: [Asset]
    }
}
