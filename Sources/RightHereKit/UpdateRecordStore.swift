import Foundation
import RightHereCore

/// Reads and writes `update.json` (`UpdateRecord`). It makes no connection: the Finder extension and the App Store edition link this module.
public struct UpdateRecordStore: Sendable {
    private let paths: RHPaths
    private let environment: [String: String]
    private let realHome: URL

    public init(paths: RHPaths, environment: [String: String] = ProcessInfo.processInfo.environment, realHome: URL = LiveSystemFacts.realHomeDirectory) {
        self.paths = paths
        self.environment = environment
        self.realHome = realHome
    }

    /// A file that is not there, is too large or does not read is an empty record: the next check writes it again.
    public func read() -> UpdateRecord {
        guard case .data(let data) = BoundedRead.read(paths.updateFile, limit: 4096) else { return UpdateRecord() }
        return (try? Self.decoder.decode(UpdateRecord.self, from: data)) ?? UpdateRecord()
    }

    /// Changes the record under its lock, so that the window and an `rh` that a click started do not lose each other's change.
    @discardableResult
    public func update<Value>(_ change: (inout UpdateRecord) -> Value) throws -> Value {
        try RealHomeGuard.checkWriting(paths.updateFile, environment: environment, realHome: realHome)
        let lock = try FileLock.acquireNow(paths.updateLockFile, timeout: .milliseconds(500))
        defer { lock.release() }
        let before = read()
        var record = before
        let value = change(&record)
        if record != before { try AtomicFile.write(Self.encoder.encode(record), to: paths.updateFile) }
        return value
    }

    /// Takes the check that is due, for the one caller that may make it: several clicks at one moment make one request. The next is then due after the time a failure waits.
    public func claimCheck(at now: Date) -> Bool {
        guard read().isDue(at: now) else { return false }
        return (try? update { record in
            guard record.isDue(at: now) else { return false }
            record.nextCheck = now.addingTimeInterval(UpdateRecord.retry)
            return true
        }) ?? false
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
