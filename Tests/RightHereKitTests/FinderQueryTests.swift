import Foundation
import JavaScriptCore
import Testing
import RightHereCore
@testable import RightHereKit

/// The script that asks Finder, run in a JavaScript engine with made-up classes for the Apple events: none is sent. What the real Finder answers to the same
/// question is in ADR 0054.
@Suite("Asking Finder what is selected")
struct FinderQueryTests {
    /// - Parameters:
    ///   - selection: What Finder answers when it is asked for its selection as file URLs, in JavaScript: `urls([...])`, `failed(number)` for an error in its
    ///     answer, or `refused(number)` when macOS does not deliver the question.
    ///   - place: What it answers for the folder where it would make a new one: `folder('file:///...')`, or one of the errors.
    private func answer(selection: String, place: String = "folder('file:///Users/tester/')") throws -> (state: FinderState?, failure: Int32?) {
        let context = try #require(JSContext())
        context.evaluateScript("""
        const nil = { isNil: () => true };
        const object = (fields) => Object.assign({ isNil: () => false }, fields);
        const ObjC = { import() {}, unwrap: (value) => value === nil ? undefined : value };
        const code = (text) => Array.from(text).reduce((sum, letter) => sum * 256 + letter.charCodeAt(0), 0);
        const fileURL = (text) => object({ isFileURL: text.startsWith('file:'), path: decodeURIComponent(text.replace('file://', '')).replace(/(.)[/]$/, '$1') });
        const urls = (texts) => ({ value: object({
          coerceToDescriptorType(type) { return type === list ? this : nil; }, numberOfItems: texts.length,
          descriptorAtIndex: (index) => object({ fileURLValue: texts[index - 1] === nil ? nil : fileURL(texts[index - 1]) }) }) });
        const folder = (text) => ({ value: object({ address: { value: object({ stringValue: text }) } }) });
        const failed = (number) => ({ errn: number });
        const refused = (number) => ({ undelivered: number });
        const list = code('list');
        const answers = { sele: \(selection), pins: \(place) };
        const asked = [];
        function record() {
          const fields = {};
          return object({ setDescriptorForKeyword(value, key) { fields[key] = value; }, coerceToDescriptorType(type) { return object({ type, fields }); } });
        }
        const $ = () => object({});
        $.NSURL = { URLWithString: fileURL };
        $.NSAppleEventDescriptor = {
          get recordDescriptor() { return record(); },
          nullDescriptor: 'the application',
          descriptorWithTypeCode: (number) => number,
          descriptorWithEnumCode: (number) => number,
          descriptorWithBundleIdentifier: (name) => name,
          appleEventWithEventClassEventIDTargetDescriptorReturnIDTransactionID(eventClass, id, target) {
            const parameters = {};
            return {
              setParamDescriptorForKeyword(value, key) { parameters[key] = value; },
              sendEventWithOptionsTimeoutError(options, seconds, problem) {
                const { [code('seld')]: wanted, [code('from')]: container } = parameters[code('----')].fields;
                const name = ['sele', 'pins', 'pURL'].find((name) => code(name) === wanted);
                asked.push([target, name, parameters[code('rtyp')] === code('furl')].join(' '));
                // The real Finder gives the address of a thing it named before, and none of "the place for a new folder" or "the selection".
                const answer = name === 'pURL' ? container.address || failed(-1728) : container === 'the application' ? answers[name] : failed(-1728);
                if (answer.undelivered) { problem.code = answer.undelivered; return nil; }
                return object({ paramDescriptorForKeyword: (key) => key === code('errn') ? object({ int32Value: answer.errn || 0 }) : answer.value || nil });
              }
            };
          }
        };
        """)
        // The two scripts have a `code` of their own.
        let text = context.evaluateScript("(() => {" + FinderQuery.script + "\nreturn run(); })()")
        if let exception = context.exception {
            let number = try #require(exception.objectForKeyedSubscript("errorNumber"))
            try #require(number.isNumber, "not an error of Finder: \(exception)")
            return (nil, number.toInt32())
        }
        let questions = try #require(context.evaluateScript("asked")?.toArray() as? [String])
        #expect(questions.prefix(2) == ["com.apple.finder sele true", "com.apple.finder pins false"], "one question for the whole selection")
        #expect(questions.dropFirst(2).allSatisfy { $0 == "com.apple.finder pURL false" } && questions.count <= 3)
        return (try FinderQuery.parse(try #require(text?.toString())), nil)
    }

    @Test func theSelectionAndTheFolderOfTheFrontWindow() throws {
        let said = try answer(selection: "urls(['file:///Users/tester/a%20b.txt', 'file:///Users/tester/%22c%22%0A.txt', 'file:///Users/tester/Folder/'])")
        #expect(said.state == FinderState(selection: ["/Users/tester/a b.txt", "/Users/tester/\"c\"\n.txt", "/Users/tester/Folder"], frontWindowFolder: "/Users/tester"))
    }

    @Test("A window without a folder is no folder", arguments: ["failed(-1728)", "folder('afp://server/share')", "folder('')"])
    func noFolder(place: String) throws {
        #expect(try answer(selection: "urls([])", place: place).state == FinderState(selection: [], frontWindowFolder: nil))
    }

    /// Measured on macOS 15 and 26: Finder refuses the whole list when the network is in it, and gives an address without a path for a file that is gone.
    @Test("Something selected that has no path is not an empty selection", arguments: [
        "failed(-1708)", "failed(-1700)", "urls(['file:///Users/tester/a.txt', 'file://'])", "urls([nil])", "urls(['afp://server/share'])"
    ])
    func withoutPath(selection: String) {
        #expect(throws: SelectionWithoutPath()) { try answer(selection: selection) }
    }

    @Test("A refusal by macOS is not an empty answer", arguments: ["refused(-1743)", "failed(-1743)"])
    func refused(answered: String) throws {
        #expect(try answer(selection: answered).failure == -1743)
        #expect(try answer(selection: "urls([])", place: answered).failure == -1743)
    }

    @Test func anotherErrorOfFinderIsNotAnEmptySelection() throws {
        #expect(try answer(selection: "failed(-1712)").failure == -1712)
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
