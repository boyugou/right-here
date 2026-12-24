import Foundation

/// The forms a path can be copied in.
public enum PathStyle: String, Sendable, Codable, CaseIterable {
    /// `/Users/me/project/a b.txt`
    case absolute
    /// `~/project/a b.txt` (absolute outside the home directory)
    case tilde
    /// `src/a.txt`, relative to the git root (absolute outside a repository)
    case gitRelative = "git-relative"
    /// `a b.txt`
    case name
    /// The folder holding the item.
    case parent
    /// Backslash-escaped, ready to paste into a shell: `/Users/me/project/a\ b.txt`
    case shellEscaped = "shell-escaped"
    /// Single-quoted, `'/Users/me/project/a b.txt'` (backslash-escaped instead when the path has a backslash), with a `!`
    /// written `'\!'`. It reads the same in every shell, whichever one the person uses: they may paste it into an ssh session.
    case shellQuoted = "shell-quoted"
    /// `file:///Users/me/project/a%20b.txt`
    case fileURL = "file-url"
    /// `@src/a.txt`, the form AI coding agents read as a file reference.
    case aiMention = "ai-mention"
    /// `[a.txt](src/a.txt)`
    case markdownLink = "markdown-link"

    /// How several items are joined: shell words and mentions sit on one line, the rest one per line.
    public var separator: String {
        switch self {
        case .shellEscaped, .shellQuoted, .aiMention: return " "
        default: return "\n"
        }
    }
}

/// What keeps an AI agent from reading a mention as the item it names (`PathRenderer.mentionProblem`).
public enum MentionProblem: Error, Sendable, Equatable {
    /// A line break or another control character, a key press where the mention is pasted.
    case controlCharacter
    /// A character that shows nothing or changes how the text reads.
    case hiddenCharacter
    /// The mention needs a backslash: its name has one, or a quote that a quoted mention would have to escape.
    case escape
    /// The agent would read another item: a `#` in the name, or white space at either end of the path.
    case misread

    /// The sentence that follows the one naming the item.
    var aboutAName: LocalizedMessage {
        switch self {
        case .controlCharacter: .refusalNameControlCharacter
        case .hiddenCharacter: .refusalNameMisleadingCharacter
        case .escape: .refusalNameBackslash
        case .misread: .refusalNameMentionMisread
        }
    }
}

public struct PathRenderer: Sendable {
    private let facts: any SystemFacts

    public init(facts: any SystemFacts) {
        self.facts = facts
    }

    /// - Parameter base: A known working directory. Mentions are then relative to it (or absolute
    ///   outside it), because that is where the agent that reads them will run.
    public func render(_ urls: [URL], style: PathStyle, relativeTo base: URL? = nil) -> String {
        urls.map { render($0, style: style, relativeTo: base) }.joined(separator: style.separator)
    }

    public func render(_ url: URL, style: PathStyle, relativeTo base: URL? = nil) -> String {
        let url = url.lexicallyNormalized
        let path = facts.onDiskPath(url)
        let name = (path as NSString).lastPathComponent
        switch style {
        case .absolute:
            return path
        case .tilde:
            return tildePath(url, path: path)
        case .gitRelative:
            return projectPath(url, path: path)
        case .name:
            return name
        case .parent:
            return (path as NSString).deletingLastPathComponent
        case .shellEscaped:
            return ShellQuoting.backslashEscape(path)
        case .shellQuoted:
            return Self.shellQuotedForAnyShell(path)
        case .fileURL:
            return Self.fileURLString(path)
        case .aiMention:
            return Self.mention(mentionPath(url, path: path, relativeTo: base))
        case .markdownLink:
            return "[\(Self.markdownText(name))](\(Self.markdownDestination(projectPath(url, path: path))))"
        }
    }

    /// A `file://` URL spelled from the on-disk path, percent-encoded the way `URL` does it.
    static func fileURLString(_ path: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: ";?#")
        return "file://" + (path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path)
    }

    /// A path relative to some folder, with the on-disk spelling of its trailing names: the last components of the
    /// full on-disk `path`, as many as the relative path has. A path that climbs out (`..`) is left as it is.
    private static func onDiskRelative(_ relative: String?, path: String) -> String? {
        guard let relative else { return nil }
        let parts = (relative as NSString).pathComponents
        let stored = (path as NSString).pathComponents.dropFirst()
        guard !parts.isEmpty, !parts.contains(".."), !parts.contains("."), parts.count <= stored.count else { return relative }
        return stored.suffix(parts.count).joined(separator: "/")
    }

    /// The path a mention names: relative to `base` when there is one (where the agent that reads it runs), else to the git root, else absolute.
    private func mentionPath(_ url: URL, path: String, relativeTo base: URL?) -> String {
        guard let base else { return projectPath(url, path: path) }
        return Self.onDiskRelative(PathMath.relativePath(from: base, to: url), path: path) ?? path
    }

    /// Why these paths cannot be copied in `style`, or `nil`: the Finder extension, `rh run` and the Shortcuts action ask it before they copy.
    ///
    /// A shell form and a mention are pasted where a control character is a key press. A terminal reads Control-C or Return in a paste before the shell does,
    /// whatever the quoting and with bracketed paste too (measured in eight shells: a name with them ran a command), so a name with one is refused. A mention is
    /// also refused when an agent would not read it as that item (`mentionProblem`).
    public func refusal(for urls: [URL], style: PathStyle) -> LocalizedMessage? {
        guard style == .shellEscaped || style == .shellQuoted || style == .aiMention else { return nil }
        for url in urls {
            let name = url.lastPathComponent.jsonQuoted
            guard style == .aiMention else {
                if ShellQuoting.containsControlCharacter(render(url, style: style)) { return .refusalCopyPathControlCharacter(name) }
                continue
            }
            switch mentionProblem(url) {
            case .controlCharacter?: return .refusalCopyPathControlCharacter(name)
            case .hiddenCharacter?: return .refusalCopyPathHiddenCharacter(name)
            case .escape?: return .refusalCopyPathMentionEscape(name)
            case .misread?: return .refusalCopyPathMentionMisread(name)
            case nil: continue
            }
        }
        return nil
    }

    /// What Copy Path puts on the clipboard. It is made where the action was chosen, in the Finder extension and in the panel, since `rh` is handed only the first
    /// items of a large selection.
    public enum PathCopy: Sendable, Equatable {
        case text(String)
        /// Nothing is copied. The context holds only the item that is to blame: `rh`, whose alert says why, gets that one however many come before it.
        case refused(HereContext, LocalizedMessage)
    }

    /// - Returns: `nil` when there is nothing to copy the path of.
    public func copy(_ context: HereContext, style: PathStyle) -> PathCopy? {
        let targets = context.pathTargets
        guard !targets.isEmpty else { return nil }
        for target in targets {
            if let refusal = refusal(for: [target], style: style) { return .refused(HereContext(origin: context.origin, items: [target]), refusal) }
        }
        return .text(render(targets, style: style))
    }

    /// What keeps an AI agent from reading the mention of `url` (relative to `base`, as `render` writes it) as that item, or `nil`. A name with a character
    /// the person cannot see would carry text they never read. The rest is how Claude Code 2.1.323 reads a mention (ADR 0012; other agents are not verified):
    /// a quoted mention runs to the next quote, with no escapes, so one that needs a backslash names another item; a `#` starts the lines of a file
    /// (`a.md#L3`), so `@docs/C#.md` attaches `docs/C`, quoted or not; and the path is trimmed of white space before it is looked up.
    public func mentionProblem(_ url: URL, relativeTo base: URL? = nil) -> MentionProblem? {
        let path = mentionPath(url.lexicallyNormalized, path: facts.onDiskPath(url.lexicallyNormalized), relativeTo: base)
        let text = Self.mention(path)
        if ShellQuoting.containsControlCharacter(text) { return .controlCharacter }
        if text.hasMisleadingCharacter() { return .hiddenCharacter }
        if text.unicodeScalars.contains("\\") { return .escape }
        let scalars = path.unicodeScalars
        if scalars.contains("#") || scalars.first?.properties.isWhitespace == true || scalars.last?.properties.isWhitespace == true { return .misread }
        return nil
    }

    /// How a request to an agent names `url`: its mention, or its path in quotes when an agent would take the mention for another item (`"docs/C#.md"`). The agent then
    /// opens the file itself. The other problems stay: they are about characters that cannot be typed or seen.
    func named(_ url: URL, relativeTo base: URL) -> Result<String, MentionProblem> {
        switch mentionProblem(url, relativeTo: base) {
        case nil: return .success(render(url, style: .aiMention, relativeTo: base))
        case .misread?:
            let path = mentionPath(url.lexicallyNormalized, path: facts.onDiskPath(url.lexicallyNormalized), relativeTo: base)
            return path.unicodeScalars.contains("\"") ? .failure(.misread) : .success("\"\(path)\"")
        case let problem?: return .failure(problem)
        }
    }

    /// POSIX single quotes read identically in sh, bash, zsh and fish unless the text has a backslash (fish takes one
    /// inside single quotes as an escape, so `\'` ends the quoting in the others and not in fish); a backslash-escaped
    /// word reads identically everywhere. csh and tcsh expand `!` even inside single quotes (`!#:1:t` brought back the
    /// quote of an earlier word and ended the quoting), so a `!` is written `'\!'`, as a typed word is. The form follows
    /// the text and never the person's login shell: this text is pasted somewhere, and not necessarily into that shell.
    static func shellQuotedForAnyShell(_ path: String) -> String {
        path.unicodeScalars.contains("\\") ? ShellQuoting.backslashEscape(path) : ShellQuoting.quotePasted(path)
    }

    private func tildePath(_ url: URL, path: String) -> String {
        let home = facts.onDiskPath(facts.homeDirectory)
        if path == home { return "~" }
        // Scalars again: a combining mark right after the slash would hide it from a Character-level prefix test.
        let scalars = path.unicodeScalars
        if scalars.starts(with: (home + "/").unicodeScalars) {
            return "~" + String(String.UnicodeScalarView(scalars.dropFirst(home.unicodeScalars.count)))
        }
        return path
    }

    private func projectPath(_ url: URL, path: String) -> String {
        guard let root = facts.gitRoot(containing: url) else { return path }
        return Self.onDiskRelative(PathMath.relativePath(from: root, to: url), path: path) ?? path
    }

    /// `@path`, or `@"path"` when an agent would read less of it unquoted: Claude Code ends an unquoted mention at white space and cuts it back to its
    /// last ASCII letter, digit or underscore (`@lib/c++` attaches `lib/c`, `@docs/設計` the folder `docs`, and `@資料` nothing), and reads `@"draft"` as
    /// the quoted name `draft`. Inside the quotes a quote or backslash is escaped, so no name can end the mention early and carry on as ordinary prompt
    /// text; no agent is known to read those escapes, so Copy Path refuses such a mention (`mentionProblem`) and a preset refuses the backslash.
    private static func mention(_ path: String) -> String {
        let scalars = path.unicodeScalars
        let quoted = scalars.first == "\"" || scalars.contains(where: { $0.properties.isWhitespace }) || !(scalars.last.map(endsAnUnquotedMention) ?? false)
        guard quoted else { return "@" + path }
        return "@\"" + path.scalarReplacing(["\\": "\\\\", "\"": "\\\""]) + "\""
    }

    private static func endsAnUnquotedMention(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_"
    }

    /// Link text with CommonMark's inline specials escaped, so a name with `]` or `*` stays one plain label.
    static func markdownText(_ text: String) -> String {
        var escaped: [Unicode.Scalar: String] = [:]
        for scalar in "\\`*_[]<>&".unicodeScalars { escaped[scalar] = "\\" + String(scalar) }
        return text.scalarReplacing(escaped)
    }

    /// A link destination: bare when it has nothing awkward in it, else inside `<…>` with `<`, `>` and
    /// backslash escaped. A line break cannot appear in a destination at all, so it is percent-encoded. A destination is
    /// a URL reference, in which `#` starts a fragment, `?` a query and `%` an escape: each is percent-encoded, so that
    /// `C#.md` and `a%20b.md` name those files and not `C` or `a b.md`. A colon in the first segment would read as the end of a scheme
    /// (Finder's `Q1/Q2.md` is `Q1:Q2.md` on disk, a URL of the scheme `q1`), so `./` goes before it, as RFC 3986 (4.2) says.
    static func markdownDestination(_ name: String) -> String {
        var path = name.scalarReplacing(["%": "%25", "#": "%23", "?": "%3F"])
        if path.unicodeScalars.prefix(while: { $0 != "/" }).contains(":") { path = "./" + path }
        let awkward = path.unicodeScalars.contains { "()<>\\".unicodeScalars.contains($0) || $0.properties.isWhitespace || $0.properties.generalCategory == .control }
        guard awkward else { return path }
        let escaped = path.scalarReplacing(["\\": "\\\\", "<": "\\<", ">": "\\>", "\n": "%0A", "\r": "%0D"])
        return "<" + escaped + ">"
    }
}

enum PathMath {
    /// `""`-free relative path from `base` to `target`: `"."` when they are the same item,
    /// `nil` when `target` is not inside `base`.
    static func relativePath(from base: URL, to target: URL) -> String? {
        let baseComponents = base.lexicallyNormalized.pathComponents
        let targetComponents = target.lexicallyNormalized.pathComponents
        guard targetComponents.count >= baseComponents.count,
              Array(targetComponents.prefix(baseComponents.count)) == baseComponents else { return nil }
        let rest = targetComponents.dropFirst(baseComponents.count)
        return rest.isEmpty ? "." : rest.joined(separator: "/")
    }
}
