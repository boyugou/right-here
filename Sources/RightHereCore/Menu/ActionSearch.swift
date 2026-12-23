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
    /// - Parameter remembered: The action the person chose for the same query before (`PanelMemory`). It is first when it is one of the rows that fit.
    public func rows(matching query: String, remembered: String? = nil) -> [Row] {
        let words = Self.words(query)
        guard !words.isEmpty else { return rows }
        var fitting: [(row: Row, distance: Int, position: Int)] = []
        for (position, text) in texts.enumerated() {
            if let distance = text.distance(to: words) { fitting.append((rows[position], distance, position)) }
        }
        var found = fitting.sorted { ($0.distance, $0.position) < ($1.distance, $1.position) }.map(\.row)
        if let remembered, let position = found.firstIndex(where: { $0.actionID == remembered }) {
            found.insert(found.remove(at: position), at: 0)
        }
        return found
    }

    /// What is typed, in the form it is compared in.
    static func words(_ query: String) -> [String] {
        Text.fold(String(query.prefix(longestQuery))).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// What is typed is a few words; a pasted file is not worth a search at every key.
    static let longestQuery = 200

    /// A row's words in the form they are compared in.
    private struct Text: Sendable, Equatable {
        let title: String
        let titleWords: [String]
        let path: String
        let pathWords: [String]
        /// The id is English in every language of the menu: `terminal` finds the action in a Chinese one too.
        let id: String

        init(_ row: Row) {
            title = Self.fold(row.title)
            titleWords = Self.words(title)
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

        /// Where a word was found, the closest first.
        private enum Closeness: Int {
            /// A word that is typed to its end is closer than one that goes on: "text" is Text Document before TextEdit.
            case firstWord, startOfTitle, word, startOfWord
            case runFromFirstWord, run, middleOfTitle
            case latinRunFromFirstWord, latinRun
            case startOfSubmenuWord, middleOfSubmenu, latinRunOfSubmenu
            case id
        }

        /// How far the row is from all the words together, nil when one of them is nowhere in it.
        func distance(to words: [String]) -> Int? {
            // macOS needs 2 ms for the Latin letters of a whole menu, and 30 ms the first time: they are made for a row when its own letters do not answer.
            lazy var latinTitle = Self.latin(title)
            lazy var latinPath = Self.latin(path)
            var sum = 0
            for word in words {
                let found = inTitle(word)
                    ?? (Self.isRun(word, in: latinTitle, from: 0) ? .latinRunFromFirstWord : Self.isRun(word, in: latinTitle) ? .latinRun : nil)
                    ?? inSubmenu(word)
                    ?? (Self.isRun(word, in: latinPath) ? .latinRunOfSubmenu : id.contains(word) ? .id : nil)
                guard let found else { return nil }
                sum += found.rawValue
            }
            return sum
        }

        private func inTitle(_ word: String) -> Closeness? {
            if titleWords.first == word { return .firstWord }
            if title.hasPrefix(word) { return .startOfTitle }
            if titleWords.contains(word) { return .word }
            if titleWords.contains(where: { $0.hasPrefix(word) }) { return .startOfWord }
            if Self.isRun(word, in: titleWords, from: 0) { return .runFromFirstWord }
            if Self.isRun(word, in: titleWords) { return .run }
            return title.contains(word) ? .middleOfTitle : nil
        }

        private func inSubmenu(_ word: String) -> Closeness? {
            if pathWords.contains(where: { $0.hasPrefix(word) }) { return .startOfSubmenuWord }
            return path.contains(word) ? .middleOfSubmenu : nil
        }

        /// Whether `typed` is made of the beginnings of words that follow each other: "cch" and "clcode" are Claude Code Here, "vsc" and "vscode" are
        /// Open in Visual Studio Code.
        private static func isRun(_ typed: String, in words: [String]) -> Bool {
            words.indices.contains { isRun(typed, in: words, from: $0) }
        }

        private static func isRun(_ typed: String, in words: [String], from first: Int) -> Bool {
            let typed = Array(typed)
            /// How many letters the words so far can account for. Each word takes one or more.
            var reached: Set<Int> = [0]
            for word in words.dropFirst(first) {
                var next: Set<Int> = []
                for start in reached {
                    let common = zip(typed[start...], word).prefix { $0 == $1 }.count
                    if start + common == typed.count { return true }
                    if common > 0 { next.formUnion(start + 1...start + common) }
                }
                guard !next.isEmpty else { return false }
                reached = next
            }
            return false
        }

        /// The words of a title in another script as somebody types them on a Latin keyboard: 在终端中打开 is zai zhong duan zhong da kai, so "zhongduan" and "zd" find it.
        /// Empty for a text that has Latin letters only.
        private static func latin(_ text: String) -> [String] {
            guard text.unicodeScalars.contains(where: { $0.value > 0x24F && $0.properties.isAlphabetic }),
                  let latin = text.applyingTransform(.toLatin, reverse: false) else { return [] }
            return words(fold(latin))
        }
    }
}
