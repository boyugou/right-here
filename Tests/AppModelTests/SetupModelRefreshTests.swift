import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: reading the Mac again")
@MainActor
struct SetupModelRefreshTests {
    @Test func aChangedConfigDuringAReadQueuesOneNewReadInsteadOfLosingTheReturn() async throws {
        let mac = try Mac(activationQuietPeriod: .seconds(60)); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        let shellsBefore = mac.runner.calls.filter { $0.arguments.first == "-lic" }.count
        mac.runner.answerSlowly(.milliseconds(100))
        let read = Task { await mac.model.refresh() }
        #expect(await mac.eventually { mac.runner.calls.filter { $0.arguments.first == "-lic" }.count > shellsBefore })
        try mac.writeConfig("[general]\nterminal = \"terminal\"\n")
        let returning = Task { await mac.model.refreshOnActivation() }
        await Task.yield()
        await mac.model.refreshOnActivation()
        await returning.value
        await read.value
        #expect(mac.model.general?.terminal == "terminal")
        #expect(mac.runner.calls.filter { $0.arguments.first == "-lic" }.count == shellsBefore + 2, "the in-flight read and one new read answer both returns")
    }

    @Test func configRecoveryKeepsADraftThenOpensTheDiagnosedOverlayAfterRevert() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let original = "[general]\nterminal = \"ghostty\"\n"
        try mac.writeConfig(original)
        try "[general]\nterminal = 3\n".write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        mac.model.draftText = original + "# keep this draft\n"
        await mac.model.showConfigProblem()
        #expect(mac.model.selectedTab == .config && mac.model.configTarget == .shared)
        #expect(mac.model.draftText == original + "# keep this draft\n")
        #expect(mac.model.notice == .explained([.appConfigSaveBeforeSwitch]))
        await mac.model.revertConfigText()
        #expect(mac.model.notice == nil, "the instruction to save or revert no longer applies")
        await mac.model.showConfigProblem()
        #expect(mac.model.configTarget == .local && mac.model.draftText.contains("terminal = 3"))
        #expect(mac.model.notice == nil)
    }

    @Test func aMissingFileUnderADraftKeepsTheTextAvailableAndRefusesToRecreateIt() async throws {
        let mac = try Mac(activationQuietPeriod: .seconds(60)); defer { mac.cleanUp() }
        try mac.writeConfig()
        await mac.model.refresh()
        mac.model.selectedTab = .config
        await mac.model.openConfigPage()
        let draft = mac.model.draftText + "# keep this draft\n"
        mac.model.draftText = draft
        try FileManager.default.removeItem(at: mac.paths.configFile)
        await mac.model.refreshOnActivation()
        #expect(await mac.eventually { mac.model.configPage?.fileMovedUnderDraft == true })
        #expect(mac.model.draftText == draft && mac.model.configPage?.text != nil)
        await mac.model.saveConfigText()
        #expect(!FileManager.default.fileExists(atPath: mac.paths.configFile.path))
    }

    @Test func aQuickReturnAfterAConfigChangeDoesNotWaitForTheQuietPeriod() async throws {
        let mac = try Mac(activationQuietPeriod: .seconds(60)); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        try mac.writeConfig("[general]\nterminal = \"terminal\"\n")
        await mac.model.refreshOnActivation()
        #expect(mac.model.general?.terminal == "terminal")
    }

    @Test func aQuickReturnWithOnlyACommentChangeUpdatesTheDraftConflictWithoutRunningTheShell() async throws {
        let mac = try Mac(activationQuietPeriod: .seconds(60)); defer { mac.cleanUp() }
        let original = "[general]\nterminal = \"ghostty\"\n"
        try mac.writeConfig(original)
        await mac.model.refresh()
        mac.model.selectedTab = .config
        await mac.model.openConfigPage()
        mac.model.draftText += "# my draft\n"
        let shellCalls = mac.runner.calls.filter { $0.arguments.first == "-lic" }.count
        try mac.writeConfig(original + "# another editor\n")
        await mac.model.refreshOnActivation()
        #expect(mac.model.draftText == original + "# my draft\n")
        #expect(mac.model.configPage?.fileMovedUnderDraft == true)
        #expect(mac.runner.calls.filter { $0.arguments.first == "-lic" }.count == shellCalls)
        await mac.model.saveConfigText()
        #expect(try String(contentsOf: mac.paths.configFile, encoding: .utf8) == original + "# another editor\n")
    }

    @Test func theExternalEditorOpensTheFileSelectedOnTheConfigPage() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig()
        try "# local\n".write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8)
        await mac.model.refresh()
        mac.model.selectedTab = .config
        await mac.model.chooseConfigFile(.local)
        await mac.model.openConfig()
        #expect(mac.runner.calls.last { $0.executable == "/usr/bin/open" }?.arguments == ["-t", mac.paths.localConfigFile.path])
    }

    @Test func comingBackToTheAppReadsAgainOnlyAfterTheFirstLookAndNotWhileSomethingRuns() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refreshOnActivation()
        #expect(mac.runner.calls.isEmpty, "the app's own activation at launch must not start a second look beside the first")
        await mac.model.refresh()
        let after = mac.runner.calls.count
        try mac.writeConfig()
        await mac.model.refreshOnActivation()
        #expect(mac.runner.calls.count > after, "it did not look again")
        #expect(mac.model.configIsThere, "a config made meanwhile, by an AI assistant's setup, is seen")
    }

    @Test func comingBackToTheAppInQuickSuccessReadsOnlyOnce() async throws {
        // Each read starts the person's login shell, which runs their startup files: switching between windows must not run them at every switch.
        let mac = try Mac(activationQuietPeriod: .seconds(60)); defer { mac.cleanUp() }
        await mac.model.refresh()
        let after = mac.runner.calls.count
        for _ in 0..<5 { await mac.model.refreshOnActivation() }
        #expect(mac.runner.calls.count == after, "a read that is seconds old was read again")
        await mac.model.refresh()
        #expect(mac.runner.calls.count > after, "the refresh button always reads")
    }

    @Test func aFailedSetupIsShownUntilTheNextReadOfItsOwnAndNoLonger() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        try FileManager.default.createDirectory(at: mac.paths.configDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "in the way".write(to: mac.paths.configDirectory, atomically: true, encoding: .utf8)
        await mac.model.setUp()
        #expect(mac.model.setupReport?.step(.config)?.outcome == .failed, "the read that the setup ends with must not take its answer away")
        // An AI assistant (or `rh setup` in a terminal) makes the config meanwhile, and the person comes back to the window.
        try FileManager.default.removeItem(at: mac.paths.configDirectory)
        try mac.writeConfig()
        await mac.model.refreshOnActivation()
        #expect(mac.model.configIsThere && !mac.model.needsFirstRunChoice)
        #expect(mac.model.setupReport == nil, "the red mark of a config step that no longer matters stood next to a config that is there")
    }

    @Test func aSetupThatWentWellStaysAsTheListOfWhatItDid() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        await mac.model.setUp()
        let report = try #require(mac.model.setupReport)
        #expect(report.ok)
        let ok = [DoctorCheck(.config, status: .ok), DoctorCheck(.finderExtension, status: .ok)]
        mac.model.apply(SetupSnapshot(checks: ok, configFile: mac.paths.configFile, configExists: true, home: mac.home))
        #expect(mac.model.setupReport == report)
    }

    @Test func theExtensionIsLookedAtOnlyWhileTheWindowCanBeSeenAndTheLookStopsWhenItIsOn() async throws {
        let mac = try Mac(visible: false); defer { mac.cleanUp() }
        try mac.writeConfig()
        await mac.model.refresh()
        #expect(mac.model.summary.extensionNeedsSetup)
        let looksBefore = mac.runner.pluginkitLooks
        let readsBefore = mac.visibilityReads
        let watching = Task { await mac.model.watchExtension() }
        // A loaded machine may not run the loop at all within a fixed wait, and no look would then say nothing: it is waited for until it has gone round a few times.
        // A minute: under the load of every suite at once the main actor can be busy for many seconds, and this only has to wait for the loop to run.
        #expect(await mac.eventually(within: .seconds(60)) { mac.visibilityReads >= readsBefore + 3 }, "the loop never asked whether the window can be seen")
        #expect(mac.runner.pluginkitLooks == looksBefore, "a window nobody can see is not looked after")
        mac.showWindow(true)
        #expect(await mac.eventually { mac.runner.pluginkitLooks > looksBefore }, "it never looked")
        mac.runner.switchExtensionOn()
        #expect(await mac.eventually { !mac.model.summary.extensionNeedsSetup }, "the first-run card is replaced by the status once the switch is on")
        watching.cancel()
        await watching.value
    }

    @Test func theExtensionIsLookedAtAgainAfterItWasOnSoSwitchingItOffIsNoticed() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig()
        mac.runner.switchExtension(on: true)
        await mac.model.refresh()
        #expect(!mac.model.summary.extensionNeedsSetup)
        let watching = Task { await mac.model.watchExtension() }
        defer { watching.cancel() }
        let before = mac.runner.pluginkitLooks
        #expect(await mac.eventually { mac.runner.pluginkitLooks > before }, "once the extension is on nobody looks at it again, so switching it off is never seen")
        mac.runner.switchExtension(on: false)
        #expect(await mac.eventually { mac.model.summary.extensionNeedsSetup }, "the first-run card does not come back by itself when the extension is switched off")
    }

    /// Opening the app can be what stopped the extension, and nothing but a new registration starts it again. One that never starts is not registered without end.
    @Test func anExtensionThatFinderDoesNotRunIsRegisteredAgainThreeTimesAtMost() async throws {
        let app = try makeTemporaryDirectory().appendingPathComponent("Right Here.app")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: HostApp.extensionURL(in: app), withIntermediateDirectories: true)
        for (running, times) in [(["com.apple.finder"], 3), (["com.apple.finder", AppIdentity.extensionBundleID], 0)] as [(Set<String>, Int)] {
            let mac = try Mac(trial: false, app: app, running: running); defer { mac.cleanUp() }
            try mac.writeConfig()
            mac.runner.switchExtension(on: true)
            await mac.model.refresh()
            func registrations() -> Int { mac.runner.calls.filter { $0.arguments.first == "-a" }.count }
            let watching = Task { await mac.model.watchExtension() }
            // A minute, as above: with every suite running at once the loop can need many seconds for one round.
            #expect(await mac.eventually(within: .seconds(60)) { registrations() >= times }, "nobody registered it again")
            let before = mac.runner.pluginkitLooks
            #expect(await mac.eventually(within: .seconds(60)) { mac.runner.pluginkitLooks > before + 2 })
            watching.cancel()
            await watching.value
            #expect(registrations() == times)
        }
    }

    /// The extension can stop some seconds after the window opened. With one early look, that was seen half a minute later.
    @Test func anExtensionThatIsOnIsLookedAtSeveralTimesSoonAfterTheOpening() async throws {
        let mac = try Mac(idleInterval: .seconds(3600)); defer { mac.cleanUp() }
        try mac.writeConfig()
        mac.runner.switchExtension(on: true)
        await mac.model.refresh()
        let before = mac.runner.pluginkitLooks
        let watching = Task { await mac.model.watchExtension() }
        #expect(await mac.eventually(within: .seconds(60)) { mac.runner.pluginkitLooks >= before + 5 }, "only \(mac.runner.pluginkitLooks - before) looks")
        watching.cancel()
        await watching.value
        #expect(mac.runner.pluginkitLooks == before + 5, "after the early looks it waits for the long interval")
    }

    /// The look every few seconds asked less than the doctor and put "ok" in the place of its warning, two seconds after the window opened.
    @Test("A look keeps the warning of the first read", arguments: [true, false])
    func aLookKeepsAWarning(crashed: Bool) async throws {
        let mac = try Mac(running: crashed ? [] : ["com.apple.finder"]); defer { mac.cleanUp() }
        try mac.writeConfig()
        mac.runner.switchExtension(on: true)
        if crashed { try mac.writeCrashReport() }
        await mac.model.refresh()
        #expect(mac.model.check(.finderExtension)?.status == .warn)
        let before = mac.runner.pluginkitLooks
        let watching = Task { await mac.model.watchExtension() }
        #expect(await mac.eventually { mac.runner.pluginkitLooks > before + 2 })
        watching.cancel()
        await watching.value
        #expect(mac.model.check(.finderExtension)?.status == .warn)
        #expect(!mac.model.summary.extensionNeedsSetup)
    }

    @Test func aWindowThatIsClosedStopsTheLook() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig()
        await mac.model.refresh()
        let watching = Task { await mac.model.watchExtension() }
        #expect(await mac.eventually { mac.runner.pluginkitLooks > 1 })
        watching.cancel()
        await watching.value
        let looks = mac.runner.pluginkitLooks
        try await Task.sleep(for: .milliseconds(100))
        #expect(mac.runner.pluginkitLooks == looks, "the look went on after the window was closed")
    }
}
