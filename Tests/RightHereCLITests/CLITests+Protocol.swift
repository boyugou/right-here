import Foundation
import Testing
import RightHereCore
import RightHereKit

extension CLITests {
    @Test func mcpFramingSplitsOnLineFeedsOnly() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let process = Process()
        process.executableURL = rh.binary
        process.arguments = ["mcp"]
        process.environment = rh.environment()
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        let timer = rh.watchdog(process)
        defer { timer.cancel() }
        // A raw U+2028, U+2029 or U+0085 inside a JSON string is legal; Foundation's line splitting would
        // cut the request in pieces and answer with parse errors. (A raw CR or LF inside a string is not
        // legal JSON, and the transport has no way to send one.)
        let first = "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"ping\",\"params\":{\"name\":\"a\u{2028}b\u{2029}c\u{85}d\"}}\n"
        let second = "{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"ping\"}\r\n"
        input.fileHandleForWriting.write(Data((first + second).utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let replies = try String(decoding: data, as: UTF8.self).split(separator: "\n").map {
            try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
        }
        #expect(replies.count == 2, "got \(replies)")
        #expect(Set(replies.compactMap { $0["id"] as? Int }) == [7, 8])
        #expect(replies.allSatisfy { $0["error"] == nil })
    }

    /// Feeds `input` to `rh mcp`, closes standard input, and returns every line it answered.
    private func mcpReplies(_ rh: RH, to input: Data) throws -> [[String: Any]] {
        let process = Process()
        process.executableURL = rh.binary
        process.arguments = ["mcp"]
        process.environment = rh.environment()
        let inputPipe = Pipe(), outputPipe = Pipe()
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        try process.run()
        let timer = rh.watchdog(process)
        defer { timer.cancel() }
        // Output is read on another thread: a server that answers 3000 requests would otherwise block on a
        // full pipe while this thread is still writing.
        final class Collected: @unchecked Sendable { var data = Data() }
        let collected = Collected()
        let reader = Thread { collected.data = outputPipe.fileHandleForReading.readDataToEndOfFile() }
        reader.start()
        try inputPipe.fileHandleForWriting.write(contentsOf: input)
        try inputPipe.fileHandleForWriting.close()
        process.waitUntilExit()
        while !reader.isFinished { usleep(10_000) }
        return try String(decoding: collected.data, as: UTF8.self).split(separator: "\n").map {
            try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
        }
    }

    @Test func mcpRefusesAnOversizedLineAndKeepsServing() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        // A request bigger than the server will buffer: it is answered once, with an error, and then ignored.
        let huge = Data(repeating: UInt8(ascii: "x"), count: 3 * 1024 * 1024)
        var input = Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8) + Data("\n".utf8)
        input += huge + Data("\n".utf8)
        input += Data(#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#.utf8) + Data("\n".utf8)
        let replies = try mcpReplies(rh, to: input)
        #expect(replies.count == 3, "got \(replies.count) replies")
        let errors = replies.filter { $0["error"] != nil }
        #expect(errors.count == 1)
        #expect((errors.first?["error"] as? [String: Any])?["code"] as? Int == -32600)
        #expect(Set(replies.compactMap { $0["id"] as? Int }) == [1, 2], "the requests either side of the huge line were not both answered")
    }

    @Test func aRequestAsBigAsTheBiggestHonestOneIsStillServed() throws {
        // 200 paths of 1024 characters each: the schema's own limits, about 200 KB of JSON.
        let rh = try RH(); defer { rh.cleanUp() }
        let paths = (0..<200).map { index in "\"/" + String(repeating: "a", count: 1023 - String(index).count) + String(index) + "\"" }
        let line = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"right_here_run","arguments":{"action":"reveal","dry_run":true,"paths":["# + paths.joined(separator: ",") + "]}}}\n"
        let replies = try mcpReplies(rh, to: Data(line.utf8))
        #expect(replies.count == 1)
        // It reached the tool (which then says the paths do not exist); it was not turned away as too large.
        #expect(replies.first?["error"] == nil)
        #expect(((replies.first?["result"] as? [String: Any])?["isError"] as? Bool) == true)
    }

    @Test func mcpAnswersEveryRequestOfALongPipelinedBurst() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        var input = Data()
        for id in 0..<3000 { input += Data(#"{"jsonrpc":"2.0","id":\#(id),"method":"ping"}"#.utf8) + Data("\n".utf8) }
        let replies = try mcpReplies(rh, to: input)
        #expect(replies.count == 3000)
        #expect(Set(replies.compactMap { $0["id"] as? Int }) == Set(0..<3000))
    }

    @Test func mcpFinishesQuietlyWhenItsClientHasGone() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let process = Process()
        process.executableURL = rh.binary
        process.arguments = ["mcp"]
        process.environment = rh.environment()
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let timer = rh.watchdog(process)
        defer { timer.cancel() }
        // The client vanishes: nobody reads standard output any more, while standard input stays open.
        try output.fileHandleForReading.close()
        try input.fileHandleForWriting.write(contentsOf: Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8) + Data("\n".utf8))
        let deadline = Date().addingTimeInterval(10)
        while process.isRunning && Date() < deadline { usleep(20_000) }
        let stillRunning = process.isRunning
        if stillRunning { process.terminate() }
        process.waitUntilExit()
        #expect(!stillRunning, "the server kept running with nobody to answer")
        #expect(process.terminationReason == .exit, "it died by a signal instead of finishing")
        #expect(process.terminationStatus == 0)
        #expect(String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).isEmpty, "it wrote a crash report")
        try? input.fileHandleForWriting.close()
    }

    @Test("a request nested far deeper than any honest one is refused, and the server lives on", arguments: [40, 480, 100_000])
    func mcpSurvivesDeepNesting(depth: Int) throws {
        // About 1 KB of "[" used to overflow the decoder's stack and kill the server (SIGBUS).
        let rh = try RH(); defer { rh.cleanUp() }
        let deep = String(repeating: "[", count: depth) + "1" + String(repeating: "]", count: depth)
        let input = Data(("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\",\"params\":{\"x\":" + deep + "}}\n"
                          + "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"ping\"}\n").utf8)
        let replies = try mcpReplies(rh, to: input)
        #expect(replies.count == 2, "got \(replies)")
        let refusal = replies.first { ($0["error"] as? [String: Any])?["code"] as? Int == -32600 }
        #expect(refusal != nil, "the deep request should be refused as invalid")
        #expect(replies.contains { $0["id"] as? Int == 2 && $0["result"] != nil }, "the ping after it was not answered")
    }

    @Test("a dotted key a thousand segments long is a syntax error, not a stack overflow", arguments: ["", "x = {"])
    func aLongDottedKeyIsASyntaxErrorNotACrash(prefix: String) throws {
        let key = String(repeating: "a.", count: 1_000) + "b = 1"
        let rh = try RH(config: prefix + key + (prefix.isEmpty ? "" : "}") + "\n")
        defer { rh.cleanUp() }
        let result = try rh.run(["config", "validate"])
        #expect(result.status == 1, "status \(result.status): \(result.standardError)")
        #expect(try rh.run(["actions"]).status == 0)
    }

    @Test("an empty path or an unknown menu language is refused, not guessed", arguments: [
        (["run", "copy-path.absolute", "--dry-run", ""], "empty path"),
        (["run", "copy-path.absolute", "--dry-run", "--container", ""], "empty path"),
        (["menu", "--language", "xx"], "No translation")
    ])
    func emptyPathAndUnknownLanguageAreRefused(arguments: [String], message: String) throws {
        let rh = try RH(config: "")
        defer { rh.cleanUp() }
        let result = try rh.run(arguments)
        #expect(result.status != 0, "status \(result.status)")
        #expect((result.standardOutput + result.standardError).contains(message))
    }

    @Test func aFailedRunWithJSONPrintsJSONOnStdout() throws {
        let rh = try RH(config: "")
        defer { rh.cleanUp() }
        let result = try rh.run(["run", "open.terminal", "--json", "/nonexistent-rh-test-folder"])
        #expect(result.status == 1)
        let object = try #require(try JSONSerialization.jsonObject(with: Data(result.standardOutput.utf8)) as? [String: Any])
        #expect(object["ok"] as? Bool == false)
        #expect((object["error"] as? String)?.contains("does not exist") == true)
    }

    @Test("a config that ends inside an unterminated header is a syntax error, not a crash", arguments: ["[\"\"", "[ ''", "[[\"\"", "x = 1\n[\"\"", "[\"\".\"\""])
    func aTruncatedHeaderIsASyntaxErrorNotACrash(text: String) throws {
        let rh = try RH(config: text); defer { rh.cleanUp() }
        let result = try rh.run(["config", "validate"])
        #expect(result.status == 1, "status \(result.status): \(result.standardError)")
        #expect(try rh.run(["actions"]).status == 0)
    }

    @Test func aConfigNestedFarDeeperThanAnyRealOneIsASyntaxErrorNotACrash() throws {
        let rh = try RH(config: "x = " + String(repeating: "[", count: 5_000) + String(repeating: "]", count: 5_000) + "\n")
        defer { rh.cleanUp() }
        let result = try rh.run(["config", "validate"])
        #expect(result.status == 1, "status \(result.status): \(result.standardError)")
        #expect((result.standardOutput + result.standardError).contains("nested more than"))
        // Every other command keeps working with that config in place: defaults apply.
        #expect(try rh.run(["actions"]).status == 0)
    }

    @Test("a folder name with terminal escape sequences never reaches the screen unescaped, in any text rh prints")
    func namesAreEscapedInEveryLineRhPrints() throws {
        let rh = try RH(config: "[new_file]\nthen = \"nothing\"\n"); defer { rh.cleanUp() }
        let hostile = "dir\u{1b}]0;PWNED\u{7}\u{1b}[31mred"
        let folder = rh.configDirectory.appendingPathComponent(hostile)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let missing = rh.configDirectory.appendingPathComponent("nope\u{1b}[2J").path
        let outputs = [
            try rh.run(["run", "open.terminal@terminal", "--dry-run", "--container", folder.path]),
            try rh.run(["run", "new-file.md", "--dry-run", "--container", folder.path]),
            try rh.run(["run", "reveal", "--dry-run", missing]),
            try rh.run(["run", "reveal", "--dry-run", "--", folder.path]),
            try rh.run(["menu", "--container", folder.path]),
            try rh.run(["menu", "--", folder.path]),
            try rh.run(["run", "new-file.md", "--container", folder.path])
        ]
        for output in outputs {
            let bytes = Array((output.standardOutput + output.standardError).utf8)
            #expect(!bytes.contains(0x1b) && !bytes.contains(0x07), "raw terminal control bytes in: \(output.standardOutput.debugDescription) \(output.standardError.debugDescription)")
        }
        #expect(outputs[0].status == 0 && outputs[2].status == 1, "the commands were meant to run")
    }

    @Test("the names the config gives are escaped in every list rh prints, a joiner that joins nothing included")
    func namesFromTheConfigNeverReachTheScreenRaw() throws {
        // The config refuses a control character and an override such as U+202E in a name (`namesThatReadAsSomethingElseAreRefusedAndLeftOut`), but it keeps a zero-width joiner, which
        // Persian and Indic words and emoji sequences have; one after a Latin letter joins nothing and shows nothing, and the lists print it as an escape, as they do whatever
        // else a name holds that draws nothing.
        let config = """
        [general]
        terminal = "terminal"
        agents = ["claude", "mine"]
        [[app]]
        id = "evil"
        name = "Evil \\u200Ddetseb end"
        bundle_id = "com.apple.finder"
        role = "editor"
        [agent.mine]
        name = "Mine \\u200Dx"
        command = "mine"
        [[new_file.template]]
        id = "t1"
        title = "Notes \\u200Devil"
        extension = "txt"
        """
        let rh = try RH(config: config); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let controls: Set<Unicode.Scalar> = ["\u{200D}"]
        let lists = [["actions"], ["actions", "--all"], ["apps"], ["agents"], ["menu", "--container", folder.path], ["menu", "--explain", "--container", folder.path]]
        for arguments in lists {
            let result = try rh.run(arguments)
            #expect(result.status == 0, Comment(rawValue: "\(arguments): \(result.standardError)"))
            #expect(!result.standardOutput.unicodeScalars.contains { controls.contains($0) }, "rh \(arguments.joined(separator: " ")) printed a joiner that joins nothing raw: \(result.standardOutput.debugDescription)")
        }
        #expect(try rh.run(["apps"]).standardOutput.contains("Evil \\u200ddetseb end"))
        #expect(try rh.run(["actions"]).standardOutput.contains("New Notes \\u200devil"))
        #expect(try rh.run(["agents"]).standardOutput.contains("Mine \\u200dx"))
        // `--json` is for programs and says what the config says, as JSON.
        #expect(try rh.run(["apps", "--json"]).json != nil)
    }

    @Test func namesThatReadAsSomethingElseAreRefusedAndLeftOut() throws {
        // A direction override reads backwards in a terminal and in a menu (`Claude Code\u{202E}...`), a zero-width space and a tag character show nothing: the config says so where they are.
        let config = """
        [general]
        terminal = "terminal"
        agents = ["claude", "mine"]
        [agent.mine]
        name = "Mine \\u202Ex"
        command = "mine"
        """
        let rh = try RH(config: config); defer { rh.cleanUp() }
        let validate = try rh.run(["config", "validate"])
        #expect(validate.status != 0 && validate.standardOutput.contains("the name has a character that changes how it reads") || validate.standardError.contains("the name has a character that changes how it reads"), "\(validate.standardOutput) \(validate.standardError)")
        let agents = try rh.run(["agents"])
        #expect(!agents.standardOutput.contains("mine") && !agents.standardOutput.unicodeScalars.contains("\u{202E}"), "\(agents.standardOutput)")
    }

    @Test func theTablesOfAgentsAndAppsBothNameTheirColumns() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        #expect(try rh.run(["agents"]).standardOutput.split(separator: "\n").first?.split(separator: " ", omittingEmptySubsequences: true) == ["ID", "NAME", "STATE"])
        #expect(try rh.run(["apps"]).standardOutput.split(separator: "\n").first?.split(separator: " ", omittingEmptySubsequences: true) == ["ID", "NAME", "ROLE", "INSTALLED"])
    }

    @Test func aWorkingDirectoryThatWasDeletedIsNoTargetNotTheRelativePathDot() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let doomed = rh.configDirectory.appendingPathComponent("doomed")
        try FileManager.default.createDirectory(at: doomed, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "cd \"$1\" && rmdir \"$1\" && exec \"$2\" run agent.claude@terminal --dry-run", "sh", doomed.path, rh.binary.path]
        process.environment = rh.environment()
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let timer = rh.watchdog(process)
        defer { timer.cancel() }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) + String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        #expect(process.terminationStatus == 1, Comment(rawValue: text))
        #expect(!text.contains("cd . "), "it planned a cd into the relative path dot")
        #expect(text.contains("no folder"), Comment(rawValue: text))
    }

    @Test func aConfigDefinedTerminalReallyStartsACommandThroughItsTemplate() throws {
        // The "terminal" is /usr/bin/touch: no window, but the real executor runs the real argument vector.
        let config = """
        [general]
        agents = ["marker"]
        [[app]]
        id = "faketerm"
        name = "Fake"
        bundle_id = "com.apple.finder"
        role = "terminal"
        run_args = ["/usr/bin/touch", "{dir}/ran-{command}"]
        [agent.marker]
        name = "marker"
        command = "marker"
        """
        let rh = try RH(config: config); defer { rh.cleanUp() }
        let folder = rh.configDirectory.appendingPathComponent("it's a folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let result = try rh.run(["run", "agent.marker@faketerm", "--container", folder.path])
        #expect(result.status == 0, Comment(rawValue: result.standardError))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("ran-marker").path), "the template did not run in the folder")
    }

    @Test func mcpAnswersAMalformedRequestWithoutStoppingTheOnesAfterIt() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let input = Data("{broken\n{\"jsonrpc\":\"2.0\",\"id\":true,\"method\":\"ping\"}\n5\n{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"ping\"}\n".utf8)
        let replies = try mcpReplies(rh, to: input)
        #expect(replies.count == 4)
        #expect(replies.filter { $0["result"] != nil }.count == 1)
        #expect(replies.filter { ($0["error"] as? [String: Any])?["code"] as? Int == -32700 }.count == 1)
        #expect(replies.filter { ($0["error"] as? [String: Any])?["code"] as? Int == -32600 }.count == 2, "the boolean id and the bare 5")
    }

    @Test func mcpAnswersOverStandardInput() throws {
        let rh = try RH(); defer { rh.cleanUp() }
        let process = Process()
        process.executableURL = rh.binary
        process.arguments = ["mcp"]
        process.environment = rh.environment()
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        let timer = rh.watchdog(process)
        defer { timer.cancel() }
        input.fileHandleForWriting.write(Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#.utf8) + Data("\n".utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let reply = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((reply["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-06-18")
    }
}
