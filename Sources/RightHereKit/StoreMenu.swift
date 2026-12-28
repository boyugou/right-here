import Foundation
import RightHereCore

/// The Finder menu of the store edition, for one selection.
public enum StoreMenu {
    public enum Line: Equatable, Sendable {
        case action(id: String, title: String, icon: Icon?)
        case submenu(title: String, icon: Icon, lines: [Line])
    }

    /// What the extension does itself for a line, by the line's id.
    public enum Action: Equatable, Sendable {
        case copy(StorePathFormat)
        case newFile(String)
        case open(String)
        case ask
        case window

        public init?(id: String) {
            let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
            switch (parts.first, parts.count > 1 ? parts[1] : nil) {
            case ("copy", let format?): guard let format = StorePathFormat(rawValue: format) else { return nil }; self = .copy(format)
            case ("new-file", let template?): self = .newFile(template)
            case ("open", let app?): self = .open(app)
            case ("ask", nil): self = .ask
            case ("window", nil): self = .window
            default: return nil
            }
        }

        public var id: String {
            switch self {
            case .copy(let format): "copy." + format.rawValue
            case .newFile(let template): "new-file." + template
            case .open(let app): "open." + app
            case .ask: "ask"
            case .window: "window"
            }
        }
    }

    /// - Parameter productName: For the line that opens the window; `nil` where macOS shows the service of the same name.
    public static func lines(for urls: [URL], settings: StoreSettings, destinations: [StoreDestination], productName: String?, localizer: Localizer) -> [Line] {
        guard !urls.isEmpty, urls.allSatisfy(\.isLocalStoreItem) else { return [] }
        func line(_ action: Action, _ title: String, _ icon: Icon?) -> Line { .action(id: action.id, title: title, icon: icon) }
        let available = destinations.filter { $0.accepts(urls) }
        let first = [defaultTerminal(settings, available), defaultEditor(settings, available)].compactMap { $0 }
        var lines = first.map { line(.open($0.id), localizer.render(.menuOpenIn($0.title)), $0.icon) }
        let others = available.filter { other in !first.contains { $0.id == other.id } }
        if !others.isEmpty {
            lines.append(.submenu(title: localizer.string(.groupOpenWith), icon: .symbol("arrow.up.forward.app"), lines: others.map { line(.open($0.id), $0.title, $0.icon) }))
        }
        if destinations.contains(where: { $0.role == .agent }) { lines.append(line(.ask, localizer.string(.actionAsk), .symbol("ellipsis.bubble"))) }
        if urls.count == 1 {
            let templates = NewFileTemplate.builtIn.map { line(.newFile($0.id), $0.localizedTitle(localizer), .fileType($0.fileExtension)) }
                + settings.templates.map { line(.newFile($0.id), $0.title, .fileType($0.fileExtension)) }
            lines.append(.submenu(title: localizer.string(.groupNewFile), icon: .symbol("doc.badge.plus"), lines: templates))
        }
        lines.append(.submenu(title: localizer.string(.groupCopyPath), icon: .symbol("doc.on.doc"),
                              lines: StorePathFormat.allCases.map { line(.copy($0), $0.title(in: localizer), nil) }))
        if let productName { lines.append(line(.window, productName + "…", .symbol("macwindow"))) }
        return lines
    }

    public static func defaultTerminal(_ settings: StoreSettings, _ destinations: [StoreDestination]) -> StoreDestination? {
        choice(settings.terminal, destinations.filter { $0.role == .terminal })
    }

    /// Without a choice an editor for code comes before TextEdit, in the order of the direct edition.
    public static func defaultEditor(_ settings: StoreSettings, _ destinations: [StoreDestination]) -> StoreDestination? {
        let editors = destinations.filter { $0.role == .editor }
        func rank(_ editor: StoreDestination) -> Int { KnownApps.app(id: editor.id)?.defaultRank ?? .max }
        return choice(settings.editor, editors.filter { rank($0) < .max }.sorted { rank($0) < rank($1) }, or: editors)
    }

    private static func choice(_ id: String?, _ ranked: [StoreDestination], or all: [StoreDestination]? = nil) -> StoreDestination? {
        id.flatMap { id in (all ?? ranked).first { $0.id == id } } ?? ranked.first
    }
}
