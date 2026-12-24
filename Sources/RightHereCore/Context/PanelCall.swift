import Foundation

/// What the action panel is started with when it is to ask an agent about items that are known already (docs/decisions/0052-ask-an-agent-in-the-finder-menu.md).
/// Finder's menu says what is selected, so the panel does not ask Finder, and macOS asks nobody for a permission.
public struct PanelCall: Codable, Sendable, Equatable {
    static let option = "--ask"

    public var items: [String]
    public var folder: String?

    public init(_ context: HereContext) {
        items = context.items.map(\.path)
        folder = context.container?.path
    }

    /// The paths travel as one JSON value: AppKit takes a plain path among the arguments of an app for a document to open.
    var arguments: [String] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return [Self.option] }
        return [Self.option, String(decoding: data, as: UTF8.self)]
    }

    /// - Parameter arguments: Those of the panel's program, without its name. Nil when it was started for its key.
    public init?(arguments: [String]) {
        guard arguments.first == Self.option, arguments.count == 2, let call = try? JSONDecoder().decode(PanelCall.self, from: Data(arguments[1].utf8)) else { return nil }
        self = call
    }
}
