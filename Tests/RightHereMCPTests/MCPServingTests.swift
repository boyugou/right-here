import Foundation
import Testing
import RightHereCore
import RightHereKit
@testable import RightHereMCP

@Suite("MCP limiter and gate")
struct MCPLimiterTests {
    @Test func theBudgetRefillsAsTheWindowPasses() async throws {
        let limiter = LaunchLimiter(budget: 4, window: .milliseconds(150))
        #expect(await limiter.allow(cost: 3) == .allowed)
        #expect(await limiter.allow(cost: 2) == .tooMany)
        #expect(await limiter.allow(cost: 5) == .tooLarge, "dearer than the whole budget can never run, so it must not say wait")
        try await Task.sleep(for: .milliseconds(250))
        #expect(await limiter.allow(cost: 2) == .allowed)
    }

    @Test func aRefusedCallSpendsNothing() async {
        let limiter = LaunchLimiter(budget: 4, window: .seconds(60))
        #expect(await limiter.allow(cost: 3) == .allowed)
        #expect(await limiter.allow(cost: 3) == .tooMany)
        #expect(await limiter.allow(cost: 1) == .allowed, "the refused call must not have used up the last unit")
    }

    @Test func theGateRunsOnlyAsManyAtOnceAsItsLimitAndHandsTurnsOnAsCallsFinish() async throws {
        let gate = RequestGate(running: 2, outstanding: 10)
        for _ in 0..<3 { #expect(await gate.reserve()) }
        await gate.start()
        await gate.start()
        let counter = EntryCounter()
        let third = Task { await gate.start(); await counter.add() }
        try await Task.sleep(for: .milliseconds(150))
        #expect(await counter.value == 0, "a third call got a turn while two were running")
        await gate.finish()
        await third.value
        #expect(await counter.value == 1)
        await gate.finish()
        await gate.finish()
        // Everyone has finished, so the full limit is free again.
        #expect(await gate.reserve())
        await gate.start()
        #expect(await gate.reserve())
        await gate.start()
    }

    @Test func theGateRefusesToHoldMoreThanItsCapacityAndFinishingFreesAPlace() async {
        let gate = RequestGate(running: 2, outstanding: 4, queuedBytes: 1_000)
        for _ in 0..<4 { #expect(await gate.reserve()) }
        #expect(await gate.reserve() == false, "a fifth call must be turned away, not queued")
        await gate.start()
        await gate.finish()
        #expect(await gate.reserve(), "a place was freed")
        #expect(await gate.reserve() == false)
    }

    @Test func theGateAlsoCountsTheSizeOfWhatItHolds() async {
        let gate = RequestGate(running: 2, outstanding: 100, queuedBytes: 1_000)
        #expect(await gate.reserve(bytes: 600))
        #expect(await gate.reserve(bytes: 600) == false, "two requests of 600 bytes do not fit in 1000: memory, not a count, is what a flood costs")
        #expect(await gate.reserve(bytes: 400))
        await gate.start()
        await gate.finish(bytes: 600)
        #expect(await gate.reserve(bytes: 500), "finishing a call gives its bytes back")
    }
}

private actor GoneCounter {
    private(set) var count = 0
    func record() { count += 1 }
}

private actor EntryCounter {
    private(set) var value = 0
    func add() { value += 1 }
}

/// Runs `serve` over two pipes inside the test process and stamps every reply with the moment it arrived.
private final class ServeSession: @unchecked Sendable {
    private let input = Pipe()
    private let output = Pipe()
    private let lock = NSLock()
    private var arrived: [(at: ContinuousClock.Instant, reply: JSONValue)] = []
    private let readerDone: AsyncStream<Void>
    private var serving: Task<Void, Never>?

    init(server: MCPServer) {
        // Replies are read on a thread of their own. `FileHandle.bytes` (what `serve` reads requests with) does its
        // blocking reads on one queue shared by every such sequence in the process, so a second sequence waiting
        // for replies on that same queue would keep the server from ever reading its requests.
        let (done, finished) = AsyncStream<Void>.makeStream()
        readerDone = done
        let reader = output.fileHandleForReading
        Thread.detachNewThread { [self] in
            var buffer = Data()
            while true {
                let chunk = reader.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[buffer.startIndex..<newline]
                    buffer = Data(buffer[buffer.index(after: newline)...])
                    if let value = try? JSONDecoder().decode(JSONValue.self, from: line) {
                        lock.withLock { arrived.append((ContinuousClock.now, value)) }
                    }
                }
            }
            finished.yield()
            finished.finish()
        }
        let readEnd = input.fileHandleForReading
        let writeDescriptor = output.fileHandleForWriting.fileDescriptor
        serving = Task { await server.serve(input: readEnd, output: writeDescriptor) }
    }

    func send(_ lines: [String]) {
        try? input.fileHandleForWriting.write(contentsOf: Data((lines.joined(separator: "\n") + "\n").utf8))
    }

    var replies: [(at: ContinuousClock.Instant, reply: JSONValue)] { lock.withLock { arrived } }

    /// Closes the input, waits for `serve` to answer everything and return, and returns every reply.
    func finish() async -> [(at: ContinuousClock.Instant, reply: JSONValue)] {
        try? input.fileHandleForWriting.close()
        await serving?.value
        try? output.fileHandleForWriting.close()
        for await _ in readerDone { break }
        return replies
    }
}

/// Records the time limit each process was given, and answers at once.
private final class RecordsLimits: ProcessRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [Duration?] = []
    var limits: [Duration?] { lock.withLock { seen } }

    func run(_ step: ProcessStep, timeout: Duration?) async throws -> ProcessResult {
        lock.withLock { seen.append(timeout) }
        return ProcessResult(status: 0)
    }
}

@Suite("MCP serving: slow calls never hold up the rest", .serialized)
struct MCPServingTests {
    private func slowCall(_ id: Int) -> String {
        #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"right_here_finder_selection","arguments":{}}}"#
    }

    /// Polls until `condition` holds or `limit` passes, so a loaded machine slows the test down but cannot fail it.
    private func wait(upTo limit: Duration, until condition: () -> Bool) async {
        let deadline = ContinuousClock.now + limit
        while !condition() && ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aPingIsAnsweredAtOnceWhileEightSlowCallsAreRunning() async throws {
        // Eight slow calls take every running slot for 2.5 seconds; the quick requests must not wait for them.
        let limits = MCPServer.Limits(running: 8, outstanding: 32)
        let harness = try MCPTestHarness(hangingRunner: .milliseconds(4_000), limits: limits); defer { harness.cleanUp() }
        let session = ServeSession(server: harness.server)
        session.send((1...limits.running).map(slowCall) + [#"{"jsonrpc":"2.0","id":100,"method":"ping"}"#,
                                                                   #"{"jsonrpc":"2.0","id":101,"method":"tools/list"}"#,
                                                                   #"{"jsonrpc":"2.0","id":102,"method":"initialize","params":{}}"#])
        let quick: Set<Int> = [100, 101, 102]
        await wait(upTo: .seconds(3)) { Set(session.replies.compactMap { $0.reply["id"]?.intValue }).isSuperset(of: quick) }
        let early = session.replies
        #expect(Set(early.compactMap { $0.reply["id"]?.intValue }) == quick,
                Comment(rawValue: "the quick requests should be answered while the slow calls still run, got \(early.map(\.reply))"))
        let all = await session.finish()
        #expect(all.count == limits.running + 3, "every request is answered in the end")
        #expect(all.allSatisfy { $0.reply["error"] == nil }, "slow calls end as tool errors, not protocol errors")
    }

    @Test func callsBeyondTheServersCapacityAreTurnedAwayAtOnceWithABusyError() async throws {
        let limits = MCPServer.Limits(running: 8, outstanding: 32)
        let harness = try MCPTestHarness(hangingRunner: .milliseconds(400), limits: limits); defer { harness.cleanUp() }
        let session = ServeSession(server: harness.server)
        let total = limits.outstanding + 8
        session.send((1...total).map(slowCall))
        func busy() -> [(at: ContinuousClock.Instant, reply: JSONValue)] { session.replies.filter { $0.reply["error"]?["code"] == .number(-32000) } }
        await wait(upTo: .seconds(2)) { busy().count >= 8 }
        #expect(busy().count == 8, "eight calls over the capacity should have been refused, got \(busy().count)")
        #expect(Set(busy().compactMap { $0.reply["id"]?.intValue }) == Set((limits.outstanding + 1)...total), "the ones that arrived last are the ones turned away")
        let all = await session.finish()
        #expect(all.count == total, "nothing is dropped without an answer")
        #expect(all.filter { $0.reply["result"]?["isError"]?.boolValue == true }.count == limits.outstanding, "the rest ran, and ended as tool errors")
    }

    @Test func theDoctorRunsNoProcessWithoutATimeLimitOfTheServersAtMost() async throws {
        // A pluginkit that never answers would otherwise keep a request slot for good.
        let recorder = RecordsLimits()
        let facts = FakeSystemFacts()
        let paths = RHPaths(environment: ["RH_CONFIG_DIR": FileManager.default.temporaryDirectory.appendingPathComponent("rh-doc-\(UUID().uuidString)").path], home: URL(fileURLWithPath: "/Users/tester"))
        let server = MCPServer(context: ServerContext(facts: facts, paths: paths, runner: recorder, pasteboard: RecordingPasteboard(), rhPath: nil, executionLimit: .seconds(1)))
        let reply = await server.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"right_here_doctor","arguments":{}}}"#)
        #expect(reply != nil)
        #expect(!recorder.limits.isEmpty, "the doctor ran no process at all, so there is nothing to check")
        // The server's limit is shorter than the limit any process has of its own (a look at the registration stops after twenty seconds, the login shell after ten), so a process
        // that kept its own, or ran with none, shows that the server's was not applied.
        #expect(recorder.limits.allSatisfy { ($0 ?? .seconds(1_000_000)) <= .seconds(1) }, "a process ran without the server's limit: \(recorder.limits)")
    }

    @Test func aClientThatHasGoneIsReportedToTheCallerInsteadOfEndingTheProcess() async throws {
        let harness = try MCPTestHarness(); defer { harness.cleanUp() }
        let input = Pipe(), output = Pipe()
        let gone = GoneCounter()
        let descriptor = output.fileHandleForWriting.fileDescriptor
        let readEnd = input.fileHandleForReading
        let serving = Task { await harness.server.serve(input: readEnd, output: descriptor, onClientGone: { Task { await gone.record() } }) }
        try output.fileHandleForReading.close()                       // nobody is reading the replies
        try input.fileHandleForWriting.write(contentsOf: Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8) + Data("\n".utf8))
        try input.fileHandleForWriting.close()
        await serving.value                                             // serve returns; the test run is still here
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await gone.count >= 1)
        try? output.fileHandleForWriting.close()
    }

    @Test func aBatchOfSlowCallsIsHeldAsOneAndTurnedAwayAsOne() async throws {
        let harness = try MCPTestHarness(hangingRunner: .milliseconds(300)); defer { harness.cleanUp() }
        let session = ServeSession(server: harness.server)
        let batch = "[" + (1...3).map(slowCall).joined(separator: ",") + "]"
        session.send([batch])
        let all = await session.finish()
        let replies = try #require(all.first?.reply.arrayValue)
        #expect(replies.count == 3)
    }
}
