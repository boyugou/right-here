import Foundation
import Testing
import RightHereCore
@testable import RightHereKit

@Suite("The file of the panel's memory")
struct PanelMemoryStoreTests {
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent("rh-panel-memory-\(UUID().uuidString)")
    private var paths: RHPaths { RHPaths(environment: [:], home: home) }
    private var store: PanelMemoryStore { PanelMemoryStore(paths: paths, environment: [:]) }
    private let memory = PanelMemory(choices: [.init(typed: "co", action: "agent.codex")])

    @Test func whatIsWrittenIsReadAndIsForThePersonOnly() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(store.read() == PanelMemory())
        try store.write(memory)
        #expect(store.read() == memory)
        let mode = try FileManager.default.attributesOfItem(atPath: paths.panelFile.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test("A file that does not read is an empty memory", arguments: ["", "{", "[]", #"{"choices": [{"typed": 1}]}"#, String(repeating: " ", count: 65 * 1024) + "{}"])
    func aFileThatDoesNotRead(text: String) throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: paths.configDirectory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: paths.panelFile)
        #expect(store.read() == PanelMemory())
        try store.write(memory)
        #expect(store.read() == memory, "the next choice writes it again")
    }

    @Test func aProcessUnderTestDoesNotWriteInTheRealHome() {
        let guarded = PanelMemoryStore(paths: paths, environment: ["RH_NO_UI": "1"], realHome: home)
        #expect(throws: RealHomeGuard.Refusal()) { try guarded.write(memory) }
        #expect(!FileManager.default.fileExists(atPath: home.path))
    }
}
