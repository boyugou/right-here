import Foundation
import Testing
import RightHereCore
import RightHereKit
import RightHereUpdates
@testable import AppModel

@Suite("The setup window's model: updates")
@MainActor
struct SetupModelUpdateTests {
    private func started(_ config: String = "[general]\nagents = []\n") async throws -> Mac {
        let mac = try Mac()
        mac.runner.switchExtensionOn()
        try mac.writeConfig(config)
        await mac.model.refresh()
        return mac
    }

    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func record(_ mac: Mac) -> UpdateRecord { UpdateRecordStore(paths: mac.paths, environment: [:]).read() }

    @Test func nothingIsAskedOfGitHubUntilThePersonAnswers() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.releases.publish("1.5.0")
        await mac.model.lookForUpdate()
        #expect(mac.releases.asked == 0 && mac.model.updates.state == .idle)
        #expect(mac.model.snapshot?.checksForUpdates == nil)
        await mac.model.setChecksForUpdates(false)
        #expect(text(mac).contains("[updates]\ncheck = false"))
        await mac.model.lookForUpdate()
        #expect(mac.releases.asked == 0)
        #expect(!mac.model.asksAboutUpdates)
    }

    @Test func sayingYesIsWrittenAndAsksAtOnce() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.releases.publish("1.5.0")
        await mac.model.setChecksForUpdates(true)
        #expect(text(mac).contains("[updates]\ncheck = true"))
        #expect(mac.releases.asked == 1)
        #expect(mac.model.updates.state == .available(AppRelease(version: "1.5.0", size: 5)))
        #expect(mac.model.lastAnnouncement == "Right Here 1.5.0 is available")
    }

    @Test func theWindowAsksWhenACheckIsDueOrAVersionWaitsAndNotAtEveryLook() async throws {
        let mac = try await started("[updates]\ncheck = true\n"); defer { mac.cleanUp() }
        mac.releases.publish("1.4.6")
        await mac.model.lookForUpdate()
        await mac.model.lookForUpdate()
        #expect(mac.releases.asked == 1 && mac.model.updates.state == .idle)
        // The check of a click in Finder found a version: the window needs its notes, whatever the time.
        try UpdateRecordStore(paths: mac.paths, environment: [:]).update { $0.newest = "1.5.0" }
        mac.releases.publish("1.5.0", notes: "- New.")
        await mac.model.lookForUpdate()
        #expect(mac.model.updates.state == .available(AppRelease(version: "1.5.0", notes: "- New.", size: 5)))
    }

    @Test func aSkippedVersionIsNotOfferedAgainUntilThePersonAsks() async throws {
        let mac = try await started("[updates]\ncheck = true\n"); defer { mac.cleanUp() }
        mac.releases.publish("1.5.0")
        await mac.model.lookForUpdate()
        mac.model.updates.skip()
        #expect(mac.model.updates.state == .idle && record(mac).skipped == "1.5.0")
        await mac.model.lookForUpdate()
        #expect(mac.model.updates.state == .idle)
        await mac.model.checkForUpdates()
        #expect(mac.model.updates.state == .available(AppRelease(version: "1.5.0", size: 5)))
        #expect(record(mac).skipped == nil)
    }

    @Test func checkForUpdatesSaysWhatCameOfItOnTheOverview() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.releases.publish("1.4.6")
        await mac.model.checkForUpdates()
        #expect(mac.model.selectedTab == .overview && mac.model.updates.state == .newest)
        mac.releases.loseConnection()
        await mac.model.checkForUpdates()
        #expect(mac.model.updates.state == .failed(.unreachable, nil))
        #expect(mac.model.lastAnnouncement == "Right Here could not get the newest version from GitHub. Try again later.")
    }

    @Test func aLookWithoutAConnectionSaysNothing() async throws {
        let mac = try await started("[updates]\ncheck = true\n"); defer { mac.cleanUp() }
        mac.releases.loseConnection()
        await mac.model.lookForUpdate()
        #expect(mac.releases.asked == 1 && mac.model.updates.state == .idle)
    }

    @Test func anInstallationReplacesTheAppAndQuits() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        let plist = mac.home.appendingPathComponent("Applications/Right Here.app/Contents/Info.plist")
        #expect(!FileManager.default.fileExists(atPath: plist.path))
        mac.releases.publish("1.5.0")
        await mac.model.checkForUpdates()
        await mac.model.installUpdate()
        #expect(mac.releases.quits == 1 && mac.model.updates.opensAgain)
        #expect(FileManager.default.fileExists(atPath: plist.path))
    }

    @Test func anUpdateOfAnotherSignerIsRefusedAndTheAppGoesOn() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.releases.publish("1.5.0")
        mac.releases.signAsSomebodyElse()
        await mac.model.checkForUpdates()
        await mac.model.installUpdate()
        #expect(mac.model.updates.state == .failed(.untrusted, AppRelease(version: "1.5.0", size: 5)))
        #expect(mac.releases.quits == 0 && !mac.model.updates.opensAgain && !mac.model.isWorking)
    }

    @Test func onlyAnOlderVersionThatOpenedThisOneCountsAsAnUpdate() {
        #expect(UpdateModel.replacedVersion(in: ["app", "--updated-from", "1.0.0"]) == "1.0.0")
        #expect(UpdateModel.replacedVersion(in: ["app", "--updated-from", AppIdentity.version]) == nil)
        #expect(UpdateModel.replacedVersion(in: ["app", "--updated-from"]) == nil)
        #expect(UpdateModel.replacedVersion(in: ["app", "--updated-from", "x"]) == nil)
        #expect(UpdateModel.replacedVersion(in: ["app"]) == nil)
        #expect(UpdateModel.reopening(URL(fileURLWithPath: "/Applications/Right Here.app"), from: "1.4.6").arguments
            == ["-n", "/Applications/Right Here.app", "--args", "--updated-from", "1.4.6"])
    }

    @Test func theFirstLaunchAfterAnUpdateWritesTheRunnerScriptAndRestartsOnlyAnExtensionThatIsOn() async throws {
        for wasOn in [true, false] {
            let mac = try Mac(); defer { mac.cleanUp() }
            mac.runner.switchExtension(on: wasOn)
            try mac.writeConfig()
            let bundle = mac.home.appendingPathComponent("Applications/Right Here.app")
            let actions = SetupActions(facts: mac.facts, paths: mac.paths, runner: mac.runner, helperPath: bundle.appendingPathComponent("Contents/Helpers/rh").path, app: bundle, trialHome: mac.home)
            await actions.finishUpdate(pause: .zero)
            let runnerScript = Installer(home: mac.home).runnerScript
            #expect(FileManager.default.fileExists(atPath: runnerScript.path))
            let changes = mac.runner.calls.filter { $0.executable == "/usr/bin/pluginkit" && $0.arguments.first != "-m" }.map { $0.arguments.prefix(2).joined(separator: " ") }
            #expect(changes.first?.hasPrefix("-a ") == true)
            #expect(mac.runner.calls.contains { $0.executable.hasSuffix("/lsregister") && $0.arguments == ["-f", HostApp.panelURL(in: bundle).path] }, "the new version's panel")
            #expect(Array(changes.dropFirst()) == (wasOn ? ["-e ignore", "-e use"] : []), "the person's choice stays theirs")
        }
    }
}
