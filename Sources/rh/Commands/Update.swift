import ArgumentParser
import Foundation
import RightHereCore
import RightHereKit
import RightHereUpdates

struct Update: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Install the newest version of the app.",
        discussion: """
        Asks GitHub for the newest version, downloads it, checks that the developer of this copy signed it and that Apple notarized it, and \
        puts it in the place of the app. `rh update --check` only says whether there is one.

        By itself Right Here asks GitHub once a day, and only with `rh config set updates.check true`.
        """
    )

    @Flag(help: "Say whether there is a newer version, and install nothing.")
    var check = false

    @Flag(help: "Print the result as JSON.")
    var json = false

    /// What the new version runs after it took the old one's place.
    @Flag(help: .hidden)
    var finish = false

    struct Result: Encodable {
        var version = AppIdentity.version
        var newest: String?
        var updateAvailable: Bool
        var installed = false
        var page: String?
    }

    func run() async throws {
        do {
            try await update()
        } catch let error as UpdateError where json {
            // As `rh run --json` does: a script that asked for JSON gets it for a failure too.
            try Output.json(RunFailure(ok: false, error: error.text(in: .english), messages: error.sentences))
            throw ExitCode.failure
        }
    }

    private func update() async throws {
        let runtime = Runtime()
        guard let rhPath = Installer.currentExecutablePath() else { throw ValidationError("cannot find the path of this rh.") }
        let app = rhPath.contains(".app/Contents/") ? HostApp.locate(rhPath: rhPath, facts: runtime.facts) : nil
        if finish {
            try RealHomeGuard.checkSystemWide()
            await SetupActions(facts: runtime.facts, paths: runtime.paths, helperPath: rhPath, app: app, servicesSettings: LiveServicesSettings()).finishUpdate()
            return
        }
        guard let release = try await UpdateChecker(store: UpdateRecordStore(paths: runtime.paths)).check(),
              AppRelease.isNewer(release.version, than: AppIdentity.version) else {
            return try say(Result(newest: nil, updateAvailable: false), "\(AppIdentity.productName) \(AppIdentity.version) is the newest version.")
        }
        var result = Result(newest: release.version, updateAvailable: true, page: release.pageURL.absoluteString)
        guard !check else {
            return try say(result, "\(AppIdentity.productName) \(release.version) is available (this is \(AppIdentity.version)). Install it with `rh update`.\n\(release.pageURL.absoluteString)")
        }
        guard let app else {
            throw ValidationError("this rh is not inside \(AppIdentity.productName).app, so there is no app to replace. Update it the way it was installed (for Homebrew, `brew upgrade rh`).")
        }
        let installer = UpdateInstaller(app: app, lockFile: runtime.paths.installLockFile)
        try await installer.install(release) { phase in
            if phase == .installing { Output.error("Installing…") } else if phase == .downloading(0) { Output.error("Downloading \(release.imageName)…") }
        }
        // The new version writes its own runner script and Quick Actions; this process still runs the old one's code.
        let finished = try? await LiveProcessRunner().run(ProcessStep(executable: app.appendingPathComponent("Contents/Helpers/\(AppIdentity.cliName)").path, arguments: ["update", "--finish"]),
                                                          timeout: .seconds(120))
        if finished?.status != 0 { Output.error("note: open \(AppIdentity.productName) once, so that Finder loads the new version.") }
        result.installed = true
        try say(result, "\(AppIdentity.productName) \(release.version) is installed.")
    }

    private func say(_ result: Result, _ text: String) throws {
        if json { try Output.json(result) } else { Output.print(text) }
    }
}
