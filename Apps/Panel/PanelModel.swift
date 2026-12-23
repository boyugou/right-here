import Foundation
import Observation
import RightHereCore
import RightHereKit

/// What the panel shows and what a key does in it. It asks Finder, builds the menu, starts an action and keeps its memory only through the closures it is given, so a
/// test can stand in for all of them.
@MainActor
@Observable
final class PanelModel {
    enum Target: Equatable {
        /// Finder has not answered yet. The list is that of a folder, and typing works already.
        case asking
        case here(HereContext)
        /// Finder shows nothing that is on this Mac (a server that is no folder of it).
        case nothing
        /// macOS does not let Right Here ask Finder.
        case notAllowed
        case failed(String)
    }

    private(set) var target = Target.asking
    private(set) var rows: [ActionSearch.Row] = []
    /// The most rows there were: the panel is that high from the start to the end, whatever Finder says and somebody types.
    private(set) var longestList = 0
    /// The row that Return runs.
    private(set) var selected: String?
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            waiting = nil
            show(keepingSelection: false)
        }
    }

    /// The action chosen before Finder answered: it runs with the answer, unless the person went on to another row or typed something else.
    private var waiting: String?
    private var search = ActionSearch(menu: [])
    private var memory: PanelMemory

    private let ask: () async throws -> FinderState
    private let menu: (HereContext) -> [MenuNode]
    private let run: (String, HereContext) -> Void
    private let remember: (PanelMemory) -> Void

    init(memory: PanelMemory = PanelMemory(), ask: @escaping () async throws -> FinderState, menu: @escaping (HereContext) -> [MenuNode],
         run: @escaping (String, HereContext) -> Void, remember: @escaping (PanelMemory) -> Void = { _ in }) {
        self.memory = memory
        self.ask = ask
        self.menu = menu
        self.run = run
        self.remember = remember
        list(for: HereContext(origin: .panel, container: URL(fileURLWithPath: "/")))
    }

    /// Asks Finder what is selected, and makes the list for it.
    func look() async {
        do {
            let context = Self.context(try await ask())
            guard let context else { return end(.nothing) }
            target = .here(context)
            list(for: context)
            guard let id = waiting else { return }
            waiting = nil
            // The list for what is selected can lack what the list of a folder had.
            if search.rows.contains(where: { $0.actionID == id }) { start(id, context) }
        } catch ExecutionError.automationDenied {
            end(.notAllowed)
        } catch {
            end(.failed(error.localizedDescription))
        }
    }

    /// The selected items, or the folder of the frontmost window when nothing is selected. Nil when there is neither.
    static func context(_ state: FinderState) -> HereContext? {
        let items = state.selection.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) }
        let folder = state.frontWindowFolder.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
        guard !items.isEmpty || folder != nil else { return nil }
        return HereContext(origin: .panel, items: items, container: folder)
    }

    func move(_ step: Int) {
        guard let position = rows.firstIndex(where: { $0.actionID == selected }) else { return }
        waiting = nil
        selected = rows[min(max(position + step, 0), rows.count - 1)].actionID
    }

    /// Return, or a click on a row.
    func choose(_ id: String? = nil) {
        guard let id = id ?? selected, rows.contains(where: { $0.actionID == id }) else { return }
        selected = id
        switch target {
        case .here(let context): start(id, context)
        case .asking: waiting = id
        case .nothing, .notAllowed, .failed: break
        }
    }

    private func start(_ id: String, _ context: HereContext) {
        let before = memory
        memory.learn(id, for: query, first: search.rows(matching: query).first?.actionID)
        run(id, context)
        if memory != before { remember(memory) }
    }

    /// What the list is for, as the panel names it: a file, a folder, or the first of several files and how many more there are.
    var targetName: String? {
        guard case .here(let context) = target, let first = context.pathTargets.first else { return nil }
        let name = FileManager.default.displayName(atPath: first.path)
        return context.items.count > 1 ? "\(name) +\(context.items.count - 1)" : name
    }

    private func end(_ target: Target) {
        self.target = target
        waiting = nil
        search = ActionSearch(menu: [])
        show(keepingSelection: false)
    }

    private func list(for context: HereContext) {
        search = ActionSearch(menu: menu(context))
        longestList = max(longestList, search.rows.count)
        show(keepingSelection: true)
    }

    private func show(keepingSelection: Bool) {
        rows = search.rows(matching: query, remembered: memory.action(for: query))
        if keepingSelection, rows.contains(where: { $0.actionID == selected }) { return }
        selected = rows.first?.actionID
    }
}

/// macOS's question whether Right Here may control Finder. Another app of macOS shows it, and that app can still be the frontmost one when the answer is
/// here: a panel that takes the keyboard then loses it 17 ms later, and a panel that loses the keyboard closes (macOS 15, docs/decisions/0045).
enum PermissionQuestion {
    static let app = "com.apple.UserNotificationCenter"
    /// The one app the panel can be called from (`NSRequiredContext` in project.yml).
    static let finder = "com.apple.finder"

    /// Returns when the question is no longer in front, or after `limit`.
    @MainActor static func isGone(within limit: Duration = .seconds(2), front: () -> String?) async {
        let end = ContinuousClock.now + limit
        while front() == app, ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Whether the person went to another app while the panel waited for Finder: then it closes, and does not take the keyboard from what they type there. macOS's
    /// question is no such app, and neither is anything else without a place in the Dock. Compared with Finder and not with the app that was in front when the
    /// panel came: with that one the panel closed by itself after the question on macOS 26 (docs/decisions/0045).
    static func isLeft(front: String?, isInDock: Bool) -> Bool {
        guard let front else { return false }
        return isInDock && front != finder && front != app
    }
}

/// What a key means while the panel is in front. Every other key is for the search field.
enum PanelKey: Equatable {
    case move(Int)
    case choose
    case close

    /// - Parameter isComposing: an input method is putting a character together (Chinese, Japanese, Korean): its arrows, Return and Escape are not the panel's.
    init?(code: UInt16, control: Bool = false, isComposing: Bool) {
        guard !isComposing else { return nil }
        switch (code, control) {
        case (125, false), (45, true): self = .move(1) // down, Control-N
        case (126, false), (35, true): self = .move(-1) // up, Control-P
        case (121, false): self = .move(8) // Page Down
        case (116, false): self = .move(-8) // Page Up
        case (36, false), (76, false): self = .choose // Return, Enter
        case (53, false): self = .close // Escape
        default: return nil
        }
    }
}
