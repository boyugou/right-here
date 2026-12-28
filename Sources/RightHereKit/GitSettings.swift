import Foundation

/// The settings of a repository, in the order git reads them. The section and the variable are in lower case, and a subsection, such as a branch's name, is as
/// it is written.
struct GitSettings {
    private let entries: [(key: String, value: String?)]

    /// What `git config --list -z` says: each entry is the key, a line feed and the value (a key alone has no value).
    init(listed text: String) {
        entries = text.split(separator: "\u{0}").map { entry in
            guard let newline = entry.firstIndex(of: "\n") else { return (String(entry), nil) }
            return (String(entry[..<newline]), String(entry[entry.index(after: newline)...]))
        }
    }

    /// The value the last entry of `section.subsection.name` gives (the one git uses); `nil` subsection is a key with none.
    func last(_ section: String, _ subsection: String?, _ name: String) -> String? { all(section, subsection, name).last }

    func all(_ section: String, _ subsection: String?, _ name: String) -> [String] {
        entries.compactMap { entry in
            guard let parts = Self.parts(of: entry.key), parts.section == section, parts.name == name, parts.subsection == subsection,
                  let value = entry.value, !value.isEmpty else { return nil }
            return value
        }
    }

    func subsections(of section: String, having name: String) -> [String] {
        var found: [String] = []
        for entry in entries {
            guard let parts = Self.parts(of: entry.key), parts.section == section, parts.name == name, let subsection = parts.subsection,
                  !found.contains(subsection) else { continue }
            found.append(subsection)
        }
        return found
    }

    /// With `core.ignorecase` a name whose case differs from the commit's is the same file (a disk that ignores case).
    var ignoresCase: Bool { ["true", "yes", "on", "1"].contains(last("core", nil, "ignorecase")?.lowercased() ?? "") }

    /// The remotes a link can go to, the best first: the upstream of the branch, where it is pushed, `origin`, and the only one there is.
    func remotes(for branch: String?, among all: [String]) -> [String] {
        let names = all.filter(Self.isPlainRemoteName)
        var preferred: [String] = []
        if let branch {
            preferred += [last("branch", branch, "remote"), last("branch", branch, "pushremote")].compactMap { $0 }
        }
        if let pushDefault = last("remote", nil, "pushdefault") { preferred.append(pushDefault) }
        var candidates: [String] = []
        for name in preferred + (names.contains("origin") ? ["origin"] : []) + (names.count == 1 ? names : [])
        where names.contains(name) && !candidates.contains(name) {
            candidates.append(name)
        }
        return candidates
    }

    private static func parts(of key: String) -> (section: Substring, subsection: String?, name: Substring)? {
        guard let first = key.firstIndex(of: "."), let last = key.lastIndex(of: ".") else { return nil }
        return (key[..<first], first == last ? nil : String(key[key.index(after: first)..<last]), key[key.index(after: last)...])
    }

    /// A remote name that `--remotes=` reads as itself (no glob characters), that no command reads as an option, and that names no folder outside the remotes.
    static func isPlainRemoteName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-") && !name.hasPrefix("/") && !name.split(separator: "/").contains("..")
            && name.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-/").contains($0) }
    }
}

extension GitSettings {
    /// The text of a repository's `config` file. A file that it includes is not read: it can be anywhere, and the remotes are not in one as git writes them.
    init(file text: String) {
        var entries: [(key: String, value: String?)] = []
        var section = ""
        // A backslash at the end of a line goes on with the next one.
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)[...]
        while var line = lines.popFirst()?.trimmingCharacters(in: .whitespaces) {
            if line.hasPrefix("[") {
                guard let read = Self.header(line) else { continue }
                section = read.section
                line = read.rest.trimmingCharacters(in: .whitespaces)
            }
            guard let first = line.first, first.isLetter, first.isASCII else { continue }
            let name = line.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            let key = section + "." + name.lowercased()
            var rest = line.dropFirst(name.count).drop { $0 == " " || $0 == "\t" }
            guard rest.first == "=" else {
                entries.append((key, nil))
                continue
            }
            rest = rest.dropFirst()
            var value = Self.value(rest)
            while value.goesOn, let next = lines.popFirst() { value = Self.value(next, after: value) }
            entries.append((key, value.text))
        }
        self.entries = entries
    }

    /// `[core]`, `[remote "origin"]`, and the old `[branch.main]`.
    private static func header(_ line: String) -> (section: String, rest: String)? {
        var name = ""
        var subsection: String?
        var index = line.index(after: line.startIndex)
        while index < line.endIndex, line[index] != "]", line[index] != "\"" {
            name.append(line[index])
            index = line.index(after: index)
        }
        if index < line.endIndex, line[index] == "\"" {
            var text = ""
            index = line.index(after: index)
            while index < line.endIndex, line[index] != "\"" {
                if line[index] == "\\" { index = line.index(after: index) }
                guard index < line.endIndex else { return nil }
                text.append(line[index])
                index = line.index(after: index)
            }
            subsection = text
            guard let close = line[index...].firstIndex(of: "]") else { return nil }
            index = close
        }
        guard index < line.endIndex else { return nil }
        let section = name.trimmingCharacters(in: .whitespaces).lowercased()
        return (subsection.map { section + "." + $0 } ?? section, String(line[line.index(after: index)...]))
    }

    private struct Value {
        var text = ""
        var quoted = false
        var goesOn = false
    }

    /// Quotes keep what is in them, a comment ends the value outside them, and white space around it is not part of it.
    private static func value(_ line: some StringProtocol, after earlier: Value = Value()) -> Value {
        var value = earlier
        value.goesOn = false
        var spaces = ""
        var characters = Array(line)[...]
        while let character = characters.popFirst() {
            switch character {
            case "\"":
                value.text += spaces
                spaces = ""
                value.quoted.toggle()
            case "#" where !value.quoted, ";" where !value.quoted:
                return value
            case "\\":
                value.text += spaces
                spaces = ""
                guard let escaped = characters.popFirst() else {
                    value.goesOn = true
                    return value
                }
                value.text += escaped == "n" ? "\n" : escaped == "t" ? "\t" : String(escaped)
            case " " where !value.quoted, "\t" where !value.quoted:
                if !value.text.isEmpty { spaces.append(character) }
            default:
                value.text += spaces + String(character)
                spaces = ""
            }
        }
        return value
    }
}
