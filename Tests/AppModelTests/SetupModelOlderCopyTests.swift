import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: an older copy of the app")
@MainActor
struct SetupModelOlderCopyTests {
    @Test func anOldCopyKnowsTheNewerOneThatIsInstalledAndTheNewestKnowsNone() throws {
        let old = try Mac(helper: "/Users/tester/Applications/Right Here.app/Contents/Helpers/rh", copies: [
            AppCopy(path: "/Users/tester/Applications/Right Here.app", version: "0.3.2"), AppCopy(path: "/Applications/Right Here.app", version: "99.0")])
        defer { old.cleanUp() }
        #expect(old.model.newerCopy?.path == "/Applications/Right Here.app")
        #expect(old.model.runningCopy == AppCopy(path: "/Users/tester/Applications/Right Here.app", version: AppIdentity.version))
        let newest = try Mac(copies: [AppCopy(path: "/Applications/Right Here.app", version: AppIdentity.version), AppCopy(path: "/Applications/Old/Right Here.app", version: "0.3.2")])
        defer { newest.cleanUp() }
        #expect(newest.model.newerCopy == nil)
        #expect(newest.model.otherCopies.map(\.path) == ["/Applications/Old/Right Here.app"], "the copies the check says to move to the Trash, which its button shows")
    }
}
