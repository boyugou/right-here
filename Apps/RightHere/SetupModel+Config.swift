import AppKit
import RightHereCore
import RightHereKit

extension SetupModel {
    // MARK: The Config page

    func showConfigProblem() async {
        guard !isWorking else { return }
        let target = await actions.configRecoveryTarget()
        guard !isWorking else { return }
        if target != configTarget, textHasChanges {
            select(.config)
            say(.explained([.appConfigSaveBeforeSwitch]))
            await openConfigPage(keepingDraft: true)
            return
        }
        say(nil)
        if target != configTarget {
            configTarget = target
            configPage = nil
        }
        select(.config)
        await openConfigPage(keepingDraft: true)
    }

    /// The text the file has and the draft differ: there is something to save, and something that a change of file or a reload would throw away.
    var textHasChanges: Bool {
        guard let text = configPage?.text else { return false }
        return draftText != text.text
    }

    /// What the config says about the text in the editor, as it is typed: errors and warnings, each with its line.
    var draftProblems: [ConfigDiagnostic] {
        guard let validation = configPage?.validation else { return [] }
        return draftChecks.problems(of: draftText, digest: configPage?.text?.digest ?? "", with: validation)
    }

    /// Whether Save would bring an error into the file (`DraftChecks.bringsErrors`): what the button waits for. An error the file has already is listed with the others and does not.
    var draftBringsErrors: Bool {
        guard let validation = configPage?.validation, let text = configPage?.text else { return false }
        return draftChecks.bringsErrors(draftText, over: text.text, digest: text.digest, with: validation)
    }

    /// Reads the page: the file's text, the proposals that wait and the changes that can be taken back. A draft the person has typed is kept when `keepingDraft`.
    func openConfigPage(keepingDraft: Bool = false) async {
        #if PREVIEW
        if previewIsSimulated { return }
        #endif
        let target = configTarget
        var page = await actions.configPage(target: target)
        guard target == configTarget else { return }
        if keepingDraft, textHasChanges, let started = configPage?.text {
            // The draft started from `started`, and a save is held to that text: a file that something else changed since is not thrown away by a save, and the page says so.
            page.fileMovedUnderDraft = page.text?.digest != started.digest || page.problem != nil
            page.text = started
        } else if !(keepingDraft && textHasChanges) {
            draftText = page.text?.text ?? ""
        }
        configPage = page
        if var current = snapshot, current.proposals != page.proposals.map(\.proposal) {
            current.proposals = page.proposals.map(\.proposal)
            snapshot = current
        }
    }

    /// Switches between the shared file and this Mac's own. Not while the text has changes: the person saves or reverts first, so that nothing they typed is lost.
    func chooseConfigFile(_ target: ConfigTarget) async {
        guard target != configTarget, !textHasChanges, !isWorking else { return }
        say(nil)
        configTarget = target
        configPage = nil
        await openConfigPage()
    }

    /// Saves the text, when the file is still what it was when the page read it; a text that does not read, or a file that was changed meanwhile, is said and the draft stays. A text that would
    /// make agents start without their permission prompts waits for the person's yes, as the same change of a control does; after a no the draft stays.
    func saveConfigText() async {
        guard let text = configPage?.text, textHasChanges else { return }
        await save(draftText, target: configTarget, over: text.digest, startingWithoutAsking: [])
    }

    func save(_ draft: String, target: ConfigTarget, over digest: String, startingWithoutAsking agreed: [PromptEffects.Entry]) async {
        guard !isWorking else { return }
        isWorking = true
        let result = await actions.saveConfigText(draft, target: target, unchangedSince: digest, startingWithoutAsking: agreed)
        if !result.held.isEmpty {
            pendingLoosening = PendingLoosening(change: .text(draft, target: target, digest: digest), agents: result.held)
            isWorking = false
            return
        }
        if let change = result.change {
            configEdit = nil
            say(nil)
            if change.changed { announce(localizer.string(.appConfigSaved)) }
        } else {
            say(result.notice)
        }
        await openConfigPage(keepingDraft: result.change == nil)
        await refreshEditable()
        isWorking = false
    }

    /// Throws the changes in the editor away and reads the file again.
    func revertConfigText() async {
        guard !isWorking else { return }
        say(nil)
        await openConfigPage()
    }

    /// Takes back the newest of the recent changes that the page shows, whoever made it: not a change made after it that the page has not shown yet (that is refused, and the page shows it).
    func undoConfigChange() async {
        guard let row = configPage?.history.first else { return }
        await takeBack(UndoRequest(target: configTarget, expecting: row.afterDigest, replacing: row.beforeDigest), startingWithoutAsking: [])
    }

    /// Makes a change an assistant proposed, after the person has looked at it on the page: on the files its card was drawn for. One that would make agents start without their permission
    /// prompts is held for the person's yes in the alert that every change of the window raises, naming each agent and its flag: the card said that it switches the prompts off, and what it
    /// comes to depends on what the files hold when Apply is pressed.
    func approveProposal(_ id: String) async {
        guard !isWorking else { return }
        guard let digest = configPage?.proposals.first(where: { $0.id == id })?.digest else {
            // A card with no change drawn has no Apply: there is nothing the person looked at.
            say(.proposalStale)
            await openConfigPage(keepingDraft: textHasChanges)
            return
        }
        await approve(id, over: digest, startingWithoutAsking: [])
    }

    func approve(_ id: String, over digest: String, startingWithoutAsking agreed: [PromptEffects.Entry]) async {
        guard !isWorking else { return }
        isWorking = true
        let result = await actions.approveProposal(id, unchangedSince: digest, startingWithoutAsking: agreed)
        if !result.held.isEmpty {
            pendingLoosening = PendingLoosening(change: .proposal(id, digest: digest), agents: result.held)
            isWorking = false
            return
        }
        if result.change != nil {
            configEdit = nil
            // The card and its Apply go away: VoiceOver is told what came of it.
            announce(localizer.string(.appEditSaved))
        }
        say(result.change == nil ? result.notice : nil)
        await openConfigPage(keepingDraft: textHasChanges)
        await refreshEditable()
        isWorking = false
    }

    func dismissProposal(_ id: String) async {
        guard !isWorking else { return }
        isWorking = true
        say(await actions.dismissProposal(id))
        await openConfigPage(keepingDraft: textHasChanges)
        // A read that began before the dismissal still counts the proposal: the editors are read again, which marks what is shown as newer than such a read.
        await refreshEditable()
        isWorking = false
    }
}
