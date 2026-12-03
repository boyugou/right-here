import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the first run")
@MainActor
struct SetupModelFirstRunTests {
    @Test func nothingIsClaimedBeforeTheFirstLookHasEnded() throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        #expect(mac.model.snapshot == nil)
        #expect(!mac.model.needsFirstRunChoice, "a window that has not looked must not claim a first run")
        #expect(!mac.model.configIsThere, "and must not offer what acts on a config")
        #expect(mac.model.summary.state == .checking)
    }

    @Test func aMacWithNoConfigIsOnItsFirstRunAfterTheLook() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        #expect(mac.model.needsFirstRunChoice && !mac.model.configIsThere)
        let offer = try #require(mac.model.offer)
        #expect(offer.terminals.map(\.id) == ["ghostty", "terminal"])
        #expect(mac.model.selectedTerminal == "ghostty" && mac.model.selectedEditor == "vscode", "the choices start from what the Mac has")
    }

    @Test func theChoicesStayThePersonsThroughEveryRefresh() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        mac.model.selectedTerminal = "terminal"
        mac.model.chooseAgent("codex", selected: true)
        await mac.model.refresh()
        #expect(mac.model.selectedTerminal == "terminal" && mac.model.selectedAgents == ["codex"])
    }

    @Test func aChosenAppThatDisappearsIsReplacedByAnAvailableDefault() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        mac.model.selectedTerminal = "terminal"
        mac.model.selectedEditor = "vscode"
        mac.model.chooseAgent("amp", selected: true)
        var snapshot = try #require(mac.model.snapshot)
        snapshot.offer?.terminals.removeAll { $0.id == "terminal" }
        snapshot.offer?.editors.removeAll()
        mac.model.apply(snapshot)
        #expect(mac.model.selectedTerminal == "ghostty")
        #expect(mac.model.selectedEditor == nil)
        #expect(mac.model.selectedAgents == ["amp"], "agent opt-ins do not depend on detection")
    }

    @Test func newlyAvailableAppsCanBecomeDefaultsAfterAnEmptyFirstRead() throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        var snapshot = SetupSnapshot(configFile: mac.paths.configFile, configExists: false, offer: SetupOffer(), home: mac.home)
        mac.model.apply(snapshot)
        #expect(mac.model.selectedTerminal == nil && mac.model.selectedEditor == nil)
        mac.model.chooseAgent("opencode", selected: true)
        snapshot.offer = SetupOffer(
            terminals: [.init(id: "terminal", name: "Terminal", available: true)],
            editors: [.init(id: "textedit", name: "TextEdit", available: true)])
        mac.model.apply(snapshot)
        #expect(mac.model.selectedTerminal == "terminal" && mac.model.selectedEditor == "textedit")
        #expect(mac.model.selectedAgents == ["opencode"])
    }

    @Test func retryingAgentDetectionKeepsManualChoicesAndSavesNewlyFoundAgents() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        #expect(mac.model.offer?.loginShellAnswered == false)
        mac.model.chooseAgent("amp", selected: true)
        mac.model.chooseAgent("claude", selected: true)
        mac.model.chooseAgent("claude", selected: false)

        mac.runner.answerShell("\ncodex\u{01}/bin/codex\nclaude\u{01}/bin/claude\n\u{01}rh-done\u{01}\n")
        await mac.model.refresh()
        #expect(mac.model.offer?.loginShellAnswered == true)
        #expect(mac.model.selectedAgents == ["amp", "codex"])

        mac.runner.answerShell("")
        await mac.model.refresh()
        #expect(mac.model.selectedAgents == ["amp", "codex"], "an unanswered check cannot establish that an agent disappeared")
        await mac.model.setUp()
        #expect(ConfigStore.load(paths: mac.paths).config.enabledAgents == ["codex", "amp"])
    }

    @Test func aPartialAnswerAddsConfirmedAgentsAndOnlyACompleteAnswerCanRemoveOne() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        mac.runner.answerShell("codex\u{01}/bin/codex\n\u{01}rh-done\u{01}\n")
        await mac.model.refresh()
        mac.runner.answerShell("claude\u{01}/bin/claude\n")
        await mac.model.refresh()
        #expect(mac.model.offer?.loginShellAnswered == false)
        #expect(mac.model.selectedAgents == ["codex", "claude"])
        mac.runner.answerShell("claude\u{01}/bin/claude\n\u{01}rh-done\u{01}\n")
        await mac.model.refresh()
        #expect(mac.model.selectedAgents == ["claude"])
    }

    @Test func choicesCanBeEditedDuringARetryAndSubmittedWhenItFinishes() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        mac.runner.answerSlowly(.milliseconds(70))
        mac.runner.answerShell("codex\u{01}/bin/codex\n\u{01}rh-done\u{01}\n")
        let retry = Task { await mac.model.refresh() }
        let started = await mac.eventually { mac.model.isRefreshing }
        #expect(started)
        mac.model.chooseAgent("amp", selected: true)
        #expect(!mac.model.canSubmitFirstRun)
        await mac.model.setUp()
        #expect(!mac.configExists)
        await retry.value
        #expect(mac.model.canSubmitFirstRun && mac.model.selectedAgents == ["codex", "amp"])
    }

    @Test func installOrRepairAndOpenConfigNeverMakeTheConfigBeforeOrDuringTheFirstRun() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        // Before the first look has ended (the window is on screen while the login shell is asked), and then on the first run itself.
        for _ in 0..<2 {
            await mac.model.repair()
            await mac.model.openConfig()
            #expect(!mac.configExists, "a config was made from what was found, and the choice the first run asks for was skipped")
            #expect(mac.model.notice?.isProblem == true)
            #expect(!mac.runner.calls.contains { $0.executable == "/usr/bin/open" }, "an editor was asked to open a file that is not there")
            await mac.model.refresh()
        }
        #expect(mac.model.needsFirstRunChoice, "the chooser is still what the window shows")
    }

    @Test func setUpMakesTheConfigFromTheChoicesAndTheChooserGoes() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        mac.model.selectedTerminal = "terminal"
        mac.model.selectedEditor = "vscode"
        mac.model.chooseAgent("claude", selected: true)
        await mac.model.setUp()
        let config = ConfigStore.load(paths: mac.paths).config
        #expect(mac.configExists && config.terminal == "terminal" && config.editor == "vscode" && config.enabledAgents == ["claude"])
        #expect(!mac.model.needsFirstRunChoice && mac.model.configIsThere)
        #expect(mac.model.setupReport?.step(.config)?.outcome == .created)
        #expect(mac.model.setupAttempt == 1)
        #expect(!mac.model.isWorking && !mac.model.isSettingUp, "the buttons are on again once the state has been read")
    }

    @Test func aSecondPressWhileTheFirstRunsStartsNothing() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        async let first: Void = mac.model.setUp()
        async let second: Void = mac.model.setUp()
        _ = await (first, second)
        #expect(mac.model.setupAttempt == 1, "the whole setup ran twice")
        #expect(mac.model.setupReport?.step(.config)?.outcome == .created, "and the second run found a config the first had made")
    }

    @Test func aSetUpThatDoesNotComeOutLeavesTheChooserAndTheAnswerForTheWindowToShow() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        // A file where the config folder goes: the config cannot be made, the other steps are.
        try FileManager.default.createDirectory(at: mac.paths.configDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "in the way".write(to: mac.paths.configDirectory, atomically: true, encoding: .utf8)
        await mac.model.setUp()
        #expect(mac.model.needsFirstRunChoice, "there is still no config, so the chooser stays")
        #expect(mac.model.setupReport?.step(.config)?.outcome == .failed, "and the report is there for the window to show above it")
        #expect(mac.model.notice?.isProblem == true)
        #expect(mac.model.setupAttempt == 1)
    }

    @Test func theButtonsStayOffUntilTheStateHasBeenReadAgain() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        // The chooser is drawn until the read after the setup says there is a config; a button that is on meanwhile starts the whole setup again.
        var readingWhileIdle = false
        let observer = Task { @MainActor in
            while !Task.isCancelled {
                if mac.model.isRefreshing && !mac.model.isWorking { readingWhileIdle = true }
                await Task.yield()
            }
        }
        await mac.model.setUp()
        observer.cancel()
        await observer.value
        #expect(!readingWhileIdle)
    }

    @Test func anAppOnADiskImageSetsNothingUpAndSaysSoBeforeAnythingIsTried() async throws {
        let mac = try Mac(helper: "/Volumes/Right Here 0.3.0/Right Here.app/Contents/Helpers/rh"); defer { mac.cleanUp() }
        #expect(mac.model.locationProblem != nil)
        await mac.model.refresh()
        await mac.model.setUp()
        #expect(!mac.configExists && mac.model.setupAttempt == 0 && !mac.model.isWorking)
        try mac.writeConfig()
        await mac.model.refresh()
        await mac.model.repair()
        #expect(mac.model.setupAttempt == 0, "Install or Repair from a disk image would point the runner script into it")
        #expect(!FileManager.default.fileExists(atPath: Installer(home: mac.home).runnerScript.path))
        let fine = try Mac(); defer { fine.cleanUp() }
        #expect(fine.model.locationProblem == nil)
    }
}
