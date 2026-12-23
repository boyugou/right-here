import Foundation

/// The actions of a menu as one flat list, and the ones that fit what somebody types. For the panel, which shows the Finder menu's actions without its submenus.
public struct ActionSearch: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public var actionID: String
        public var title: String
        /// The submenus the action is in, the outermost first; empty for a line of the menu itself.
        public var path: [String]
        public var icon: Icon?

        public var id: String { actionID }

        public init(actionID: String, title: String, path: [String] = [], icon: Icon? = nil) {
            self.actionID = actionID
            self.title = title
            self.path = path
            self.icon = icon
        }
    }

    public let rows: [Row]
    private let texts: [Text]

    /// Every action of `menu` once: the lines of the menu itself, then what is in its submenus, each in the menu's order. A submenu of a dozen apps would
    /// otherwise stand before the lines that a person put below it. An action that is both a line and in a submenu is shown as the line.
    public init(menu: [MenuNode]) {
        var found: [Row] = []
        var positions: [String: Int] = [:]
        func add(_ nodes: [MenuNode], path: [String], icon: Icon?) {
            for node in nodes {
                if let id = node.actionID {
                    let row = Row(actionID: id, title: node.title, path: path, icon: node.icon ?? icon)
                    if let position = positions[id] {
                        if found[position].path.count > path.count { found[position] = row }
                    } else {
                        positions[id] = found.count
                        found.append(row)
                    }
                }
                add(node.children, path: path + [node.title], icon: node.icon ?? icon)
            }
        }
        add(menu, path: [], icon: nil)
        rows = found.filter(\.path.isEmpty) + found.filter { !$0.path.isEmpty }
        texts = rows.map(Text.init)
    }

    /// The rows in which every word of `query` is found, the closest first; rows that fit equally well stay in the list's order. All rows for an empty query.
    public func rows(matching query: String) -> [Row] {
        let words = Text.fold(String(query.prefix(Self.longestQuery))).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return rows }
        var fitting: [(row: Row, distance: Int, position: Int)] = []
        for (position, text) in texts.enumerated() {
            var distance = 0
            var fits = true
            for word in words {
                guard let one = text.distance(to: word) else { fits = false; break }
                distance += one
            }
            if fits { fitting.append((rows[position], distance, position)) }
        }
        return fitting.sorted { ($0.distance, $0.position) < ($1.distance, $1.position) }.map(\.row)
    }

    /// What is typed is a few words; a pasted file is not worth a search at every key.
    static let longestQuery = 200

    /// A row's words in the form they are compared in.
    private struct Text: Sendable, Equatable {
        let title: String
        let titleWords: [String]
        let initials: String
        let path: String
        let pathWords: [String]
        /// The id is English in every language of the menu: `terminal` finds the action in a Chinese one too.
        let id: String

        init(_ row: Row) {
            title = Self.fold(row.title)
            titleWords = Self.words(title)
            initials = String(titleWords.compactMap(\.first))
            path = Self.fold(row.path.joined(separator: " "))
            pathWords = Self.words(path)
            id = Self.fold(row.actionID)
        }

        static func fold(_ text: String) -> String {
            // The marks that keep a name in one piece in a right-to-left title are not something anybody types.
            String(String.UnicodeScalarView(text.unicodeScalars.filter { !(0x2066...0x2069).contains($0.value) }))
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        }

        private static func words(_ text: String) -> [String] {
            text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }

        /// How far the row is from a word: smaller is closer, nil when the word is nowhere in it.
        func distance(to word: String) -> Int? {
            // A word that is typed to its end is closer than one that goes on: "text" is Text Document before TextEdit.
            if titleWords.first == word { return 0 }
            if title.hasPrefix(word) { return 1 }
            if titleWords.contains(word) { return 2 }
            if titleWords.contains(where: { $0.hasPrefix(word) }) { return 3 }
            if word.count > 1, initials.hasPrefix(word) { return 4 }
            if title.contains(word) { return 5 }
            if pathWords.contains(where: { $0.hasPrefix(word) }) { return 6 }
            if path.contains(word) { return 7 }
            return id.contains(word) ? 8 : nil
        }
    }
}
