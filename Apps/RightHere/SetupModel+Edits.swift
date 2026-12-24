import AppKit
import RightHereCore
import RightHereKit

extension SetupModel {
    /// Takes back the change the banner says, as long as it is the last one of its file and the file is as it left it.
    func undoEdit() async {
        guard let last = configEdit else { return }
        // The same change leaves the undo stack, or ⌘Z would next ask for what is taken back here.
        for undone in undoable where undone.edit == last { undoManager?.removeAllActions(withTarget: undone) }
        undoable.removeAll { $0.edit == last }
        await takeBack(last)
    }

    private func takeBack(_ edit: ConfigEdit) async {
        await takeBack(UndoRequest(target: edit.target, expecting: edit.digest, replacing: edit.beforeDigest, banner: edit, alongside: edit.alongside), startingWithoutAsking: [])
    }

    /// Puts a change that was made on the window's undo stack. Several can be taken back, the newest first: each is held to the text it left, which is what the file says again
    /// once the changes after it are gone. There is no Redo.
    private func offerUndo(_ edit: ConfigEdit) {
        guard let undoManager else { return }
        let undo = UndoableEdit(edit)
        undoable.append(undo)
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: undo) { [weak self] undo in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.undoable.removeAll { $0 === undo }
                Task { await self.undoFromStack(undo.edit) }
            }
        }
        undoManager.endUndoGrouping()
    }

    /// Takes back a change that ⌘Z took from the undo stack, once the change that is being written, if there is one, has ended.
    func undoFromStack(_ edit: ConfigEdit) async {
        guard await settled(on: selectedTab, key: edit.key) else { return }
        await takeBack(edit)
    }

    /// An Undo is a change like any other: one that would make agents start without their permission prompts (the switch that is turned back on, with an agent put in the menu since) waits for
    /// the person's yes.
    func takeBack(_ undo: UndoRequest, startingWithoutAsking agreed: [PromptEffects.Entry]) async {
        guard !isWorking else { return }
        isWorking = true
        isEditingConfig = true
        defer { isEditingConfig = false }
        let result = await actions.undoConfigEdit(target: undo.target, expecting: undo.expecting, replacing: undo.replacing, alongside: undo.alongside, startingWithoutAsking: agreed)
        if !result.held.isEmpty {
            pendingLoosening = PendingLoosening(change: .undo(undo), agents: result.held)
            isWorking = false
            return
        }
        configEdit = nil
        if let banner = undo.banner { editRefusal = result.notice.map { EditRefusal(notice: $0, tab: banner.tab, key: banner.key) } }
        say(result.notice)
        // The button that had the focus goes away with the banner or the row: VoiceOver is told what came of it.
        if result.change != nil { announce(localizer.string(.appChangeUndone)) }
        if undo.banner == nil { await openConfigPage(keepingDraft: textHasChanges) }
        await refreshEditable()
        isWorking = false
    }

    /// Writes the changes to the file that decides `key`, says what was done, and reads the editors again from the config, without the doctor.
    /// - Parameters:
    ///   - anchor: A key that the setting's table stands on (`AgentOptions.anchor`): the file that holds it decides when this Mac's own file does not write the setting itself.
    ///   - agreed: The agents the person said yes to starting without their permission prompts. A change that would make any other start so is held (`pendingLoosening`) and nothing is written.
    ///   - announcing: Whether VoiceOver is told what was changed. A text that is written while it is still being typed is not: the person is not waiting for an answer.
    ///   - alongside: Changes of the other file than `target`'s, made with these as one change and taken back by one Undo (`ConfigService.apply(shared:local:actor:)`).
    /// - Returns: Whether the change was made or there was nothing to change (the field that asked can show what the config says); `false` when it was refused, held for the person's yes,
    ///   or dropped because another change is being written.
    @discardableResult
    func edit(_ operations: [ConfigOperation], deciding key: String, anchor: String? = nil, target: ConfigTarget? = nil, alongside: [ConfigOperation]? = nil, saying message: LocalizedMessage,
              on tab: SetupTab, startingWithoutAsking agreed: [PromptEffects.Entry] = [], announcing: Bool = true) async -> Bool {
        guard !operations.isEmpty else { return true }
        guard !isWorking else { return false }
        isWorking = true
        isEditingConfig = true
        defer { isEditingConfig = false }
        drag = nil
        let result: SetupActions.ConfigEditResult
        if let alongside, let target {
            result = await actions.editConfig(operations, in: target, alongside: alongside, startingWithoutAsking: agreed)
        } else {
            result = await actions.editConfig(operations, deciding: key, anchor: anchor, target: target, startingWithoutAsking: agreed)
        }
        if !result.held.isEmpty {
            pendingLoosening = PendingLoosening(change: .edit(.init(operations: operations, key: key, anchor: anchor, target: target, message: message, tab: tab, alongside: alongside)), agents: result.held)
            isWorking = false
            return false
        }
        var done = true
        if let change = result.change, change.changed {
            let other = result.alongsideChange.map { ConfigService.UndoPart(target: $0.target, expecting: $0.afterDigest, replacing: $0.beforeDigest) }
            configEdit = ConfigEdit(message: message, key: key, tab: tab, digest: change.afterDigest, beforeDigest: change.beforeDigest, target: change.target,
                                    warnings: change.warnings + (result.alongsideChange?.warnings ?? []), alongside: other)
            editRefusal = nil
            if let made = configEdit { offerUndo(made) }
            say(nil)
            if announcing { announce(localizer.render(message)) }
        } else {
            editRefusal = result.notice.map { EditRefusal(notice: $0, tab: tab, key: key) }
            say(result.notice)
            done = result.notice == nil
        }
        await refreshEditable()
        isWorking = false
        return done
    }

    /// The person said yes to the held change: it is made, for the agents the alert named (a change that would now start more is asked about again). The alert hands over the change it
    /// showed: the alert's dismissal clears `pendingLoosening` before the task that this starts runs.
    func confirmLoosening(_ held: PendingLoosening) async {
        pendingLoosening = nil
        switch held.change {
        case .edit(let change):
            if await edit(change.operations, deciding: change.key, anchor: change.anchor, target: change.target, alongside: change.alongside, saying: change.message, on: change.tab,
                          startingWithoutAsking: held.agents) {
                fieldAnswerToken += 1
            }
        case .text(let text, let target, let digest):
            await save(text, target: target, over: digest, startingWithoutAsking: held.agents)
        case .proposal(let id, let digest):
            await approve(id, over: digest, startingWithoutAsking: held.agents)
        case .undo(let undo):
            await takeBack(undo, startingWithoutAsking: held.agents)
        }
    }

    /// The same for a caller that has only the model.
    func confirmLoosening() async {
        if let held = pendingLoosening { await confirmLoosening(held) }
    }

    /// The held change is forgotten, and the file was never touched. The alert calls this whichever button closed it.
    func cancelLoosening() {
        pendingLoosening = nil
    }

    /// The person said no: the held change is forgotten, and the field that raised it takes the config's text.
    func declineLoosening() {
        pendingLoosening = nil
        fieldAnswerToken += 1
    }

    /// The menu, the rows of the editors and the config's problems read again from the config, without the doctor: what an edit shows at once.
    func refreshEditable(updatingServices: Bool = true) async {
        #if PREVIEW
        if previewIsSimulated { return }
        #endif
        let started = ContinuousClock.now
        let read = await loader.configuration()
        let shown = read.shown
        // A change of the list, of the agents that its default has or of the language of their names makes the Quick Actions on disk differ from the config. The person made it here, so
        // they are written again at once, as Install or Repair would (a few files and one `pbs -update`); where there are none yet, setting up is still the person's to start.
        var services: DoctorCheck?
        if updatingServices { services = await loader.servicesCheck() }
        // From an older copy, or one that is not the one to keep, setup refuses (InstallError.notTheCopyToKeep), and the check says they differ.
        if services?.detail?.key == .doctorServicesDiffer, locationProblem == nil {
            _ = await actions.updateQuickActions()
            services = await loader.servicesCheck()
        }
        guard var current = snapshot, editedAt == nil || editedAt.map({ $0 <= started }) == true else { return }
        if let services, !checks.isEmpty { checks = checks.replacing(services) }
        editedAt = .now
        current.take(shown)
        current.configState = read.state
        snapshot = current
        forgetLaunchTestOfAnotherTerminal()
        closeLostDetails(in: shown)
        warmMenuIcons(in: current)
    }
}
