import Foundation
import RightHereCore
@testable import RightHereMCP
import Testing

@Suite("MCP: the config as it applies here")
struct MCPConfigReadingTests {
    private static let shared = """
    [general]
    terminal = "ghostty"

    [agent.claude]
    command = "claude"

    [[preset]]
    id = "one"
    agent = "claude"
    title = "One"
    prompt = "Do it"

    """

    private func harness(local: String?, shared: String = shared) throws -> MCPTestHarness {
        let harness = try MCPTestHarness(config: shared)
        if let local { try local.write(to: harness.configDirectory.appendingPathComponent("config.local.toml"), atomically: true, encoding: .utf8) }
        return harness
    }

    private func text(_ result: JSONValue) -> String { result["content"]?.arrayValue?.first?["text"]?.stringValue ?? "" }

    @Test func aSettingThatOnlyThisMacsOwnFileHasIsNotCalledADefault() async throws {
        let harness = try harness(local: "[general]\neditor = \"zed\"\nterminal = \"iterm\"\n"); defer { harness.cleanUp() }
        let editor = try await harness.call("right_here_config_get", ["key": .string("general.editor")])
        #expect(text(editor).contains("general.editor is not set in config.toml.\nconfig.local.toml sets it, and on this Mac"), "\(text(editor))")
        #expect(!text(editor).contains("default"))
        #expect(editor["structuredContent"]?["alsoSetIn"]?.stringValue == "config.local.toml")
        // Set in both: the value is the file's, and the answer says that it is not the one that counts here.
        let terminal = try await harness.call("right_here_config_get", ["key": .string("general.terminal")])
        #expect(terminal["structuredContent"]?["value"]?.stringValue == "\"ghostty\"")
        #expect(text(terminal).contains("config.local.toml sets it as well"), "\(text(terminal))")
        // The other way round, and a place in a list, which is another entry in the other file.
        let local = try await harness.call("right_here_config_get", ["key": .string("agent.claude.command"), "local": .bool(true)])
        #expect(text(local).contains("config.toml sets it (leave out local"), "\(text(local))")
        let place = try await harness.call("right_here_config_get", ["key": .string("preset.1.title"), "local": .bool(true)])
        #expect(place["structuredContent"]?["alsoSetIn"] == .null)
    }

    @Test func aTableAndAListOfTablesAreSetAndTheirNamesAreData() async throws {
        let harness = try harness(local: nil); defer { harness.cleanUp() }
        let presets = try await harness.call("right_here_config_get", ["key": .string("preset")])
        #expect(presets["structuredContent"]?["isSet"]?.boolValue == true)
        #expect(presets["structuredContent"]?["entries"]?.arrayValue == [.string("one")])
        #expect(text(presets).contains("preset has 1 entry in config.toml, by id: 1. " + Fence.wrap("one")), "\(text(presets))")
        let agent = try await harness.call("right_here_config_get", ["key": .string("agent.claude")])
        #expect(agent["structuredContent"]?["keys"]?.arrayValue == [.string("command")])
        #expect(text(agent).contains(Fence.wrap("command")), "\(text(agent))")
    }

    @Test func aRefusedReadIsNotCalledARefusedChange() async throws {
        let harness = try harness(local: nil); defer { harness.cleanUp() }
        let result = try await harness.call("right_here_config_get", ["key": .string("general.nope")])
        #expect(result["isError"]?.boolValue == true)
        #expect(text(result).hasPrefix("The setting was not read: "), "\(text(result))")
    }

    /// The overlay replaces the shared file's typo on this Mac, and every other Mac still reads it: `rh config validate` says so, and so does the tool.
    @Test func theCheckFindsWhatTheOverlayHides() async throws {
        let harness = try harness(local: "[general]\nterminal = \"iterm\"\n", shared: "[general]\nterminal = \"ghostyy\"\n"); defer { harness.cleanUp() }
        let result = try await harness.call("right_here_config_validate")
        #expect(result["structuredContent"]?["ok"]?.boolValue == false, "\(text(result))")
        #expect(result["structuredContent"]?["localExists"]?.boolValue == true)
        #expect(text(result).hasPrefix("The config has errors.") && text(result).contains("config.local.toml hides it on this Mac"), "\(text(result))")
    }

    @Test func theCheckSaysThatTheMenuWouldBeEmpty() async throws {
        let harness = try harness(local: nil, shared: "[general]\nagents = []\n[menu]\nitems = [\"agents\"]\n"); defer { harness.cleanUp() }
        let result = try await harness.call("right_here_config_validate")
        #expect(result["structuredContent"]?["clean"]?.boolValue == false, "\(text(result))")
        #expect(text(result).contains("rh menu --explain"), "\(text(result))")
    }
}
