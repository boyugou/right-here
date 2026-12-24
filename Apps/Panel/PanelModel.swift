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
    /// Whether what is typed is no action, so that the rows are the agents that can be asked to do it (docs/decisions/0051).
    private(set) var isRequest = false
    /// Why the agent was not asked. The panel stays, so that what was typed is not lost.
    private(set) var refusal: String?
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            waiting = nil
            refusal = nil
            show(keepingSelection: false)
        }
    }

    /// The action chosen before Finder answered: it runs with the answer, unless the person went on to another row or typed something else.
    private var waiting: String?
    /// Whether the person went to the selected row: they go on typing to that agent.
    private var isPicked = false
    private var search = ActionSearch(menu: [])
    private var memory: PanelMemory

    /// The agents that take a request, the first one in the order of the config first.
    let agents: [AgentRequest.Agent]
    /// Opened with "Ask an Agent…" of the Finder menu (docs/decisions/0052): the rows are the agents from the start, and a single word is a request too.
    let onlyAsks: Bool
    private let describe: (any Error) -> String
    private let ask: () async throws -> FinderState
    private let menu: (HereContext) -> [MenuNode]
    private let refuse: (Request, HereContext) -> String?
    private let run: (String, HereContext) -> Void
    private let send: (Request, HereContext) -> Void
    private let remember: (PanelMemory) -> Void

    /// What an agent is asked, on one line.
    struct Request: Equatable {
        var agent: String
        var text: String
    }

    /// - Parameters:
    ///   - describe: What an error says in the person's language.
    ///   - menu: Not looked at with `onlyAsks`.
    ///   - refuse: Why the agent cannot be asked this for what is selected, in the person's language, or nil.
    ///   - send: Starts the agent with the request.
    init(memory: PanelMemory = PanelMemory(), agents: [AgentRequest.Agent] = [], onlyAsks: Bool = false, describe: @escaping (any Error) -> String = { $0.localizedDescription },
         ask: @escaping () async throws -> FinderState, menu: @escaping (HereContext) -> [MenuNode],
         refuse: @escaping (Request, HereContext) -> String? = { _, _ in nil }, run: @escaping (String, HereContext) -> Void,
         send: @escaping (Request, HereContext) -> Void = { _, _ in }, remember: @escaping (PanelMemory) -> Void = { _ in }) {
        self.memory = memory
        self.agents = agents
        self.onlyAsks = onlyAsks
        self.describe = describe
        self.ask = ask
        self.menu = menu
        self.refuse = refuse
        self.send = send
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
            // The list for what is selected can lack what the list of a folder had, and can have an action where there was none.
            if (isRequest ? rows : search.rows).contains(where: { $0.actionID == id }) { start(id, context) }
        } catch ExecutionError.automationDenied {
            end(.notAllowed)
        } catch is SelectionWithoutPath {
            // Not the folder of the window: it is not what is selected.
            end(.nothing)
        } catch {
            end(.failed(describe(error)))
        }
    }

    /// The panel is gone. An action that waits for Finder's answer does not run any more: the program can live on for an earlier one.
    func dismiss() {
        waiting = nil
    }

    /// The selected items, or the folder of the frontmost window when nothing is selected. Nil when there is neither.
    static func context(_ state: FinderState) -> HereContext? {
        let items = state.selection.filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: $0) }
        let folder = state.frontWindowFolder.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
        guard !items.isEmpty || folder != nil else { return nil }
        return HereContext(origin: .panel, items: items, container: folder)
    }

    func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        waiting = nil
        refusal = nil
        isPicked = true
        // Nothing is selected yet when one word fits no action: the first key down is then on the first row.
        let position = rows.firstIndex { $0.actionID == selected } ?? (step > 0 ? -1 : rows.count)
        selected = rows[min(max(position + step, 0), rows.count - 1)].actionID
    }

    /// Return, or a click on a row. With one word that fits no action nothing is selected yet: the first Return goes to the first agent, and the second one asks it.
    func choose(_ id: String? = nil) {
        if id == nil, selected == nil, isRequest {
            selected = rows.first?.actionID
            return
        }
        guard let id = id ?? selected, rows.contains(where: { $0.actionID == id }) else { return }
        selected = id
        switch target {
        case .here(let context): start(id, context)
        case .asking: waiting = id
        case .nothing, .notAllowed, .failed: break
        }
    }

    private func start(_ id: String, _ context: HereContext) {
        if isRequest {
            let request = Request(agent: id, text: AgentRequest.line(query))
            refusal = refuse(request, context)
            if refusal == nil { send(request, context) }
            return
        }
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
        search = ActionSearch(menu: onlyAsks ? [] : menu(context))
        longestList = max(longestList, onlyAsks ? agents.count + 1 : search.rows.count) // the line below the agents takes the place of a row
        show(keepingSelection: true)
    }

    private func show(keepingSelection: Bool) {
        rows = search.rows(matching: query, remembered: memory.action(for: query))
        isRequest = rows.isEmpty && canAsk && !agents.isEmpty && (onlyAsks || !AgentRequest.line(query).isEmpty)
        if isRequest { rows = agents.map { ActionSearch.Row(actionID: $0.id, title: $0.title, icon: $0.icon) } }
        if keepingSelection || (isRequest && isPicked), rows.contains(where: { $0.actionID == selected }) { return }
        isPicked = false
        // One word that fits no action is most likely a mistyped one, and Return would start an agent with it.
        selected = isRequest && !onlyAsks && !AgentRequest.isSentence(query) ? nil : rows.first?.actionID
    }

    private var canAsk: Bool {
        switch target {
        case .asking, .here: true
        case .nothing, .notAllowed, .failed: false
        }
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
    /// Return, or the key that opened the panel, that is held down. The panel takes it, so that one long press does not select an agent and start it as well, or open
    /// the panel and close it.
    case held

    /// - Parameter isComposing: an input method is putting a character together (Chinese, Japanese, Korean): its arrows, Return and Escape are not the panel's.
    init?(code: UInt16, control: Bool = false, isComposing: Bool, isRepeat: Bool = false) {
        guard !isComposing else { return nil }
        switch (code, control) {
        case (125, false), (45, true): self = .move(1) // down, Control-N
        case (126, false), (35, true): self = .move(-1) // up, Control-P
        case (121, false): self = .move(8) // Page Down
        case (116, false): self = .move(-8) // Page Up
        case (36, false), (76, false): self = isRepeat ? .held : .choose // Return, Enter
        case (53, false): self = .close // Escape
        default: return nil
        }
    }
}
