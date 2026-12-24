import Foundation
import JavaScriptCore
import Testing
import RightHereCore
@testable import RightHereKit

/// The script that asks Finder, run in a JavaScript engine with a made-up `Application`: no Apple event is sent.
@Suite("Asking Finder what is selected")
struct FinderQueryTests {
    /// - Parameter finder: The JavaScript object that stands for `Application('Finder')`.
    private func answer(finder: String) throws -> (state: FinderState?, failure: Int32?) {
        let context = try #require(JSContext())
        context.evaluateScript("""
        const ObjC = { import() {}, unwrap: (value) => value };
        const $ = { NSURL: { URLWithString: (text) => ({ path: decodeURIComponent(text.replace('file://', '')) }) } };
        function failure(number) { const error = new Error('made up'); error.errorNumber = number; return error; }
        function item(path) { return { url: () => 'file://' + encodeURI(path) }; }
        const finder = \(finder);
        function Application() { return finder; }
        """)
        let text = context.evaluateScript(FinderQuery.script + "\nrun()")
        if let exception = context.exception { return (nil, exception.objectForKeyedSubscript("errorNumber")?.toInt32()) }
        return (try FinderQuery.parse(try #require(text?.toString())), nil)
    }

    @Test func theSelectionAndTheFolderOfTheFrontWindow() throws {
        let said = try answer(finder: """
        { selection: () => [item('/Users/tester/a b.txt'), item('/Users/tester/"c".txt')],
          insertionLocation: () => item('/Users/tester') }
        """)
        #expect(said.state == FinderState(selection: ["/Users/tester/a b.txt", "/Users/tester/\"c\".txt"], frontWindowFolder: "/Users/tester"))
    }

    @Test func aWindowWithoutAFolderIsNoFolder() throws {
        let said = try answer(finder: "{ selection: () => [], insertionLocation: () => { throw failure(-1728) } }")
        #expect(said.state == FinderState(selection: [], frontWindowFolder: nil))
    }

    @Test("A refusal by macOS is not an empty answer", arguments: ["selection", "insertionLocation"])
    func refused(call: String) throws {
        let refuses = "() => { throw failure(-1743) }"
        let said = try answer(finder: """
        { selection: \(call == "selection" ? refuses : "() => []"), insertionLocation: \(refuses) }
        """)
        #expect(said.state == nil)
        #expect(said.failure == -1743)
    }

    @Test func aRefusalIsToldAsThePermission() async {
        let runner = FakeFinderScript(result: ProcessResult(status: 1, standardOutput: "", standardError: "execution error: Error: Error: Not authorized to send Apple events to Finder. (-1743)\n"))
        await #expect(throws: ExecutionError.automationDenied(application: "Finder")) { try await FinderQuery(runner: runner).current() }
    }

    @Test func aQuestionThatNobodyAnswersIsToldAsOne() async {
        let runner = FakeFinderScript(result: ProcessResult(status: 143, terminatedAfter: .seconds(120)))
        await #expect(throws: ExecutionError.timedOut(step: "ask Finder for its selection", seconds: 120)) { try await FinderQuery(runner: runner).current() }
    }
}

private struct FakeFinderScript: ProcessRunner {
    var result: ProcessResult
    func run(_ step: ProcessStep, timeout: Duration?) async throws -> ProcessResult { result }
}
