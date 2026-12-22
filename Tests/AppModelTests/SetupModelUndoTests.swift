import Foundation
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: Undo in the Edit menu")
@MainActor
struct SetupModelUndoTests {
    private static let source = "[general]\nagents = [\"claude\", \"codex\"]\n[menu]\nitems = [\"open-terminal\", \"open-editor\", \"copy-path\"]\n"

    private func started() async throws -> (Mac, UndoManager) {
        let mac = try Mac()
        try mac.writeConfig(Self.source)
        await mac.model.refresh()
        let undo = UndoManager()
        // A test has no run loop that would close the group of an event.
        undo.groupsByEvent = false
        mac.model.undoManager = undo
        return (mac, undo)
    }

    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }

    @Test func undoTakesBackSeveralChangesTheNewestFirstAlsoFromAnotherSection() async throws {
        let (mac, undo) = try await started(); defer { mac.cleanUp() }
        mac.model.select(.menu)
        await mac.model.removeMenuRow(3)
        let first = text(mac)
        mac.model.select(.agents)
        await mac.model.setAgent("codex", enabled: false)
        #expect(text(mac) != first && undo.canUndo)
        mac.model.select(.overview)
        undo.undo()
        #expect(await mac.eventually { text(mac) == first && !mac.model.isWorking })
        undo.undo()
        #expect(await mac.eventually { text(mac) == Self.source && !mac.model.isWorking })
        #expect(!undo.canUndo && mac.model.undoable.isEmpty && mac.model.editRefusal == nil)
    }

    @Test func theUndoButtonTakesTheChangeOffTheStack() async throws {
        let (mac, undo) = try await started(); defer { mac.cleanUp() }
        await mac.model.removeMenuRow(1)
        #expect(undo.canUndo)
        await mac.model.undoEdit()
        #expect(text(mac) == Self.source)
        #expect(!undo.canUndo && mac.model.undoable.isEmpty, "the next Undo would ask for what is taken back already")
    }

    @Test func undoLeavesAFileThatSomethingElseChangedAsItIsAndSaysSo() async throws {
        let (mac, undo) = try await started(); defer { mac.cleanUp() }
        mac.model.select(.menu)
        await mac.model.removeMenuRow(1)
        let written = text(mac) + "# Written by another editor\n"
        try mac.writeConfig(written)
        undo.undo()
        #expect(await mac.eventually { mac.model.editRefusal != nil })
        #expect(text(mac) == written)
    }
}
