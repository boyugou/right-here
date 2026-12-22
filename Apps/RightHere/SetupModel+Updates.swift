import Foundation
import RightHereCore
import RightHereKit
import RightHereUpdates

/// The updates of the app, as the window has them (`UpdateModel`).
extension SetupModel {
    /// The person has not said yet whether Right Here may look for updates. It is asked once the setup is done and nothing else needs them.
    var asksAboutUpdates: Bool {
        guard let snapshot, snapshot.configExists, snapshot.general != nil else { return false }
        return snapshot.checksForUpdates == nil && summary.state == .allSet && canSetUp && updates.state == .idle
    }

    /// Allows the daily check or stops it. Allowing it asks at once, so that the person sees what came of it.
    func setChecksForUpdates(_ on: Bool) async {
        guard await edit(GeneralSettings.operations(settingUpdates: on), deciding: GeneralSettings.updatesKey, saying: .appEditSaved, on: .overview), on else { return }
        await updates.check()
        announceUpdate()
    }

    /// Check for Updates in the menu bar. The answer is on the Overview.
    func checkForUpdates() async {
        select(.overview)
        await updates.check()
        announceUpdate()
    }

    func lookForUpdate() async {
        guard canSetUp, configIsThere else { return }
        await updates.look(allowed: snapshot?.checksForUpdates)
    }

    /// Installs the release that the card shows, then quits: the new version opens when this process ends (`AppDelegate.applicationWillTerminate`).
    func installUpdate() async {
        guard !isWorking, canSetUp else { return }
        isWorking = true
        await updates.install()
        isWorking = false
        if updates.opensAgain { quit() } else { announceUpdate() }
    }

    /// At the first launch of a new version that the old one installed: Finder gets this version's extension, runner script and Quick Actions.
    func finishUpdate(arguments: [String] = CommandLine.arguments) async {
        guard UpdateModel.replacedVersion(in: arguments) != nil, canSetUp, !isWorking else { return }
        isWorking = true
        await actions.finishUpdate()
        isWorking = false
        updates.finished()
        announceUpdate()
    }

    private func announceUpdate() {
        switch updates.state {
        case .newest: announce(localizer.render(.updateNewest(updates.running)))
        case .updated: announce(localizer.render(.updateDone(updates.running)))
        case .available(let release): announce(localizer.render(.updateAvailable(release.version)))
        case .failed(let error, _): announce(error.text(in: localizer))
        case .idle, .checking, .downloading, .installing: break
        }
    }
}
