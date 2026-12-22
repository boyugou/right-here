import Foundation
import RightHereCore

/// Why there is no update, or why it was not installed. The installed app is then as it was.
public enum UpdateError: Error, Equatable, LocalizedFailure, LocalizedError {
    /// No connection, or an answer that cannot be used.
    case unreachable
    /// The file that came is not of the size GitHub names.
    case incomplete
    /// The disk image or the app in it is not signed by the developer of the running app and notarized by Apple, or it is not the version that was offered.
    case untrusted
    /// The version needs a newer macOS.
    case needsSystem(version: String, system: String)
    /// The app cannot be replaced: a build that no developer signed, a folder that cannot be written to, or macOS refused.
    case notReplaceable
    /// Another installation runs.
    case busy

    public var sentences: [LocalizedMessage] {
        switch self {
        case .unreachable: [.updateErrorUnreachable]
        case .incomplete: [.updateErrorIncomplete]
        case .untrusted: [.updateErrorUntrusted]
        case .needsSystem(let version, let system): [.updateErrorSystem(version, system)]
        case .notReplaceable: [.updateErrorNotReplaced]
        case .busy: [.updateErrorBusy]
        }
    }

    public var errorDescription: String? { text(in: .english) }
}
