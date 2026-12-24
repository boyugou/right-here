import AppKit
import OSLog
import RightHereCore
import RightHereKit
import SwiftUI

/// The action panel. macOS starts this program for the key of its service (`NSServices` in project.yml), and `rh run ask` starts it for "Ask an Agent…" of the Finder
/// menu. It ends when the panel is gone and the action has run (docs/decisions/0045-a-panel-where-finder-shows-no-menu.md and 0052).
@main
enum PanelApp {
    @MainActor static func main() {
        let controller = PanelController()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

@MainActor
final class PanelController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let log = Logger(subsystem: AppIdentity.panelBundleID, category: "panel")
    private let started = ContinuousClock.now
    private var wasCalled = false
    private var panel: ActionPanel?
    private var model: PanelModel?
    /// When the panel came to the front, or its key called for it since.
    private var lastCall = ContinuousClock.now
    /// The actions under way. macOS asks for a permission in the name of the program that started `rh`, so this one stays until they are done.
    private var running = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSApp.mainMenu = Self.menu()
        let call = PanelCall(arguments: Array(CommandLine.arguments.dropFirst()))
        // Nobody pressed the key, so its call is one to answer.
        wasCalled = call != nil
        show(call)
    }

    /// The service. Nothing comes with it: a selection in Finder is asked for, so that the key also works when there is none.
    @objc func showPanel(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let pause = ContinuousClock.now - lastCall
        lastCall = .now
        // The call that started the program arrives when its panel is there already, on a busy Mac some seconds later.
        guard wasCalled else { return wasCalled = true }
        if panel == nil { return show() }
        // A key that is held down: Finder passes its repeats on, one after the other, also when the panel has the keyboard already. Only a call after a pause is a second press.
        if pause > .seconds(1) { close("its key") }
    }

    /// - Parameter call: What an agent is to be asked about. Without one Finder is asked what is selected, and the panel has the actions for it.
    private func show(_ call: PanelCall? = nil) {
        let facts = CachingSystemFacts()
        let paths = RHPaths.current(facts: facts)
        let config = ConfigStore.load(paths: paths).config
        let memory = PanelMemoryStore(paths: paths)
        let localizer = config.localizer.isolatingNames()
        let builder = MenuBuilder(config: config, facts: facts, localizer: localizer)
        let planner = Planner(config: config, facts: facts)
        let icons = IconProvider(facts: facts)
        let model = PanelModel(
            memory: memory.read(),
            agents: ActionRegistry(config: config, facts: facts, localizer: localizer).agentsToAsk(),
            onlyAsks: call != nil,
            describe: { config.localizer.describe($0) },
            ask: {
                if let call { return FinderState(selection: call.items, frontWindowFolder: call.folder) }
                // As long as a person may take to answer macOS, which asks the first time.
                return try await FinderQuery().current(timeout: .seconds(120))
            },
            menu: builder.build,
            // The plan is made here first, and by `rh` again: a request that cannot be sent is still in the panel to be changed.
            refuse: { request, context in
                do { _ = try planner.plan(request: request.text, to: request.agent, context: context) } catch { return config.localizer.describe(error) }
                return nil
            },
            run: { [weak self] id, context in self?.run(id, context) },
            send: { [weak self] request, context in self?.run(ActionRef.agent(id: request.agent, variant: nil, launcher: nil).id, context, asking: request.text) },
            remember: { [log] choices in
                do { try memory.write(choices) } catch { log.error("the choice is not remembered: \(error.localizedDescription, privacy: .public)") }
            }
        )
        let view = PanelView(model: model, icon: { icons.image(for: $0, side: PanelLayout.iconSide) }, localizer: config.localizer,
                             openSettings: { [weak self] in self?.openSettings() })
        let panel = ActionPanel(view: view) { [weak self] key in self?.press(key) }
        panel.delegate = self
        self.model = model
        self.panel = panel
        lastCall = .now
        panel.makeKeyAndOrderFront(nil)
        log.notice("panel in front \(String(describing: ContinuousClock.now - self.started), privacy: .public) after the start, \(model.rows.count, privacy: .public) actions")
        Task {
            await model.look()
            log.notice("Finder's answer \(String(describing: ContinuousClock.now - self.started), privacy: .public) after the start: \(model.target.name, privacy: .public)")
            // macOS's question took the keyboard.
            await PermissionQuestion.isGone { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
            guard self.panel === panel, panel.isVisible else { return }
            // What was called for "Ask an Agent…" waited for nobody, and can come from another app than Finder: the Right Here menu is in every Open dialog too.
            if call == nil, personLeft { close("another app after the answer") } else { panel.makeKeyAndOrderFront(nil) }
        }
    }

    private var personLeft: Bool {
        let front = NSWorkspace.shared.frontmostApplication
        return PermissionQuestion.isLeft(front: front?.bundleIdentifier, isInDock: front?.activationPolicy == .regular)
    }

    private func press(_ key: PanelKey) {
        switch key {
        case .move(let step): model?.move(step)
        // Without the permission there is one thing to do, and its button looks like the one that Return presses.
        case .choose: if model?.target == .notAllowed { openSettings() } else { model?.choose() }
        case .close: close("a key")
        case .held: break
        }
    }

    /// Copy Path is done here, as in the Finder extension: `rh` is handed only the first items of a large selection.
    private func copyPath(_ style: PathStyle, _ context: HereContext, id: String) {
        switch PathRenderer(facts: CachingSystemFacts()).copy(context, style: style) {
        case .text(let text)?:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            close("a copy")
        // Its alert says why nothing was copied.
        case .refused(let culprit, _)?: startTool(id, culprit)
        case nil: close("a copy of nothing")
        }
    }

    private func run(_ id: String, _ context: HereContext, asking prompt: String? = nil) {
        if case .copyPath(let style)? = ActionRef(parsing: id) { return copyPath(style, context, id: id) }
        startTool(id, context, asking: prompt)
    }

    private func startTool(_ id: String, _ context: HereContext, asking prompt: String? = nil) {
        running += 1
        close("an action")
        log.notice("action \(id, privacy: .public), \(context.items.count, privacy: .public) items\(prompt == nil ? "" : ", with a request", privacy: .public)")
        let helper = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(AppIdentity.cliName).path
        Task {
            do {
                // `rh` shows its own alert when the action fails (`--alert`).
                let result = try await LiveProcessRunner().run(ProcessStep(executable: helper, arguments: RunnerArguments.run(actionID: id, context: context, prompt: prompt)))
                log.notice("action \(id, privacy: .public) ended with \(result.status, privacy: .public)")
            } catch {
                log.error("rh did not start: \(error.localizedDescription, privacy: .public)")
                NSSound.beep()
            }
            running -= 1
            endIfDone()
        }
    }

    private func openSettings() {
        if let url = FailureAlert.automationSettingsURL { NSWorkspace.shared.open(url) }
        close("the settings")
    }

    /// - Parameter reason: For the log: a panel that goes away by itself is seen by nobody but the person it happens to.
    private func close(_ reason: StaticString) {
        log.notice("closed by \(String(describing: reason), privacy: .public)")
        panel?.delegate = nil
        panel?.orderOut(nil)
        model?.dismiss()
        panel = nil
        model = nil
        endIfDone()
    }

    private func endIfDone() {
        if panel == nil, running == 0 { NSApp.terminate(nil) }
    }

    /// A click elsewhere puts the panel away, as it does a menu. macOS's question about Finder is no such click: while Finder has not answered, only another app is.
    func windowDidResignKey(_ notification: Notification) {
        guard model?.target == .asking else { return close("a click elsewhere") }
        Task {
            // The app that takes the keyboard is in front a moment later.
            try? await Task.sleep(for: .milliseconds(200))
            if model?.target == .asking, personLeft { close("another app") }
        }
    }

    /// Never seen (the program has no menu bar): it gives the search field its keys, such as Command-V and Command-A.
    private static func menu() -> NSMenu {
        let edit = NSMenu()
        for (action, key) in [(Selector(("undo:")), "z"), (#selector(NSText.cut(_:)), "x"), (#selector(NSText.copy(_:)), "c"), (#selector(NSText.paste(_:)), "v"),
                              (#selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(withTitle: "", action: action, keyEquivalent: key)
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        return menu
    }
}

/// A panel that takes the keyboard while Finder stays the active app.
final class ActionPanel: NSPanel {
    private let press: (PanelKey) -> Void
    /// The key that opened the panel. While the panel has the keyboard, the key comes to it and not to Finder, so macOS does not call the service for it.
    private let openingKey = PanelKeyEquivalent.current()

    init(view: PanelView, press: @escaping (PanelKey) -> Void) {
        self.press = press
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        animationBehavior = .utilityWindow
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .menu
        background.state = .active
        background.maskImage = Self.mask(radius: PanelLayout.cornerRadius)
        hosting.frame = background.bounds
        hosting.autoresizingMask = [.width, .height]
        background.addSubview(hosting)
        contentView = background
        if let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            setFrameOrigin(NSPoint(x: (area.midX - size.width / 2).rounded(), y: (area.maxY - area.height * 0.2 - size.height).rounded()))
        }
    }

    override var canBecomeKey: Bool { true }

    /// The letters go to the search field from the moment the keyboard is here. SwiftUI's own focus was lost on macOS 26, where the panel gets the keyboard a
    /// moment after it is in front: no letter arrived, and Return ran the first action (docs/decisions/0045).
    override func becomeKey() {
        super.becomeKey()
        // Text that is typed already stays as it is: the field gives the keyboard back to macOS's question and has it again afterwards.
        guard !(firstResponder is NSTextView), let contentView else { return }
        // SwiftUI makes the field when it lays the view out.
        contentView.layoutSubtreeIfNeeded()
        if let field = Self.searchField(in: contentView) { makeFirstResponder(field) }
    }

    private static func searchField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(searchField).first
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if let openingKey, Self.shown(event, modifiers).contains(openingKey) { return press(event.isARepeat ? .held : .close) }
            if modifiers.isSubset(of: [.control]), let key = PanelKey(code: event.keyCode, control: modifiers == .control, isComposing: isComposing, isRepeat: event.isARepeat) {
                return press(key)
            }
        }
        super.sendEvent(event)
    }

    /// With the letter of the layout and with the one that the layout gives together with Command: a Russian one has Latin letters there.
    private static func shown(_ event: NSEvent, _ modifiers: NSEvent.ModifierFlags) -> [String] {
        [event.charactersIgnoringModifiers, event.characters(byApplyingModifiers: .command)].compactMap { $0 }.compactMap {
            PanelKeyEquivalent.shown($0, control: modifiers.contains(.control), option: modifiers.contains(.option), shift: modifiers.contains(.shift),
                                     command: modifiers.contains(.command))
        }
    }

    private static func mask(radius: CGFloat) -> NSImage {
        let side = 2 * radius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

private extension PanelModel.Target {
    /// For the log, which does not say what is selected.
    var name: String {
        switch self {
        case .asking: "none"
        case .here(let context): "\(context.items.count) items"
        case .nothing: "no folder"
        case .notAllowed: "not allowed"
        case .failed: "failed"
        }
    }
}
