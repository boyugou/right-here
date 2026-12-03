import Foundation
import RightHereCore
import RightHereKit

/// The checks of the text in the Config editor, kept for the text they were made for: the page asks for them twice for each keystroke (the problems and the Save button), and
/// on a large config each asking is a parse of the whole text.
@MainActor
final class DraftChecks {
    var text: String?
    var digest: String?
    private var found: [ConfigDiagnostic] = []

    func problems(of draft: String, digest fileDigest: String, with validation: ConfigDocument.Validation) -> [ConfigDiagnostic] {
        if text == draft, digest == fileDigest { return found }
        found = validation.problems(draft)
        text = draft
        digest = fileDigest
        return found
    }

    private var broughtFor: (draft: String, digest: String)?
    private var brought = false
    private var fileProblems: (digest: String, problems: [ConfigDiagnostic])?

    /// Whether saving the draft over `file` would bring an error into it: a text that is not TOML, or an error the file does not have. One the file has already is the person's to
    /// put right and no reason to keep them from saving another change, as it is no reason to refuse a change of `rh config` (`ConfigDiagnostic.errorsAdded`).
    func bringsErrors(_ draft: String, over file: String, digest fileDigest: String, with validation: ConfigDocument.Validation) -> Bool {
        if let broughtFor, broughtFor.draft == draft, broughtFor.digest == fileDigest { return brought }
        if fileProblems?.digest != fileDigest { fileProblems = (fileDigest, validation.problems(file)) }
        let before = fileProblems?.problems ?? []
        brought = !ConfigParser.canBeRead(draft)
            || !ConfigDiagnostic.errorsAdded(problems(of: draft, digest: fileDigest, with: validation), text: { _ in draft }, to: before, text: { _ in file }).isEmpty
        broughtFor = (draft, fileDigest)
        return brought
    }
}

/// What the setup window shows and does. The reads, the actions and the git work are asked of RightHereKit, which runs them off
/// the main actor; this class keeps the answers and asks again when it has to. A refresh that is asked for while one runs joins
/// it (RefreshLoop), so the answers arrive in the order they were asked for, and a poll never overwrites a newer answer.
