import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: what Install or Repair shows while it runs and when it ends")
@MainActor
struct SetupModelRepairFeedbackTests {
    @Test func aRepairSaysWhatItDoesWhileItRunsAndHowItCameOutWhenItEnds() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = []\n")
        // The installed app's extension is registered, as on a Mac that has the app; a repair here cannot install the app.
        mac.runner.switchExtensionOn()
        await mac.model.refresh()
        mac.runner.answerSlowly(.milliseconds(100))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.setupPhase != nil }, "the window said nothing while the repair ran")
        #expect(mac.model.isRepairing, "the button that was pressed shows that it runs")
        await repair.value
        #expect(mac.model.setupPhase == nil && !mac.model.isWorking && !mac.model.isRepairing)
        #expect(mac.model.check(.finderExtension) != nil, "a trial's repair leaves the extension's row out of its checks; the window reads them itself then")
        let changed = try #require(mac.model.setupReport.map(SetupModel.changedPieces))
        #expect(!changed.isEmpty, "a first repair writes the runner script, the link and the Quick Actions")
        #expect(mac.model.repairOutcome == .repaired(changed: changed.count))
        #expect(mac.model.lastAnnouncement?.hasPrefix(Localizer.system.string(.appRepairDone)) == true, "VoiceOver is told it ended: \(mac.model.lastAnnouncement ?? "nothing")")

        await mac.model.repair()
        #expect(mac.model.repairOutcome == .repaired(changed: 0), "a second repair finds everything in place, and says so")
        mac.model.select(.agents)
        #expect(mac.model.repairOutcome == nil, "what a repair said goes with the page it was pressed on")
    }

    /// A check that still asks for Install or Repair after one ran is named: the button stays the window's main one, and "done" alone read as a press that did nothing.
    @Test func aRepairThatLeavesACheckAskingForItSaysWhichOne() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = []\n")
        mac.runner.switchExtensionOn()
        mac.runner.keepRegistered("/Users/tester/Downloads/Right Here.app/Contents/PlugIns/FinderExtension.appex")
        await mac.model.refresh()
        #expect(mac.model.repairIsWanted, "two registered copies ask for Install or Repair")
        await mac.model.repair()
        guard case .repairLeft(let titles)? = mac.model.repairOutcome else { Issue.record("\(String(describing: mac.model.repairOutcome))"); return }
        #expect(titles == [mac.model.check(.finderExtension)?.title(in: Localizer.system)].compactMap(\.self))
        #expect(mac.model.repairOutcome?.isProblem == true)
    }

    @Test func aRepairReplacesTheLastNoticeAndSaysItsOwnOnlyOnThePageItWasPressedOn() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = []\n")
        await mac.model.refresh()
        mac.model.say(.listChanged)
        await mac.model.repair()
        #expect(mac.model.notice == nil, "the refusal of an earlier change stayed in the sidebar after a repair that worked")
        mac.runner.answerSlowly(.milliseconds(100))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.setupPhase != nil })
        mac.model.select(.folders)
        await repair.value
        #expect(mac.model.repairOutcome == nil, "the line under the header is for the page the button was pressed on")
    }

    @Test func aCopyOfTheSameVersionThatIsNotTheOneToKeepSetsNothingUp() async throws {
        // The doctor says to keep one of two copies of one version; the other set everything up for itself and was then moved to the Trash.
        let mac = try Mac(helper: "/Applications/Old/Right Here.app/Contents/Helpers/rh",
                          copies: [AppCopy(path: "/Applications/Right Here.app", version: AppIdentity.version), AppCopy(path: "/Applications/Old/Right Here.app", version: AppIdentity.version)])
        defer { mac.cleanUp() }
        #expect(mac.model.newerCopy?.path == "/Applications/Right Here.app" && !mac.model.canSetUp)
        let kept = try Mac(copies: [AppCopy(path: "/Applications/Right Here.app", version: AppIdentity.version), AppCopy(path: "/Applications/Old/Right Here.app", version: AppIdentity.version)])
        defer { kept.cleanUp() }
        #expect(kept.model.newerCopy == nil && kept.model.canSetUp, "the copy to keep sets up")
    }

    @Test func aCopyThatIsTrashedOrInstalledWhileTheWindowIsOpenIsSeenAtTheNextRead() async throws {
        let mac = try Mac(helper: "/Applications/Old/Right Here.app/Contents/Helpers/rh",
                          copies: [AppCopy(path: "/Applications/Right Here.app", version: "99.0"), AppCopy(path: "/Applications/Old/Right Here.app", version: AppIdentity.version)])
        defer { mac.cleanUp() }
        #expect(!mac.model.canSetUp)
        // The newer copy was moved to the Trash: the next read finds only this one, which may set Right Here up again.
        mac.model.apply(SetupSnapshot(configFile: mac.paths.configFile, home: mac.home, installedCopies: [AppCopy(path: "/Applications/Old/Right Here.app", version: AppIdentity.version)]))
        #expect(mac.model.newerCopy == nil && mac.model.canSetUp && mac.model.otherCopies.isEmpty)
        // And a newer one installed meanwhile is seen the same way.
        mac.model.apply(SetupSnapshot(configFile: mac.paths.configFile, home: mac.home, installedCopies: [AppCopy(path: "/Applications/Right Here.app", version: "99.1"), AppCopy(path: "/Applications/Old/Right Here.app", version: AppIdentity.version)]))
        #expect(mac.model.newerCopy?.version == "99.1" && !mac.model.canSetUp)
    }

    @Test func anOlderCopySetsNothingUpWhileANewerOneIsInstalled() async throws {
        // A person opened 0.3.2 by mistake and pressed Install or Repair: the runner script, the Quick Actions and the Finder extension then ran the old rh.
        let mac = try Mac(helper: "/Users/tester/Applications/Right Here.app/Contents/Helpers/rh",
                          copies: [AppCopy(path: "/Applications/Right Here.app", version: "99.0"), AppCopy(path: "/Users/tester/Applications/Right Here.app", version: "0.3.2")])
        defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        #expect(!mac.model.canSetUp)
        await mac.model.repair()
        #expect(mac.model.setupAttempt == 0 && !FileManager.default.fileExists(atPath: Installer(home: mac.home).runnerScript.path))
    }

    @Test func anOlderCopyDoesNotRewriteTheQuickActionsToRunItsOwnRh() async throws {
        let mac = try Mac(helper: "/Users/tester/Applications/Right Here.app/Contents/Helpers/rh",
                          copies: [AppCopy(path: "/Applications/Right Here.app", version: "99.0"), AppCopy(path: "/Users/tester/Applications/Right Here.app", version: "0.3.2")])
        defer { mac.cleanUp() }
        #expect(mac.model.newerCopy != nil)
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        // The Quick Actions the newer copy made.
        _ = await SetupActions(facts: mac.facts, paths: mac.paths, runner: mac.runner, helperPath: "/Applications/Right Here.app/Contents/Helpers/rh",
                               trialHome: mac.home).repair()
        await mac.model.refresh()
        let before = Installer(home: mac.home).installedServices()
        #expect(!before.isEmpty)
        #expect(mac.model.check(.services)?.status == .ok, "what the newer copy made is what the config asks for")
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        #expect(Installer(home: mac.home).installedServices() == before, "the old copy wrote the Quick Actions to run its own rh")
        #expect(mac.model.check(.services)?.status == .warn, "they were not written again, and the window says at once that they differ from the config")
    }

    @Test func theFirstRunHasNoBadgeAndInstallOrRepairIsTheMainButtonOnlyWhenACheckAsksForIt() async throws {
        // On the first run the checks find what Set Up makes: a badge of 5 said something was wrong before the person had done anything.
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        #expect(mac.model.needsFirstRunChoice && SetupTab.allCases.allSatisfy { mac.model.badge(for: $0) == nil })
        #expect(!mac.model.repairIsWanted)
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = []\n")
        await mac.model.refresh()
        #expect(mac.model.repairIsWanted, "nothing is installed yet: the runner script's check says to press Install or Repair")
        mac.runner.switchExtensionOn()
        await mac.model.repair()
        #expect(!mac.model.checks.contains { $0.id == .finderRunner && $0.status != .ok })
        #expect(!mac.model.repairIsWanted, "after a repair nothing asks for it, and the step that is next keeps the main button: \(mac.model.checks.filter { $0.fix != nil }.map { "\($0.id.rawValue) \($0.fix?.key.rawValue ?? "")" })")
    }

    @Test func whatACopyButtonSaidGoesWithItsPage() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        mac.model.select(.ai)
        mac.model.say(.promptCopied)
        mac.model.select(.agents)
        #expect(mac.model.notice == nil)
        mac.model.say(.listChanged)
        mac.model.select(.folders)
        #expect(mac.model.notice == .listChanged, "a notice of something else stays")
    }

    @Test func aRepairThatFailsSaysWhyUnderTheHeader() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        // No config: Install or Repair refuses, and says so where the button is.
        await mac.model.refresh()
        await mac.model.repair()
        #expect(mac.model.repairOutcome?.isProblem == true)
    }

    @Test func theChecksARepairRanAreShownAndNotRunAgain() async throws {
        // The doctor starts the login shell and takes seconds; reading the Mac again after a repair ran it a second time, and the person waited through both.
        let mac = try Mac(trial: false); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = []\n")
        await mac.model.refresh()
        let before = mac.runner.pluginkitLooks
        await mac.model.repair()
        #expect(mac.runner.pluginkitLooks - before == 1, "the extension was looked at \(mac.runner.pluginkitLooks - before) times: the checks ran more than once")
        #expect(mac.model.check(.finderExtension) != nil && mac.model.check(.finderRunner)?.status == .ok, "the window shows the checks the repair ran")
    }
}
