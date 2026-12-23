import Foundation

/// What the action panel remembers of a person's choices, in `panel.json` beside the config: for what was typed, the action that was chosen instead of the first
/// one. The same letters then have that action first. Somebody who always takes the first row leaves nothing here.
///
/// It is not trusted. It only moves a row that the menu has and that fits what is typed (`ActionSearch.rows`).
public struct PanelMemory: Sendable, Equatable, Codable {
    public struct Choice: Sendable, Equatable, Codable {
        public var typed: String
        public var action: String

        public init(typed: String, action: String) {
            self.typed = typed
            self.action = action
        }
    }

    /// The newest first.
    public private(set) var choices: [Choice]

    public init(choices: [Choice] = []) {
        self.choices = choices
    }

    public static let maxChoices = 50
    /// More than that is a text somebody pasted, and no letters they will type again.
    public static let longestTyped = 40

    /// The action that was chosen for the same letters.
    public func action(for query: String) -> String? {
        let typed = Self.typed(query)
        return choices.first { $0.typed == typed }?.action
    }

    /// Takes note of a choice.
    /// - Parameter first: The action that is first for `query` without this memory. Choosing that one forgets the other.
    public mutating func learn(_ action: String, for query: String, first: String?) {
        let typed = Self.typed(query)
        guard !typed.isEmpty, typed.count <= Self.longestTyped else { return }
        choices.removeAll { $0.typed == typed }
        guard action != first else { return }
        choices.insert(Choice(typed: typed, action: action), at: 0)
        choices = Array(choices.prefix(Self.maxChoices))
    }

    private static func typed(_ query: String) -> String { ActionSearch.words(query).joined(separator: " ") }
}
