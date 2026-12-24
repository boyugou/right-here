import Foundation
@testable import RightHereCore
@testable import RightHereKit
import Testing

/// What becomes of the file that holds a command too long to type (ADR 0053): who can read it, and that it does not stay.
@Suite("The file of a command that is too long to type")
struct CommandFileRunTests {
    private final class Place {
        let home: URL
        let work: URL
        init() throws {
            // An apostrophe and a space, which the typed line has to quote.
            home = FileManager.default.temporaryDirectory.appendingPathComponent("rh-command-\(UUID().uuidString)/it's home", isDirectory: true)
            work = home.appendingPathComponent("a folder", isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: home.deletingLastPathComponent()) }

        var caches: URL { home.appendingPathComponent("Library/Caches/right-here") }
        var left: [String] { (try? FileManager.default.contentsOfDirectory(atPath: caches.path)) ?? [] }

        func plan(_ request: String, about names: [String] = [], shell: String = "/bin/zsh") throws -> LaunchPlan {
            let items = names.map { work.appendingPathComponent($0) }
            var facts = FakeSystemFacts(homeDirectory: home, directories: [work.path], files: Set(items.map(\.path)), applications: ["com.apple.Terminal": URL(fileURLWithPath: "/Applications/Terminal.app")])
            facts.loginShell = shell
            return try Planner(config: Config(terminal: "terminal", enabledAgents: ["claude"]), facts: facts)
                .plan(request: request, to: "claude", context: HereContext(origin: items.isEmpty ? .container : .items, items: items, container: work))
        }
    }

    private static let request = "it's " + String(repeating: "很长 of words ", count: 230) + "`id` $HOME \"end\" !!"

    @Test func onlyThePersonCanReadIt() async throws {
        let place = try Place()
        try await LiveExecutor(runner: FakeProcessRunner(), pasteboard: RecordingPasteboard()).execute(try place.plan(Self.request))
        #expect(place.left == ["command-1"], "the shell deletes it, and none ran here")
        func mode(_ url: URL) throws -> Int? { try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int }
        #expect(try mode(place.caches.appendingPathComponent("command-1")) == 0o600)
        #expect(try mode(place.caches) == 0o700)
    }

    @Test func itIsDeletedWhenTheTerminalCannotBeAsked() async throws {
        let place = try Place()
        let runner = FakeProcessRunner(results: [ProcessResult(status: 1, standardError: "Not authorized to send Apple events to Terminal. (-1743)")])
        await #expect(throws: ExecutionError.automationDenied(application: "Terminal")) {
            try await LiveExecutor(runner: runner, pasteboard: RecordingPasteboard()).execute(try place.plan(Self.request))
        }
        #expect(place.left.isEmpty)
    }

    @Test func whatIsLeftFromADayAgoIsDeleted() async throws {
        let place = try Place()
        try FileManager.default.createDirectory(at: place.caches, withIntermediateDirectories: true)
        for (name, age) in [("command-7", 90_000.0), ("command-8", 60.0), ("notes", 90_000.0)] {
            let file = place.caches.appendingPathComponent(name)
            try Data("x".utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: file.path)
        }
        try await LiveExecutor(runner: FakeProcessRunner(), pasteboard: RecordingPasteboard()).execute(try place.plan(Self.request))
        #expect(Set(place.left) == ["command-1", "command-8", "notes"])
    }

    @Test func itIsNoFileThatTheActionMade() throws {
        let place = try Place()
        #expect(IntentAnswer(plan: try place.plan(Self.request)).createdFile == nil)
    }

    /// The typed line is read by the real shells, in a folder where `claude` is a script that writes down its arguments.
    @Test("the shell runs the whole command and deletes the file", arguments: ["/bin/zsh", "/bin/bash", "/bin/tcsh"])
    func aRealShell(_ shell: String) async throws {
        let place = try Place()
        // The first one says which folder the agent starts in. The other 49 are near the 1024 bytes that macOS allows for a path: about 50,000 bytes in all.
        let names = ["first.md"] + (1..<50).map { index in (0..<4).map { String(repeating: "abcd".map(String.init)[$0], count: 225) }.joined(separator: "/") + "\(index).md" }
        let plan = try place.plan(Self.request, about: names, shell: shell)
        let runner = FakeProcessRunner()
        try await LiveExecutor(runner: runner, pasteboard: RecordingPasteboard()).execute(plan)
        let typed = try #require(runner.recorded.last?.arguments.last)
        #expect(typed.utf8.count <= TerminalSession.typedLineLimit)

        let programs = place.home.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: programs, withIntermediateDirectories: true)
        let claude = programs.appendingPathComponent("claude")
        try Data("#!/bin/sh\npwd > \"$OUT\"\nprintf '%s' \"$#:$1\" >> \"$OUT\"\n".utf8).write(to: claude)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)

        let out = place.home.appendingPathComponent("out")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-f", "-c", typed]
        if shell == "/bin/bash" { process.arguments = ["--norc", "-c", typed] }
        process.environment = ["HOME": place.home.path, "PATH": programs.path + ":/usr/bin:/bin", "OUT": out.path, "LANG": "en_US.UTF-8"]
        process.currentDirectoryURL = place.home
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let written = try String(contentsOf: out, encoding: .utf8).split(separator: "\n", maxSplits: 1).map(String.init)
        let folder = try #require(written.first)
        #expect(URL(fileURLWithPath: folder).resolvingSymlinksInPath().path == place.work.resolvingSymlinksInPath().path)
        // In steps: the compiler of Xcode 26.3 gives up on it as one expression.
        let mentions: [String] = names.map { "@" + $0 }
        let expected: String = "1:" + Self.request + " " + mentions.joined(separator: " ")
        #expect(written.last == expected)
        #expect(place.left.isEmpty)
    }
}
