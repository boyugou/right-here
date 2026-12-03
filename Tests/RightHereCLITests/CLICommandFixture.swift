import Foundation
import Testing
import RightHereCore
import RightHereKit

private final class BundleToken {}

/// Runs the built `rh` with a throwaway config directory and its own HOME-independent paths.
struct RH {
    let configDirectory: URL
    let binary: URL

    /// A folder standing in for the home directory (`RH_HOME`), for tests of what `rh setup` writes.
    let home: URL?

    /// What the login shell that `rh` starts (to find agent commands) sees as its home: an empty folder, so
    /// the person's own startup files never run during `swift test` (they may be slow, noisy or do things).
    let shellHome: URL

    init(config: String? = nil, trialHome: Bool = false) throws {
        configDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("rh-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        if let config { try config.write(to: configDirectory.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8) }
        home = trialHome ? configDirectory.appendingPathComponent("home") : nil
        if let home { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
        shellHome = configDirectory.appendingPathComponent("shell-home")
        try FileManager.default.createDirectory(at: shellHome, withIntermediateDirectories: true)
        for name in [".zshrc", ".zprofile", ".bashrc", ".bash_profile", ".profile"] {
            try Data().write(to: shellHome.appendingPathComponent(name))
        }
        binary = try Self.locateBinary()
    }

    func cleanUp() { try? FileManager.default.removeItem(at: configDirectory) }

    /// The package builds `rh` as a dependency of this test target, into the folder that holds the test bundle (so
    /// `swift test --scratch-path <folder>` finds its own copy); failing that, the repository's default build folder.
    private static func locateBinary() throws -> URL {
        let manager = FileManager.default
        let bundle = Bundle(for: BundleToken.self).bundleURL
        if bundle.pathExtension == "xctest" {
            let beside = bundle.deletingLastPathComponent().appendingPathComponent("rh")
            if manager.isExecutableFile(atPath: beside.path) { return beside }
        }
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let candidate = repository.appendingPathComponent(".build/debug/rh")
        guard manager.isExecutableFile(atPath: candidate.path) else { throw CocoaError(.fileNoSuchFile) }
        return candidate
    }

    struct Output {
        var status: Int32
        var standardOutput: String
        var standardError: String
        var json: Any? { try? JSONSerialization.jsonObject(with: Data(standardOutput.utf8)) }
    }

    /// The environment of every `rh` the tests start: its own config and log folders, an empty home for the shell.
    func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        // No window can open from a test, whatever a failing action would otherwise show.
        environment["RH_NO_UI"] = "1"
        environment["RH_LOG_DIR"] = configDirectory.appendingPathComponent("logs").path
        environment.removeValue(forKey: "RH_CONFIG")
        environment["HOME"] = shellHome.path
        environment["ZDOTDIR"] = shellHome.path
        if let home {
            // Everything per-user, the config included, goes under the trial home.
            environment["RH_HOME"] = home.path
            environment.removeValue(forKey: "RH_CONFIG_DIR")
            environment.removeValue(forKey: "XDG_CONFIG_HOME")
        } else {
            environment["RH_CONFIG_DIR"] = configDirectory.path
        }
        return environment
    }

    /// Stops a process that is still running after `seconds`, so an `rh` that hangs fails the test it belongs to
    /// (the test then sees a killed process) instead of holding the whole suite for ever.
    func watchdog(_ process: Process, after seconds: TimeInterval = 60) -> DispatchWorkItem {
        let item = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: item)
        return item
    }

    /// An `rh` that was started and may still be running: `finish` waits for it. Its output is read as it comes, so a process that writes a
    /// lot is never held up by a full pipe.
    final class Running: @unchecked Sendable {
        let process: Process
        private let group = DispatchGroup()
        private var outData = Data(), errData = Data()
        private let timer: DispatchWorkItem

        fileprivate init(process: Process, out: Pipe, err: Pipe, timer: DispatchWorkItem) {
            self.process = process
            self.timer = timer
            // Threads of their own: a read that is queued behind the test threads, which wait in `finish`, would never start.
            for (pipe, isOut) in [(out, true), (err, false)] {
                group.enter()
                Thread { [self] in
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    if isOut { outData = data } else { errData = data }
                    group.leave()
                }.start()
            }
        }

        var isRunning: Bool { process.isRunning }

        func finish() -> Output {
            group.wait()
            process.waitUntilExit()
            timer.cancel()
            return Output(status: process.terminationStatus, standardOutput: String(decoding: outData, as: UTF8.self), standardError: String(decoding: errData, as: UTF8.self))
        }
    }

    /// `set` and `unset` change the environment of this one command, after the harness has made it.
    func start(_ arguments: [String], set: [String: String] = [:], unset: [String] = [], inFolder: URL? = nil) throws -> Running {
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        var environment = environment()
        for name in unset { environment.removeValue(forKey: name) }
        for (name, value) in set { environment[name] = value }
        process.environment = environment
        if let inFolder { process.currentDirectoryURL = inFolder }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        return Running(process: process, out: out, err: err, timer: watchdog(process))
    }

    func run(_ arguments: [String], set: [String: String] = [:], unset: [String] = [], inFolder: URL? = nil) throws -> Output {
        try start(arguments, set: set, unset: unset, inFolder: inFolder).finish()
    }

    /// The command as a person runs it: its standard output is a terminal (a pseudo-terminal that `script` makes; no window is involved).
    func runAtATerminal(_ arguments: [String]) throws -> Output {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        process.arguments = ["-q", "/dev/null", binary.path] + arguments
        process.environment = environment()
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()
        return Running(process: process, out: out, err: err, timer: watchdog(process)).finish()
    }
}

/// How many times `needle` stands in `text` outside the fences (`⟦user⟧ ... ⟦/user⟧`).
func occurrencesOutsideAFence(of needle: String, in text: String) -> Int {
    var outside = 0
    var open = false
    var rest = Substring(text)
    while !rest.isEmpty {
        if rest.hasPrefix(Fence.open) {
            open = true
            rest = rest.dropFirst(Fence.open.count)
        } else if rest.hasPrefix(Fence.close) {
            open = false
            rest = rest.dropFirst(Fence.close.count)
        } else if rest.hasPrefix(needle) {
            if !open { outside += 1 }
            rest = rest.dropFirst(needle.count)
        } else {
            rest = rest.dropFirst()
        }
    }
    return outside
}

/// The strings of a JSON document that hold `needle` outside a fence and are not a field that holds a value (an `id`, a `title`, the `args` of a message, `current`).
func unfencedSentences(in value: Any, needle: String, key: String = "") -> [String] {
    let valueFields: Set<String> = ["id", "title", "name", "args", "current", "value", "command", "code", "file", "key", "outcome", "status", "kind"]
    if let object = value as? [String: Any] { return object.flatMap { unfencedSentences(in: $0.value, needle: needle, key: $0.key) } }
    if let array = value as? [Any] { return array.flatMap { unfencedSentences(in: $0, needle: needle, key: key) } }
    if let text = value as? String, !valueFields.contains(key), occurrencesOutsideAFence(of: needle, in: text) > 0 { return ["\(key): \(text)"] }
    return []
}

/// The scalars of `text` that a terminal acts on or that draw nothing, other than a line feed and a tab: what no line `rh` prints may hold.
func scalarsATerminalActsOn(_ text: String) -> [String] {
    text.unicodeScalars.filter { scalar in
        if scalar == "\n" || scalar == "\t" { return false }
        let category = scalar.properties.generalCategory
        return category == .control || category == .format || category == .lineSeparator || category == .paragraphSeparator
    }.map { "U+" + String($0.value, radix: 16, uppercase: true) }
}
