import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel


/// Answers the questions the window asks of the Mac as a scripted Mac would: pluginkit says whether the Finder extension is switched on, the login shell finds no agent
/// command, everything else succeeds with nothing to say. It notes what it was asked.
final class ScriptedMac: ProcessRunner, Sendable {
    private struct State {
        var calls: [ProcessStep] = []
        var extensionOn = false
        var delay: Duration = .zero
        var shellOutput = ""
        /// A second copy of the extension that macOS keeps registered, whatever `pluginkit -r` is told.
        var lastingCopy: String?
        /// The person had switched the extension on before an update made macOS forget it: pluginkit keeps that choice, and `pluginkit -a` alone brings it back.
        var choseToUse = false
    }

    private let state = Mutex(State())
    static let appex = "/Applications/Right Here.app/Contents/PlugIns/FinderExtension.appex"
    private let registeredPath: String

    init(appex: String = ScriptedMac.appex) { registeredPath = appex }

    var calls: [ProcessStep] { state.withLock { $0.calls } }
    var pluginkitLooks: Int { calls.filter { $0.executable == "/usr/bin/pluginkit" && $0.arguments.first == "-m" }.count }
    func switchExtensionOn() { switchExtension(on: true) }
    func switchExtension(on: Bool) { state.withLock { $0.extensionOn = on } }
    /// Every process takes this long to answer, as the login shell and pluginkit do on a real Mac: a read of the whole state takes as long.
    func answerSlowly(_ delay: Duration) { state.withLock { $0.delay = delay } }
    /// What the login shell prints when it is asked about the agents' commands.
    func answerShell(_ output: String) { state.withLock { $0.shellOutput = output } }
    /// Another copy of the extension stays registered: a copy of the app on disk that macOS registers again after each `pluginkit -r`.
    func keepRegistered(_ appex: String) { state.withLock { $0.lastingCopy = appex } }
    /// The extension was switched on, and an update that replaced the app made macOS forget it.
    func forgetAfterUpdate() { state.withLock { $0.choseToUse = true; $0.extensionOn = false } }

    func run(_ step: ProcessStep, timeout: Duration?) async throws -> ProcessResult {
        let (on, delay, shell, lasting) = state.withLock { state -> (Bool, Duration, String, String?) in
            state.calls.append(step)
            // A setup registers the extension and switches it on (`pluginkit -a`, then `-e use`), as on a real Mac.
            if step.executable == "/usr/bin/pluginkit", step.arguments.starts(with: ["-e", "use"]) { state.extensionOn = true }
            if step.executable == "/usr/bin/pluginkit", step.arguments.first == "-a", state.choseToUse { state.extensionOn = true }
            return (state.extensionOn, state.delay, state.shellOutput, state.lastingCopy)
        }
        if delay > .zero { try? await Task.sleep(for: delay) }
        if step.arguments.first == "-lic" { return ProcessResult(status: 0, standardOutput: shell) }
        if step.executable == "/usr/bin/pluginkit", step.arguments.first == "-m", on {
            let line = { (path: String) in "+    \(AppIdentity.extensionBundleID)(0.3.0)\tAAAA\t2026-10-16 07:33:49 +0000\t\(path)\n" }
            return ProcessResult(status: 0, standardOutput: line(registeredPath) + (lasting.map(line) ?? ""))
        }
        return ProcessResult(status: 0)
    }
}

private final class Switch: Sendable {
    private let state: Mutex<(on: Bool, reads: Int)>
    init(_ on: Bool) { state = Mutex((on, 0)) }
    var isOn: Bool { state.withLock { $0.reads += 1; return $0.on } }
    /// How many times it was asked: a loop that asks it each time round has gone round that often.
    var reads: Int { state.withLock { $0.reads } }
    func set(_ on: Bool) { state.withLock { $0.on = on } }
}

/// A Mac of made-up facts with a temporary home, and a window model over it. Nothing outside the home is touched, no process is started.
@MainActor
struct Mac {
    let home: URL
    let paths: RHPaths
    let runner: ScriptedMac
    /// The made-up Mac the window and its actions look at.
    let facts: FakeSystemFacts
    let model: SetupModel
    private let visible: Switch

    static func makeHelper(in home: URL) throws -> String {
        let executable = home.appendingPathComponent("Applications/Right Here.app/Contents/Helpers/rh")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The doctor checks the target on disk. A fake helper is never run; even an accidental launch cannot run commands.
        try "#!/usr/bin/false\n".write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return executable.path
    }

    /// `patience` is how long a change waits for the one that is being written. Tests wait long by default: on a machine that runs four suites at once a write
    /// of a moment takes seconds, and a change refused for that would be a failure of the machine, not of the code.
    init(helper: String? = nil, visible: Bool = true, pollInterval: Duration = .milliseconds(10), idleInterval: Duration = .milliseconds(10),
         activationQuietPeriod: Duration = .zero, patience: Duration? = nil, trial: Bool = true, copies: [AppCopy] = [], app: URL? = nil) throws {
        let patience = patience ?? .seconds(30)
        home = try makeTemporaryDirectory()
        paths = RHPaths(environment: [:], home: home)
        let helper = try helper ?? Self.makeHelper(in: home)
        let bundle = URL(fileURLWithPath: helper).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        runner = ScriptedMac(appex: bundle.appendingPathComponent("Contents/PlugIns/FinderExtension.appex").path)
        var facts = FakeSystemFacts(homeDirectory: home, directories: [home.path], applications: [
            "com.mitchellh.ghostty": URL(fileURLWithPath: "/Applications/Ghostty.app"),
            "com.apple.Terminal": URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
            "com.microsoft.VSCode": URL(fileURLWithPath: "/Applications/Visual Studio Code.app")
        ])
        if !copies.isEmpty { facts.copies[AppIdentity.hostBundleID] = copies }
        self.facts = facts
        let flag = Switch(visible)
        self.visible = flag
        let loader = SetupLoader(facts: facts, paths: paths, runner: runner, helperPath: helper, localizer: .english)
        // A trial leaves the registration of the Finder extension alone; without one, there is no app here to register, so that step is skipped all the same.
        let actions = SetupActions(facts: facts, paths: paths, runner: runner, helperPath: helper, app: app, trialHome: trial ? home : nil)
        model = SetupModel(loader: loader, actions: actions, facts: facts, helper: helper, pollInterval: pollInterval, idleInterval: idleInterval,
                           activationQuietPeriod: activationQuietPeriod, patience: patience, windowIsVisible: { flag.isOn })
    }

    func cleanUp() { try? FileManager.default.removeItem(at: home) }
    func showWindow(_ shown: Bool) { visible.set(shown) }
    var visibilityReads: Int { visible.reads }
    var configExists: Bool { FileManager.default.fileExists(atPath: paths.configFile.path) }

    func writeConfig(_ text: String = "[general]\n") throws {
        try FileManager.default.createDirectory(at: paths.configDirectory, withIntermediateDirectories: true)
        try text.write(to: paths.configFile, atomically: true, encoding: .utf8)
    }

    /// Waits, a few milliseconds at a time, for `condition`; a test of a poll cannot know to the millisecond when it has looked.
    func eventually(within limit: Duration = .seconds(10), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }
}
