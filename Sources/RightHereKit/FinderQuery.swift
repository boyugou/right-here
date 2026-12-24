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

/// Asks Finder what is selected. This sends Apple events, so macOS asks the person once to let
/// the calling app control Finder; the answer is a clear error until they do.
public struct FinderQuery: Sendable {
    private let runner: any ProcessRunner

    public init(runner: any ProcessRunner = LiveProcessRunner()) {
        self.runner = runner
    }

    private static let step = "ask Finder for its selection"

    /// Constant JavaScript for Automation. It returns JSON, so no file name can break the parsing. What Finder cannot answer (a window that
    /// shows no folder) is left out; that macOS refuses to ask it at all is an error, or a person would be told that nothing is selected.
    static let script = """
    ObjC.import('Foundation');
    function pathOf(item) {
      return ObjC.unwrap($.NSURL.URLWithString(item.url()).path);
    }
    function run() {
      const finder = Application('Finder');
      const unlessRefused = (error) => { if (error.errorNumber === -1743) throw error; };
      let selection = [];
      try { selection = finder.selection().map(pathOf); } catch (error) { unlessRefused(error); }
      let folder = null;
      try { folder = pathOf(finder.insertionLocation()); } catch (error) { unlessRefused(error); }
      return JSON.stringify({ selection: selection, frontWindowFolder: folder });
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
        return try JSONDecoder().decode(FinderState.self, from: Data(text.utf8))
    }
}
