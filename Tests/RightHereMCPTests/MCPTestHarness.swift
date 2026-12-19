import Foundation
import Testing
import RightHereCore
import RightHereKit
@testable import RightHereMCP

/// Behaves like an `osascript` that waits for a permission prompt nobody answers: it only comes back after `wait`
/// (standing in for the time limit that stops it).
private final class WaitsForAPrompt: ProcessRunner, @unchecked Sendable {
    let wait: Duration
    init(wait: Duration) { self.wait = wait }

    func run(_ step: ProcessStep, timeout: Duration?) async throws -> ProcessResult {
        try await Task.sleep(for: wait)
        return ProcessResult(status: 15, terminatedAfter: timeout)
    }
}

struct MCPTestHarness {
    let server: MCPServer
    let runner: FakeProcessRunner
    let pasteboard: RecordingPasteboard
    let configDirectory: URL

    init(config: String? = nil, runnerResults: [ProcessResult] = [], files: Set<String> = [], directories: Set<String> = [],
         bundleVersions: [String: String] = [:], hangingRunner: Duration? = nil, limits: MCPServer.Limits = MCPServer.Limits(),
         launchBudget: Int? = nil) throws {
        configDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("rh-mcp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        if let config { try config.write(to: configDirectory.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8) }
        runner = FakeProcessRunner(results: runnerResults)
        pasteboard = RecordingPasteboard()
        let facts = FakeSystemFacts(
            directories: Set(["/Users/tester/code", "/Users/tester/code/app"]).union(directories),
            files: Set(["/Users/tester/code/app/a.txt"]).union(files),
            gitRoots: ["/Users/tester/code/app"],
            applications: ["com.mitchellh.ghostty": URL(fileURLWithPath: "/Applications/Ghostty.app"),
                           "com.microsoft.VSCode": URL(fileURLWithPath: "/Applications/Visual Studio Code.app")],
            bundleVersions: bundleVersions
        )
        let paths = RHPaths(environment: ["RH_CONFIG_DIR": configDirectory.path], home: URL(fileURLWithPath: "/Users/tester"))
        if let limit = hangingRunner {
            server = MCPServer(context: ServerContext(facts: facts, paths: paths, runner: WaitsForAPrompt(wait: limit), pasteboard: pasteboard, rhPath: nil, executionLimit: limit, launchBudget: launchBudget), limits: limits)
        } else {
            server = MCPServer(context: ServerContext(facts: facts, paths: paths, runner: runner, pasteboard: pasteboard, rhPath: nil, launchBudget: launchBudget), limits: limits)
        }
    }

    func cleanUp() { try? FileManager.default.removeItem(at: configDirectory) }

    func send(_ method: String, id: JSONValue = .number(1), params: JSONValue? = nil) async throws -> JSONValue? {
        var message: [String: JSONValue] = ["jsonrpc": .string("2.0"), "id": id, "method": .string(method)]
        if let params { message["params"] = params }
        guard let reply = await server.handle(JSONValue.object(message).line()) else { return nil }
        return try JSONDecoder().decode(JSONValue.self, from: Data(reply.utf8))
    }

    func call(_ tool: String, _ arguments: [String: JSONValue] = [:]) async throws -> JSONValue {
        let reply = try await send("tools/call", params: .object(["name": .string(tool), "arguments": .object(arguments)]))
        return try #require(reply?["result"])
    }
}
