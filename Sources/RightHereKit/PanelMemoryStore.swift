import Foundation
import RightHereCore

/// Reads and writes `panel.json` (`PanelMemory`). Only the action panel writes it, and there is one panel at a time, so it needs no lock.
public struct PanelMemoryStore: Sendable {
    private let paths: RHPaths
    private let environment: [String: String]
    private let realHome: URL

    public init(paths: RHPaths, environment: [String: String] = ProcessInfo.processInfo.environment, realHome: URL = LiveSystemFacts.realHomeDirectory) {
        self.paths = paths
        self.environment = environment
        self.realHome = realHome
    }

    static let maximumFileBytes = 64 * 1024

    /// A file that is not there, is too large or does not read is an empty memory: the next choice writes it again.
    public func read() -> PanelMemory {
        guard case .data(let data) = BoundedRead.read(paths.panelFile, limit: Self.maximumFileBytes) else { return PanelMemory() }
        return (try? JSONDecoder().decode(PanelMemory.self, from: data)) ?? PanelMemory()
    }

    public func write(_ memory: PanelMemory) throws {
        try RealHomeGuard.checkWriting(paths.panelFile, environment: environment, realHome: realHome)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: paths.configDirectory, withIntermediateDirectories: true)
        // What the person typed: readable by them only, like the folders they worked in.
        try AtomicFile.write(encoder.encode(memory), to: paths.panelFile, mode: 0o600)
    }
}
