import Foundation
import Observation
import RightHereCore
import RightHereKit
import RightHereUpdates

/// A newer version of the app: whether there is one, and putting it in place. Part of `SetupModel`; the Overview shows it.
@MainActor
@Observable
final class UpdateModel {
    enum State: Equatable {
        case idle
        /// The person asked, and GitHub has not answered yet.
        case checking
        /// The person asked, and this is the newest version.
        case newest
        case available(AppRelease)
        case downloading(AppRelease, Double)
        case installing(AppRelease)
        /// Why there was no answer or no installation, and the release when it is known.
        case failed(UpdateError, AppRelease?)
        /// This version took the place of an older one just now.
        case updated
    }

    private(set) var state: State = .idle
    /// The new version is in place and this process still runs the old one: the app opens again when it quits.
    private(set) var opensAgain = false

    let running: String
    /// Whether the app can be replaced where it is. Where it cannot, the card leads to the page of the release.
    private(set) var canInstall: Bool
    private let checker: UpdateChecker
    private let store: UpdateRecordStore
    private let installer: UpdateInstaller
    private let now: @Sendable () -> Date

    init(source: any ReleaseSource, store: UpdateRecordStore, installer: UpdateInstaller, running: String = AppIdentity.version, now: @escaping @Sendable () -> Date = { Date() }) {
        checker = UpdateChecker(source: source, store: store, now: now)
        self.store = store
        self.installer = installer
        self.running = running
        self.now = now
        canInstall = installer.canInstall
    }

    /// The app that runs, and the releases on GitHub.
    static func ofThisApp(paths: RHPaths) -> UpdateModel {
        UpdateModel(source: GitHubReleases(), store: UpdateRecordStore(paths: paths), installer: UpdateInstaller(app: Bundle.main.bundleURL, lockFile: paths.installLockFile))
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: true
        default: false
        }
    }

    /// When the window opens or comes back: asks only for a person who allowed it, and only when a check is due or a version waits, whose notes are not kept. No answer is
    /// not worth a word here.
    func look(allowed: Bool?) async {
        guard allowed == true, state == .idle || state == .newest else { return }
        let record = store.read()
        guard record.offer(to: running) != nil || record.isDue(at: now()) else { return }
        guard let release = try? await checker.check(), store.read().offer(to: running) == release.version, state == .idle || state == .newest else { return }
        state = .available(release)
    }

    /// Check for Updates: a version that was skipped is offered again.
    func check() async {
        guard !isBusy, !opensAgain else { return }
        state = .checking
        do {
            guard let release = try await checker.check(), AppRelease.isNewer(release.version, than: running) else { return state = .newest }
            try? store.update { $0.skipped = nil }
            state = .available(release)
        } catch {
            state = .failed(error as? UpdateError ?? .unreachable, nil)
        }
    }

    func skip() {
        guard case .available(let release) = state else { return }
        try? store.update { $0.skipped = release.version }
        state = .idle
    }

    /// Downloads the release and puts it in place. The caller quits the app then, which opens the new one.
    func install() async {
        let release: AppRelease
        switch state {
        case .available(let offered), .failed(_, let offered?): release = offered
        default: return
        }
        state = .downloading(release, 0)
        do {
            try await installer.install(release, over: running) { [weak self] phase in
                Task { @MainActor in self?.take(phase, of: release) }
            }
            opensAgain = true
            state = .installing(release)
        } catch {
            state = .failed(error as? UpdateError ?? .notReplaceable, release)
        }
    }

    /// Whether the same installation may come out another way.
    func canTryAgain(after error: UpdateError) -> Bool {
        switch error {
        case .unreachable, .incomplete, .untrusted, .busy: canInstall
        case .notReplaceable, .needsSystem: false
        }
    }

    /// The phases come one after another from another thread; one that arrives after the end changes nothing.
    private func take(_ phase: UpdateInstaller.Phase, of release: AppRelease) {
        guard case .downloading(_, let shown) = state else { return }
        switch phase {
        case .downloading(let part): if part > shown { state = .downloading(release, part) }
        case .installing: state = .installing(release)
        }
    }

    /// The new version runs for the first time after `install`.
    func finished() {
        state = .updated
    }

    // MARK: Opening the new version

    static let updatedFlag = "--updated-from"

    /// The version this one replaced, when the old one opened this app after it was installed.
    static func replacedVersion(in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: updatedFlag), index + 1 < arguments.count, AppRelease.isNewer(AppIdentity.version, than: arguments[index + 1]),
              AppRelease.isVersion(arguments[index + 1]) else { return nil }
        return arguments[index + 1]
    }

    /// Opens the app at `app` as a new process, for the moment this one ends.
    static func reopening(_ app: URL, from running: String) -> ProcessStep {
        ProcessStep(executable: "/usr/bin/open", arguments: ["-n", app.path, "--args", updatedFlag, running])
    }

    #if PREVIEW
    func simulate(_ shown: State) {
        state = shown
        canInstall = true
    }
    #endif
}
