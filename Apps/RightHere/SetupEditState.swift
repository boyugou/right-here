import Foundation
import RightHereCore
import RightHereKit

/// Why a change made in one of the editors was refused (the list had been changed by something else, the config has an error), said on the page where it was made.
struct EditRefusal: Equatable, Sendable {
    var notice: SetupNotice
    var tab: SetupTab
    /// The setting that was being changed, so that a page with two editors says it where the change was made.
    var key: String
}

/// What the last change made in one of the editors did, so that the window can say it and take it back.
struct ConfigEdit: Equatable, Sendable {
    var message: LocalizedMessage
    /// The setting that decided which file the change went to; taking it back is asked of that file.
    var key: String
    /// The page it was made on, which is where it is said.
    var tab: SetupTab
    /// The digest of the text the change wrote: Undo takes back this change and no other.
    var digest: String?
    /// The digest of the text it replaced: a file that someone else changed and changed back to `digest` is not this change's.
    var beforeDigest: String?
    /// The file the change was made in. Undo goes to that file: the file that decides the setting may be another one by then (a change that took the setting out of this Mac's own file).
    var target: ConfigTarget = .shared
    /// What the config says is wrong now that was not before the change, in the config's own words (an item of the menu that names an agent that was taken out).
    var warnings: [String] = []
    /// The other file's part, for a change of both made as one: Undo takes back both.
    var alongside: ConfigService.UndoPart?
}

/// A change that would make agents start without their permission prompts, held until the person says yes: the window is the person and nothing stops it, but it does not take the yes for
/// granted, whichever way the change comes (a control, the Config page's text, Apply on an assistant's proposal, an Undo). The yes makes it for the agents the alert named and no others
/// (`ConfigService.apply(startingWithoutAsking:)`, under the lock of the write): when the files were changed while the alert was up so that it would start more, it is asked again.
struct PendingLoosening: Equatable, Sendable {
    enum Change: Equatable, Sendable {
        /// A change of a control (`SetupModel.edit`).
        case edit(Edit)
        /// The Config page's text, saved over the text whose digest this is.
        case text(String, target: ConfigTarget, digest: String)
        /// An assistant's proposal, made on the files its card was drawn for.
        case proposal(String, digest: String)
        case undo(UndoRequest)
    }

    struct Edit: Equatable, Sendable {
        var operations: [ConfigOperation]
        var key: String
        var anchor: String?
        var target: ConfigTarget?
        var message: LocalizedMessage
        var tab: SetupTab
        /// The changes of the other file, made with these as one.
        var alongside: [ConfigOperation]?
    }

    var change: Change
    /// The agents it would start without asking, with the flag each gets.
    var agents: [PromptEffects.Entry]
}

/// The repository and worktree shown when the removal question opens, independent of any later selection.
struct WorktreeRemovalRequest: Equatable, Sendable {
    let row: WorktreeRow
    let repository: URL
}

/// A worktree whose removal would delete files git ignores (a `.env`, a local database), which exist only there: held until the person agrees to lose exactly these.
struct PendingIgnoredRemoval: Equatable, Sendable {
    var request: WorktreeRemovalRequest
    var files: [String]
}

/// A change on the window's undo stack. Undo in the Edit menu takes back this change and no other, whatever page is shown by then.
@MainActor
final class UndoableEdit {
    let edit: ConfigEdit

    init(_ edit: ConfigEdit) { self.edit = edit }
}

/// What an Undo takes back: the change the banner says, or the newest of the Config page's recent changes, each held to the text it left and the one it replaced (`ConfigService.undo(expecting:replacing:)`).
struct UndoRequest: Equatable, Sendable {
    var target: ConfigTarget
    var expecting: String?
    var replacing: String?
    /// The banner's change, under whose editor a refusal is said; `nil` for the Config page's Undo.
    var banner: ConfigEdit?
    /// The other file's part of a change of both, taken back with it.
    var alongside: ConfigService.UndoPart?
}
