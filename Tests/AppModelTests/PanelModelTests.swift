import Foundation
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@MainActor
@Suite("The panel's model")
struct PanelModelTests {
    /// A Finder that answers when the test says so, and what was run.
    @MainActor
    private final class Stage {
        var answer: Result<FinderState, any Error> = .success(FinderState(selection: [], frontWindowFolder: "/Users/tester/code"))
        var ran: [(id: String, context: HereContext)] = []
        var contexts: [HereContext] = []
        var memory = PanelMemory()
        var timesRemembered = 0

        func model() -> PanelModel {
            PanelModel(memory: memory, ask: { try self.answer.get() }, menu: { self.contexts.append($0); return Self.menu($0) }, run: { self.ran.append(($0, $1)) },
                       remember: { self.memory = $0; self.timesRemembered += 1 })
        }

        /// A folder has a third action that a file has not.
        static func menu(_ context: HereContext) -> [MenuNode] {
            func action(_ id: String, _ title: String) -> MenuNode { MenuNode(kind: .action, title: title, icon: nil, actionID: id, children: []) }
            return [action("open.terminal", "Open in Terminal"), action("copy-path.absolute", "Absolute Path")]
                + (context.items.isEmpty ? [action("new-file.txt", "Text File")] : [])
        }
    }

    @Test func theListIsThereBeforeFinderAnswers() {
        let model = Stage().model()
        #expect(model.target == .asking)
        #expect(model.rows.count == 3)
        #expect(model.selected == "open.terminal")
    }

    @Test func nothingSelectedMeansTheFolderOfTheWindow() async {
        let stage = Stage(), model = stage.model()
        await model.look()
        model.choose()
        #expect(stage.ran.map(\.id) == ["open.terminal"])
        #expect(stage.ran.first?.context == HereContext(origin: .panel, container: URL(fileURLWithPath: "/Users/tester/code")))
        #expect(model.targetName == "code")
    }

    @Test func aSelectionIsWhatTheActionIsFor() async {
        let stage = Stage()
        stage.answer = .success(FinderState(selection: ["/Users/tester/code/a.txt", "/Users/tester/code/b.txt"], frontWindowFolder: "/Users/tester/code"))
        let model = stage.model()
        await model.look()
        #expect(model.rows.map(\.actionID) == ["open.terminal", "copy-path.absolute"], "the list is that of the selection")
        #expect(model.targetName == "a.txt +1")
        #expect(model.longestList == 3, "the panel does not get lower under the pointer")
        model.choose("copy-path.absolute")
        #expect(stage.ran.first?.context.items.map(\.path) == ["/Users/tester/code/a.txt", "/Users/tester/code/b.txt"])
    }

    @Test func anActionChosenBeforeTheAnswerRunsOnceWithIt() async {
        let stage = Stage(), model = stage.model()
        model.query = "abs"
        model.choose()
        #expect(stage.ran.isEmpty, "nobody knows yet what it is for")
        await model.look()
        #expect(stage.ran.map(\.id) == ["copy-path.absolute"])
        await model.look()
        #expect(stage.ran.count == 1)
    }

    @Test("Going on takes back an action that waits for the answer", arguments: [false, true])
    func anActionThatWaitsIsTakenBack(byTyping: Bool) async {
        let stage = Stage(), model = stage.model()
        model.choose()
        if byTyping { model.query = "abs" } else { model.move(1) }
        await model.look()
        #expect(stage.ran.isEmpty && model.selected == "copy-path.absolute")
    }

    @Test func anActionThatTheSelectionDoesNotHaveIsNotRun() async {
        let stage = Stage()
        stage.answer = .success(FinderState(selection: ["/Users/tester/code/a.txt"], frontWindowFolder: "/Users/tester/code"))
        let model = stage.model()
        model.choose("new-file.txt")
        await model.look()
        #expect(stage.ran.isEmpty)
        #expect(model.rows.count == 2)
    }

    @Test func typingChoosesTheClosestAndTheArrowsStayInTheList() async {
        let model = Stage().model()
        await model.look()
        model.move(1)
        #expect(model.selected == "copy-path.absolute")
        model.move(-5)
        #expect(model.selected == "open.terminal")
        model.move(50)
        #expect(model.selected == "new-file.txt")
        model.query = "path"
        #expect(model.selected == "copy-path.absolute")
        model.query = "nothing like it"
        #expect(model.rows.isEmpty && model.selected == nil)
        model.move(1)
        model.choose()
        #expect(model.selected == nil)
    }

    @Test("The row that was chosen for the same letters is first the next time", arguments: [false, true])
    func aChoiceIsRemembered(beforeTheAnswer: Bool) async {
        let stage = Stage(), first = stage.model()
        if !beforeTheAnswer { await first.look() }
        first.query = "te"
        #expect(first.rows.map(\.actionID) == ["new-file.txt", "open.terminal", "copy-path.absolute"])
        first.move(1)
        first.choose()
        if beforeTheAnswer {
            #expect(stage.timesRemembered == 0, "it has not run yet")
            await first.look()
        }
        #expect(stage.ran.map(\.id) == ["open.terminal"])

        let second = stage.model()
        second.query = "te"
        #expect(second.rows.map(\.actionID) == ["open.terminal", "new-file.txt", "copy-path.absolute"])
        #expect(second.selected == "open.terminal")
        await second.look()
        second.choose()
        #expect(stage.ran.map(\.id) == ["open.terminal", "open.terminal"])
        #expect(stage.memory.action(for: "te") == "open.terminal", "taking it again does not forget it")
        #expect(stage.timesRemembered == 1, "and there is nothing to write")
    }

    @Test func theFirstRowIsNothingToRemember() async {
        let stage = Stage(), model = stage.model()
        await model.look()
        model.query = "abs"
        model.choose()
        model.query = ""
        model.choose("copy-path.absolute")
        #expect(stage.ran.count == 2)
        #expect(stage.timesRemembered == 0)
    }

    @Test func theChosenRowStaysWhenTheAnswerComes() async {
        let model = Stage().model()
        model.move(1)
        await model.look()
        #expect(model.selected == "copy-path.absolute")
    }

    @Test func withoutThePermissionNothingRuns() async {
        let stage = Stage()
        stage.answer = .failure(ExecutionError.automationDenied(application: "Finder"))
        let model = stage.model()
        model.choose()
        await model.look()
        #expect(model.target == .notAllowed)
        #expect(model.rows.isEmpty)
        #expect(model.longestList == 3)
        model.choose("open.terminal")
        #expect(stage.ran.isEmpty)
    }

    @Test("What is no folder of this Mac is not taken for one", arguments: [nil, "", "server/share"])
    func nothingOfThisMac(folder: String?) async {
        let stage = Stage()
        stage.answer = .success(FinderState(selection: ["not a path"], frontWindowFolder: folder))
        let model = stage.model()
        await model.look()
        #expect(model.target == .nothing)
        #expect(stage.contexts.count == 1, "no menu is made for it")
    }

    @Test func theKeyboardIsTakenBackWhenTheQuestionOfMacOSIsGone() async {
        var inFront = [PermissionQuestion.app, PermissionQuestion.app, "com.apple.finder", "com.apple.finder"]
        // A busy machine needed longer than the panel's own two seconds.
        await PermissionQuestion.isGone(within: .seconds(600)) { inFront.removeFirst() }
        #expect(inFront == ["com.apple.finder"])
    }

    @Test func aQuestionThatStaysIsNotWaitedForWithoutEnd() async {
        var looks = 0
        await PermissionQuestion.isGone(within: .milliseconds(60)) { looks += 1; return PermissionQuestion.app }
        #expect(looks > 1)
    }

    @Test func onlyAnotherAppInTheDockTakesThePanelAway() {
        #expect(PermissionQuestion.isLeft(front: "com.example.editor", isInDock: true))
        #expect(!PermissionQuestion.isLeft(front: "com.apple.finder", isInDock: true))
        #expect(!PermissionQuestion.isLeft(front: PermissionQuestion.app, isInDock: true))
        #expect(!PermissionQuestion.isLeft(front: "com.example.menu", isInDock: false))
        #expect(!PermissionQuestion.isLeft(front: nil, isInDock: true))
    }

    @Test func theKeysOfAnInputMethodAreItsOwn() {
        #expect(PanelKey(code: 36, isComposing: false) == .choose)
        #expect(PanelKey(code: 125, isComposing: false) == .move(1))
        #expect(PanelKey(code: 45, control: true, isComposing: false) == .move(1))
        #expect(PanelKey(code: 45, isComposing: false) == nil, "the letter n")
        #expect(PanelKey(code: 53, isComposing: false) == .close)
        for code: UInt16 in [36, 53, 125, 126] { #expect(PanelKey(code: code, isComposing: true) == nil) }
    }
}
