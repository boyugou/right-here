import AppKit
import RightHereCore
import RightHereKit

extension SetupModel {
    // MARK: Editing the Finder menu

    /// Says under the editor of a change that it was not made because the window stayed busy.
    func refuseBusy(on tab: SetupTab, key: String) {
        refuse(.busy, on: tab, key: key)
    }

    /// Says under an editor why something the person did there was not done, and in the corner of the sidebar as every notice is.
    func refuse(_ notice: SetupNotice, on tab: SetupTab, key: String) {
        editRefusal = EditRefusal(notice: notice, tab: tab, key: key)
        say(notice)
    }

    /// Takes away what an editor said about a refusal of its own (a new choice makes it old).
    func clearRefusal(key: String) {
        if editRefusal?.key == key { editRefusal = nil }
    }

    /// A row was picked up; `token` is what the drag carries, and what a drop has to carry for the row to move.
    func beginDrag(row: Int, token: String, scope: String) {
        drag = (row, token, scope)
    }

    /// The drag ends with a drop on the list `scope` that carries `token`: the row that was picked up, or `nil` when what was dropped is not what the window put in the drag, or was picked up in
    /// another list (a page has several, and a row of one is not a row of another). The drag is over either way.
    func endDrag(token: String?, scope: String) -> Int? {
        defer { drag = nil }
        guard let drag, drag.token == token, drag.scope == scope else { return nil }
        return drag.row
    }

    /// The rows at `source` (from 0) go before the row at `destination` (from 0, in the list as it is): what a drag in the list says. The other rows keep their order.
    func moveMenuRows(from source: IndexSet, to destination: Int) async {
        guard let editor = menuEditor, let first = source.min(), editor.rows.indices.contains(first) else { return }
        let title = title(of: editor.rows[first])
        await edit(MenuEditor.operations(moving: source, to: destination, in: editor), deciding: MenuEditorState.key, saying: .appMenuEditedMoved(title), on: .menu)
    }

    /// The row at `position` (from 1) one place up (`-1`) or down (`1`), for the keyboard and for VoiceOver, which do not drag.
    func moveMenuRow(_ position: Int, by offset: Int) async {
        guard let editor = menuEditor, editor.rows.indices.contains(position - 1) else { return }
        let target = position - 1 + offset
        guard editor.rows.indices.contains(target) else { return }
        await moveMenuRows(from: IndexSet(integer: position - 1), to: offset > 0 ? target + 1 : target)
    }

    func removeMenuRow(_ position: Int) async {
        guard let editor = menuEditor, editor.rows.indices.contains(position - 1) else { return }
        let title = title(of: editor.rows[position - 1])
        await edit(MenuEditor.operations(removing: position, in: editor), deciding: MenuEditorState.key, saying: .appMenuEditedRemoved(title), on: .menu)
    }

    /// Puts an item (a group, an action or `-`) in the menu: at the end, or at `position` (from 1).
    func addMenuItem(_ entry: String, at position: Int? = nil) async {
        guard let editor = menuEditor else { return }
        let named = editor.choices.first { $0.entry == entry }?.title
        await edit(MenuEditor.operations(adding: entry, at: position, in: editor), deciding: MenuEditorState.key, saying: .appMenuEditedAdded(named ?? separatorTitle(entry)), on: .menu)
    }

    /// A line of the menu as the person knows it: the entries it makes, or for a separator the word.
    func title(of row: MenuEditorRow) -> String {
        let shown = row.nodes.filter { $0.kind != .separator }.map(\.title)
        return shown.isEmpty ? (row.isSeparator ? localizer.string(.appMenuSeparator) : row.fallbackTitle) : shown.joined(separator: ", ")
    }

    private func separatorTitle(_ entry: String) -> String {
        entry == "-" ? localizer.string(.appMenuSeparator) : entry
    }

    // MARK: Editing the agents and the general settings

    /// The agents in the menu, one place up or down; the same drag as the menu's.
    func moveAgents(from source: IndexSet, to destination: Int) async {
        guard let general, let first = source.min(), general.enabledAgents.indices.contains(first) else { return }
        await edit(GeneralSettings.operations(movingAgents: source, to: destination, in: general), deciding: GeneralSettingsState.agentsKey,
                   saying: .appMenuEditedMoved(general.enabledAgents[first].name), on: .agents)
    }

    /// The agent at `position` (from 1, among the ones in the menu) one place up (`-1`) or down (`1`), for the keyboard and for VoiceOver.
    func moveAgent(_ position: Int, by offset: Int) async {
        guard let general, general.enabledAgents.indices.contains(position - 1) else { return }
        let target = position - 1 + offset
        guard general.enabledAgents.indices.contains(target) else { return }
        await moveAgents(from: IndexSet(integer: position - 1), to: offset > 0 ? target + 1 : target)
    }

    /// Puts an agent in the menu, after the ones that are there, or takes it out.
    func setAgent(_ id: String, enabled: Bool) async {
        guard let general, let agent = general.agents.first(where: { $0.id == id }) else { return }
        let operations = enabled ? GeneralSettings.operations(enabling: id, in: general) : GeneralSettings.operations(disabling: id, in: general)
        await edit(operations, deciding: GeneralSettingsState.agentsKey, saying: enabled ? .appMenuEditedAdded(agent.name) : .appMenuEditedRemoved(agent.name), on: .agents)
    }

    /// The default terminal; `nil` is the first one that is installed.
    func setTerminal(_ id: String?) async {
        await edit(GeneralSettings.operations(settingTerminal: id), deciding: "general.terminal", saying: .appEditSaved, on: .overview)
    }

    func setEditor(_ id: String?) async {
        await edit(GeneralSettings.operations(settingEditor: id), deciding: "general.editor", saying: .appEditSaved, on: .overview)
    }

    /// What a setting's default row says: what choosing it comes to. When this Mac's own file and config.toml both set the key, choosing the default takes the key
    /// out of this Mac's file and config.toml's value holds, so the row names that value and not the built-in default (`MenuSnapshot.underneath`).
    func defaultChoiceTitle(for key: String, automatic: String, naming: (String) -> String) -> String {
        guard let value = snapshot?.underneath[key] else { return automatic }
        return localizer.render(.appChoiceShared("config.toml", naming(value)))
    }

    /// The language of the window, the Finder menu, the alerts and the names of the Quick Actions; `nil` follows the system.
    func setLanguage(_ code: String?) async {
        guard code.map(Localizer.supportedLanguages.contains) ?? true else { return }
        await edit(GeneralSettings.operations(settingLanguage: code), deciding: GeneralSettings.languageKey, saying: .appEditSaved, on: .overview)
    }

    func setPlacement(_ placement: TerminalPlacement) async {
        guard general?.placements.contains(placement) == true else { return }
        await edit(GeneralSettings.operations(settingPlacement: placement), deciding: "general.terminal_placement", saying: .appEditSaved, on: .overview)
    }

    /// Switches the permission prompts of the agents off or on. Switching them off waits for the person's yes like every other change that takes them away (`edit` asks the service which agents
    /// would then start without asking, whichever way a click reaches them, and the files as they are now, not as the window last read them).
    func setBypassPermissions(_ on: Bool) async {
        // Off does not make every agent ask: one whose own setting says "start without asking" still does not.
        let someStillDoNot = general?.enabledAgents.contains { $0.bypassOverride == true && $0.bypassFlag != nil } == true
        await edit(GeneralSettings.operations(settingBypassPermissions: on), deciding: "general.bypass_permissions", saying: on ? .appBypassEditedOn : (someStillDoNot ? .appEditSaved : .appBypassEditedOff), on: .agents)
    }

    /// Shows one agent's own options in place of the list of agents (`nil` goes back to the list).
    func openAgentOptions(_ id: String?) {
        agentDetail = id
        presetDetail = nil
        variantDetail = nil
    }

    /// Shows one prompt preset in place of the list of agents (`nil` goes back to the list).
    func openPreset(_ id: String?) {
        presetDetail = id
        agentDetail = nil
        variantDetail = nil
    }

    /// Whether the page of a template can stay open: the template is there and is one of the config's own. The built-in ones have no page (they have nothing to change), so the page of a
    /// template closes when the last one is taken out, or the customizing is undone, and the built-in ones come back under the same ids.
    static func templatePageStays(_ id: String, in state: NewFileState?) -> Bool {
        guard let state, !state.isBuiltIn else { return false }
        return state.row(id: id) != nil
    }

    /// Shows one start option of an agent in place of the page of the agent (`nil` goes back to it).
    func openVariant(_ ref: VariantRef?) {
        variantDetail = ref
    }

    /// Shows one page of the Finder menu section in place of its list (`nil` goes back to the list).
    func openMenuPage(_ page: MenuSubpage?) {
        menuPage = page
        templateDetail = nil
        appDetail = nil
    }

    /// Shows one new-file template in place of the New File page (`nil` goes back to it).
    func openTemplate(_ id: String?) {
        if id != nil { menuPage = .newFile }
        templateDetail = id
    }

    /// Shows one app of the config in place of the Open With page (`nil` goes back to it). What Add App refused is not carried to the page of an app.
    func openApp(_ id: String?) {
        if id != nil { menuPage = .openWith }
        appDetail = id
        clearRefusal(key: "app")
    }

    /// Closes the page of a thing that the config no longer has.
    func closeLostDetails(in shown: MenuSnapshot) {
        if let open = templateDetail, !Self.templatePageStays(open, in: shown.newFile) { templateDetail = nil }
        if let open = appDetail, shown.apps?.row(id: open) == nil { appDetail = nil }
        if let open = agentDetail, !shown.agentOptions.contains(where: { $0.id == open }) { agentDetail = nil }
        if let open = presetDetail, shown.presets?.row(id: open) == nil { presetDetail = nil }
        if let open = variantDetail, shown.agentOptions.first(where: { $0.id == open.agent })?.variants.contains(where: { $0.id == open.id }) != true { variantDetail = nil }
    }

    func closeEveryDetail() {
        agentDetail = nil
        presetDetail = nil
        variantDetail = nil
        menuPage = nil
        templateDetail = nil
        appDetail = nil
    }
}
