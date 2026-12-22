import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: how long a change waits")
@MainActor
struct SetupModelPatienceTests {
    @Test func theWindowsOwnChangeWaitsLongerThanAWriteOfTheConfigTakesOnABusyMac() throws {
        // The tests give each window their own patience, so the window's own is held here: at least a second, which a write of the config with its lock and its history stays under.
        let home = try makeTemporaryDirectory(); defer { try? FileManager.default.removeItem(at: home) }
        let facts = FakeSystemFacts(homeDirectory: home)
        let paths = RHPaths(environment: [:], home: home)
        let helper = try Mac.makeHelper(in: home)
        let model = SetupModel(loader: SetupLoader(facts: facts, paths: paths, runner: FakeProcessRunner(), helperPath: helper),
                               actions: SetupActions(facts: facts, paths: paths, runner: FakeProcessRunner(), helperPath: helper, trialHome: home),
                               updates: ScriptedReleases().model(for: home, paths: paths), facts: facts, helper: helper, windowIsVisible: { false })
        #expect(model.patience >= .seconds(1), "\(model.patience)")
    }
}
