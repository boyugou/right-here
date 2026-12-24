import Foundation
import RightHereCore

/// What Finder is showing right now.
public struct FinderState: Sendable, Equatable, Codable {
    /// The selected items of the frontmost Finder window (or the desktop).
    public var selection: [String]
    /// The folder where Finder would make a new one: that of the frontmost window, or the Desktop when that is in front or there is no window.
    public var frontWindowFolder: String?

    public init(selection: [String], frontWindowFolder: String?) {
        self.selection = selection
        self.frontWindowFolder = frontWindowFolder
    }
}

/// Something without a path is selected in Finder: the network in the window of the computer, or a file that is gone. The panel has words of its own for it.
public struct SelectionWithoutPath: Error, Equatable, LocalizedError {
    public init() {}

    public var errorDescription: String? {
        "Finder gives no path for something that is selected, such as a network location or a file that is gone. Select only files and folders."
    }
}

/// Asks Finder what is selected. This sends Apple events, so macOS asks the person once to let
/// the calling app control Finder; the answer is a clear error until they do.
public struct FinderQuery: Sendable {
    private let runner: any ProcessRunner

    public init(runner: any ProcessRunner = LiveProcessRunner()) {
        self.runner = runner
    }

    private static let step = "ask Finder for its selection"

    /// Constant JavaScript for Automation. It returns JSON, so no file name can break the parsing.
    ///
    /// The whole selection is one question, "the selection, as file URLs" (ADR 0054): asking for the URL of each item took 22 seconds for 1000 files on
    /// macOS 26, and this takes one. JavaScript for Automation has no words for that type, so the Apple event is put together here.
    ///
    /// `selection` is `null` when something without a path is selected: Finder then refuses the list, or gives an address without a path for a file that is
    /// gone. That macOS refuses to ask Finder at all is an error, or a person would be told that nothing is selected. A window that shows no folder is no error.
    static let script = """
    ObjC.import('Foundation');
    const Descriptor = $.NSAppleEventDescriptor;
    const code = (text) => Array.from(text).reduce((sum, letter) => sum * 256 + letter.charCodeAt(0), 0);
    function property(name, container) {
      const specifier = Descriptor.recordDescriptor;
      specifier.setDescriptorForKeyword(Descriptor.descriptorWithTypeCode(code('prop')), code('want'));
      specifier.setDescriptorForKeyword(container, code('from'));
      specifier.setDescriptorForKeyword(Descriptor.descriptorWithEnumCode(code('prop')), code('form'));
      specifier.setDescriptorForKeyword(Descriptor.descriptorWithTypeCode(code(name)), code('seld'));
      return specifier.coerceToDescriptorType(code('obj '));
    }
    function ask(specifier, type) {
      const finder = Descriptor.descriptorWithBundleIdentifier('com.apple.finder');
      const event = Descriptor.appleEventWithEventClassEventIDTargetDescriptorReturnIDTransactionID(code('core'), code('getd'), finder, -1, 0);
      event.setParamDescriptorForKeyword(specifier, code('----'));
      if (type) event.setParamDescriptorForKeyword(Descriptor.descriptorWithTypeCode(code(type)), code('rtyp'));
      // Not Ref(): with it this call ends osascript with a segmentation fault.
      const problem = $();
      const waitForReply = 3;
      const reply = event.sendEventWithOptionsTimeoutError(waitForReply, 120, problem);
      const number = reply.isNil() ? problem.code : reply.paramDescriptorForKeyword(code('errn')).int32Value;
      if (number) return { error: Number(number) };
      return { value: reply.paramDescriptorForKeyword(code('----')) };
    }
    function failure(number) {
      const error = new Error('Finder did not answer');
      error.errorNumber = number;
      return error;
    }
    function pathOf(url) {
      return !url.isNil() && url.isFileURL && ObjC.unwrap(url.path) || null;
    }
    function run() {
      const application = Descriptor.nullDescriptor;
      const selected = ask(property('sele', application), 'furl');
      const notAFile = [-1700, -1708];
      if (selected.error && !notAFile.includes(selected.error)) throw failure(selected.error);
      let selection = null;
      if (selected.value) {
        const items = selected.value.coerceToDescriptorType(code('list'));
        selection = Array.from({ length: Number(items.numberOfItems) }, (_, index) => pathOf(items.descriptorAtIndex(index + 1).fileURLValue));
        if (selection.includes(null)) selection = null;
      }
      // Finder does not answer "the address of the place for a new folder", only the two questions one after the other.
      const place = ask(property('pins', application));
      const address = place.value ? ask(property('pURL', place.value)) : place;
      if (address.error === -1743) throw failure(address.error);
      const text = address.value ? ObjC.unwrap(address.value.stringValue) : null;
      return JSON.stringify({ selection: selection, frontWindowFolder: text ? pathOf($.NSURL.URLWithString(text)) : null });
    }
    """

    /// - Parameter timeout: How long an answer may take. The first time, it is as long as the person looks at macOS's question.
    public func current(timeout: Duration = .seconds(15)) async throws -> FinderState {
        let result = try await runner.run(
            ProcessStep(executable: "/usr/bin/osascript", arguments: ["-l", "JavaScript", "-"], standardInput: Self.script),
            timeout: timeout
        )
        if let limit = result.terminatedAfter { throw ExecutionError.timedOut(step: Self.step, seconds: Int(limit.components.seconds)) }
        guard result.status == 0 else {
            if result.standardError.contains("(-1743)") { throw ExecutionError.automationDenied(application: "Finder") }
            throw ExecutionError.stepFailed(index: 0, step: Self.step,
                                            message: result.standardError.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return try Self.parse(result.standardOutput)
    }

    static func parse(_ output: String) throws -> FinderState {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = try JSONDecoder().decode(Answer.self, from: Data(text.utf8))
        // Not an empty selection: the action would then be for the folder of the window.
        guard let selection = answer.selection else { throw SelectionWithoutPath() }
        return FinderState(selection: selection, frontWindowFolder: answer.frontWindowFolder)
    }

    private struct Answer: Decodable {
        var selection: [String]?
        var frontWindowFolder: String?
    }
}
