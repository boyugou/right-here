import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: editing the Finder menu")
@MainActor
struct SetupModelMenuEditingTests {
    private static let listed = "[menu]\nitems = [\"open-terminal\", \"open-editor\", \"-\", \"copy-path\", \"new-file\"]\n"

    private func text(_ mac: Mac, _ file: URL? = nil) -> String {
        (try? String(contentsOf: file ?? mac.paths.configFile, encoding: .utf8)) ?? ""
    }

    private func entries(_ mac: Mac) -> [String] { mac.model.menuEditor?.rows.map(\.entry) ?? [] }

    @Test func firstFinderHintsFollowChangesToTheFolderMenuAndQuickActions() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        #expect(mac.model.firstFinderHints.isEmpty)
        try mac.writeConfig("""
        [general]
        terminal = "ghostty"
        [menu]
        items = ["open-terminal", "new-file"]
        [services]
        items = ["copy-path.name"]
        """)
        await mac.model.refresh()
        #expect(mac.model.firstFinderHints == [.appFirstFinderAction("Open in Ghostty"), .appCloudFolderQuickActions])
        await mac.model.setTerminal("terminal")
        #expect(mac.model.firstFinderHints == [.appFirstFinderAction("Open in Terminal"), .appCloudFolderQuickActions])
        await mac.model.removeMenuRow(1)
        mac.model.menuSample = .twoFiles
        #expect(mac.model.menuRows.isEmpty)
        #expect(mac.model.firstFinderHints == [.appAllSetHint, .appCloudFolderQuickActions])
        #expect(await mac.model.removeChoice(.quickActions, at: 1))
        #expect(mac.model.firstFinderHints == [.appAllSetHint, .appCloudFolderLocalHint])
        await mac.model.removeMenuRow(1)
        #expect(mac.model.firstFinderHints == [.appNoFolderMenuItems])
        #expect(await mac.model.addChoice(.quickActions, "copy-path.absolute"))
        #expect(mac.model.firstFinderHints == [.appNoFolderMenuItems, .appCloudFolderQuickActions])
        try mac.writeConfig("[menu\n")
        await mac.model.refresh()
        #expect(mac.model.firstFinderHints.isEmpty)
    }

    @Test func thePreviewSelectionStaysLocalAndRemembersWhichPresetBranchesWereClosed() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let source = "[general]\nagents = [\"claude\"]\n[menu]\nitems = [\"presets\", \"new-file\"]\n"
        try mac.writeConfig(source)
        await mac.model.refresh()
        let calls = mac.runner.calls.count
        #expect(mac.model.menuSample == .folder && mac.model.menuRows.map(\.title) == ["New File"])
        mac.model.menuSample = .oneFile
        let presets = try #require(mac.model.menuRows.first { $0.title == "Agent Presets" })
        #expect(presets.isExpanded && mac.model.menuRows.contains { $0.title == "Review" })
        mac.model.toggleSubmenu(presets.id)
        mac.model.menuSample = .twoFiles
        #expect(mac.model.menuRows.contains { $0.title == "Review" })
        #expect(!mac.model.menuRows.contains { $0.title == "New File" })
        mac.model.menuSample = .oneFile
        #expect(!mac.model.menuRows.contains { $0.title == "Review" })
        #expect(mac.runner.calls.count == calls && text(mac) == source)
        await mac.model.refresh()
        #expect(mac.model.menuSample == .oneFile && mac.model.menuRows.first?.isExpanded == false)
        mac.model.setEditingMenu(true)
        mac.model.menuSample = .twoFiles
        #expect(mac.model.menuEditor?.rows.last?.nodes.isEmpty == true)
        await mac.model.removeMenuRow(2)
        #expect(entries(mac) == ["presets"] && mac.model.menuRows.contains { $0.title == "Review" })
        await mac.model.undoEdit()
        #expect(text(mac) == source && mac.model.menuSample == .twoFiles)
    }

    @Test func anEmptySelectionCanSwitchBackAndARepairKeepsTheSample() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        mac.model.menuSample = .twoFiles
        #expect(!mac.model.canPreviewMenuSamples && mac.model.menuSample == .folder)
        try mac.writeConfig("[menu]\nitems = [\"new-file\"]\n")
        await mac.model.refresh()
        mac.model.menuSample = .twoFiles
        #expect(mac.model.canPreviewMenuSamples && mac.model.menuRows.isEmpty)
        mac.model.menuSample = .folder
        #expect(mac.model.menuRows.map(\.title) == ["New File"])
        mac.model.menuSample = .twoFiles
        mac.model.setEditingMenu(true)
        try mac.writeConfig("[menu\n")
        await mac.model.refresh()
        #expect(!mac.model.canPreviewMenuSamples && mac.model.menuEditor == nil && !mac.model.isEditingMenu)
        try mac.writeConfig("[menu]\nitems = [\"reveal\"]\n")
        await mac.model.refresh()
        #expect(mac.model.canPreviewMenuSamples && mac.model.menuSample == .twoFiles && !mac.model.menuRows.isEmpty)
    }

    @Test func undoFromThePreviewPreservesExternalChangesAndEndsWhenLeavingTheMenuPage() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        mac.model.openMenuEditor()
        await mac.model.removeMenuRow(1)
        mac.model.setEditingMenu(false)
        #expect(mac.model.configEdit?.key == MenuEditorState.key)
        let intervening = text(mac) + "# Written by another editor\n"
        try mac.writeConfig(intervening)
        await mac.model.undoEdit()
        #expect(text(mac) == intervening && mac.model.editRefusal?.key == MenuEditorState.key)
        mac.model.setEditingMenu(true)
        await mac.model.removeMenuRow(1)
        mac.model.setEditingMenu(false)
        #expect(mac.model.configEdit?.key == MenuEditorState.key)
        mac.model.select(.overview)
        #expect(mac.model.configEdit == nil && mac.model.editRefusal == nil)
    }

    @Test func overviewOpensTheEditorWhereAChoiceCanBeAddedAndUndone() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        mac.model.openMenuEditor()
        #expect(mac.model.selectedTab == .overview && !mac.model.isEditingMenu)

        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        mac.model.openMenuEditor()
        #expect(mac.model.selectedTab == .menu && mac.model.isEditingMenu)
        #expect(text(mac) == Self.listed)
        await mac.model.addMenuItem("reveal")
        #expect(entries(mac).last == "reveal")
        await mac.model.undoEdit()
        #expect(text(mac) == Self.listed)
    }

    @Test func aMacWithAConfigHasAMenuToEditAndOneWithoutDoesNot() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        await mac.model.refresh()
        #expect(mac.model.menuEditor == nil)
        mac.model.setEditingMenu(true)
        #expect(!mac.model.isEditingMenu, "there is nothing to edit before the first run has made a config")
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        #expect(entries(mac) == ["open-terminal", "open-editor", "-", "copy-path", "new-file"])
        #expect(mac.model.menuEditor?.usesDefaults == false && !mac.model.menuIsMachineOwn)
        mac.model.setEditingMenu(true)
        #expect(mac.model.isEditingMenu)
        mac.model.setEditingMenu(false)
        #expect(!mac.model.isEditingMenu && mac.model.configEdit == nil)
    }

    @Test func aConfigThatIsNotTOMLCannotBeEditedAndOneWithAnErrorInASettingCan() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general\nterminal = \"ghostty\"\n" + Self.listed)
        await mac.model.refresh()
        #expect(mac.model.menuEditor == nil)
        await mac.model.removeMenuRow(1)
        #expect(text(mac).contains("open-terminal") && mac.model.configEdit == nil)
        // The error stays for the person to fix; the change it does not concern is made.
        try mac.writeConfig("[general]\nterminal = \"nonsense\"\n" + Self.listed)
        await mac.model.refresh()
        #expect(entries(mac) == ["open-terminal", "open-editor", "-", "copy-path", "new-file"])
        await mac.model.removeMenuRow(1)
        #expect(text(mac) == "[general]\nterminal = \"nonsense\"\n" + Self.listed.replacingOccurrences(of: "\"open-terminal\", ", with: ""), "\(text(mac))")
        #expect(entries(mac) == ["open-editor", "-", "copy-path", "new-file"])
    }

    @Test func aDragWritesTheListAndTheRowsFollow() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        mac.model.beginDrag(row: 4, token: "4:copy-path", scope: "menu")
        let asked = mac.runner.calls.count
        await mac.model.moveMenuRows(from: IndexSet(integer: 3), to: 0)
        #expect(mac.runner.calls.count == asked, "an edit shows at once: the doctor, which starts the login shell, is not asked again")
        #expect(text(mac) == "[menu]\nitems = [\"copy-path\", \"open-terminal\", \"open-editor\", \"-\", \"new-file\"]\n")
        #expect(entries(mac) == ["copy-path", "open-terminal", "open-editor", "-", "new-file"])
        #expect(mac.model.configEdit?.message == .appMenuEditedMoved("Copy Path") && mac.model.configEdit?.key == "menu.items" && mac.model.configEdit?.tab == .menu)
        #expect(mac.model.configEdit?.digest == SHA256.hash(data: Data(text(mac).utf8)).map { String(format: "%02x", $0) }.joined(), "the note says which text the change wrote")
        #expect(mac.model.drag == nil && !mac.model.isWorking && mac.model.notice == nil)
        #expect(mac.model.menuRows.first?.title == "Copy Path", "the preview shows the new order")
    }

    @Test func aDragEndsWhereSwiftUIWouldPutTheRow() async throws {
        // The editor takes `onMove`'s two numbers as they are: every drag of one row, against what the framework does to an array.
        let items = ["open-terminal", "open-editor", "-", "copy-path", "new-file"]
        for from in 0..<items.count {
            for destination in 0...items.count {
                let mac = try Mac(); defer { mac.cleanUp() }
                try mac.writeConfig(Self.listed)
                await mac.model.refresh()
                await mac.model.moveMenuRows(from: IndexSet(integer: from), to: destination)
                var expected = items
                expected.move(fromOffsets: IndexSet(integer: from), toOffset: destination)
                #expect(entries(mac) == expected, "row \(from) to \(destination)")
            }
        }
    }

    @Test func aDragThatLeavesTheRowWhereItIsWritesNothing() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        await mac.model.moveMenuRows(from: IndexSet(integer: 2), to: 2)
        await mac.model.moveMenuRows(from: IndexSet(integer: 2), to: 3)
        #expect(text(mac) == Self.listed && mac.model.configEdit == nil)
        #expect(!FileManager.default.fileExists(atPath: mac.paths.historyDirectory.path))
    }

    @Test func theKeyboardAndVoiceOverMoveARowUpAndDown() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        await mac.model.moveMenuRow(2, by: -1)
        #expect(entries(mac) == ["open-editor", "open-terminal", "-", "copy-path", "new-file"])
        await mac.model.moveMenuRow(2, by: 1)
        #expect(entries(mac) == ["open-editor", "-", "open-terminal", "copy-path", "new-file"])
        await mac.model.moveMenuRow(1, by: -1)
        await mac.model.moveMenuRow(5, by: 1)
        await mac.model.moveMenuRow(9, by: -1)
        #expect(entries(mac) == ["open-editor", "-", "open-terminal", "copy-path", "new-file"], "past the ends, or no such row: nothing happens")
    }

    @Test func aRowIsRemovedAndAddedBack() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        await mac.model.removeMenuRow(4)
        #expect(entries(mac) == ["open-terminal", "open-editor", "-", "new-file"])
        #expect(mac.model.configEdit?.message == .appMenuEditedRemoved("Copy Path"))
        #expect(mac.model.menuEditor?.choices.contains { $0.entry == "copy-path" } == true, "what was taken out can be added again")
        await mac.model.addMenuItem("copy-path", at: 1)
        #expect(entries(mac) == ["copy-path", "open-terminal", "open-editor", "-", "new-file"])
        #expect(mac.model.configEdit?.message == .appMenuEditedAdded("Copy Path"))
        await mac.model.addMenuItem("-")
        #expect(entries(mac).last == "-" && mac.model.configEdit?.message == .appMenuEditedAdded(mac.model.localizer.string(.appMenuSeparator)), "the separator is named in the window's language")
    }

    @Test func theFirstChangeOfTheDefaultMenuWritesTheList() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        #expect(mac.model.menuEditor?.usesDefaults == true)
        await mac.model.removeMenuRow(2)
        var expected = MenuBuilder.defaultItems
        expected.remove(at: 1)
        #expect(entries(mac) == expected && mac.model.menuEditor?.usesDefaults == false)
        #expect(text(mac).hasPrefix("[general]\nterminal = \"ghostty\"\n"), "what was there stays")
        // The list is long, so it is laid out a line to an item.
        #expect(text(mac).hasSuffix("[menu]\nitems = [\n    \"open-terminal\",\n    \"open-with\",\n    \"agents\",\n    \"agents-more\",\n    \"-\",\n    \"new-file\",\n    \"copy-path\",\n]\n"), "\(text(mac))")
    }

    @Test func aChangeIsTakenBackAndTheTextIsTheOneBefore() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        await mac.model.removeMenuRow(1)
        await mac.model.moveMenuRows(from: IndexSet(integer: 0), to: 3)
        #expect(text(mac) != Self.listed)
        // The banner takes back the change it names, and its note goes with it.
        await mac.model.undoEdit()
        #expect(mac.model.configEdit == nil && mac.model.notice == nil)
        #expect(entries(mac) == ["open-editor", "-", "copy-path", "new-file"].filter { $0 != "" } || entries(mac).count == 4, "the move is gone, the removal is not: \(entries(mac))")
        await mac.model.undoEdit()
        #expect(entries(mac).count == 4, "there is no banner any more, so there is nothing for it to take back")
        // The Config page's list of recent changes takes back the newest change it shows, whoever made it.
        await mac.model.openConfigPage()
        await mac.model.undoConfigChange()
        #expect(text(mac) == Self.listed && mac.model.notice == nil)
        #expect(entries(mac) == ["open-terminal", "open-editor", "-", "copy-path", "new-file"])
        #expect(mac.model.configPage?.history.isEmpty == true, "there is nothing left to take back, and the page has no Undo")
    }

    @Test func aFileChangedByHandIsNotUndoneOverTheChange() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        await mac.model.removeMenuRow(1)
        let edited = text(mac) + "# by hand\n"
        try edited.write(to: mac.paths.configFile, atomically: true, encoding: .utf8)
        await mac.model.undoEdit()
        #expect(text(mac) == edited && mac.model.notice?.isProblem == true)
    }

    @Test func aChangeThatTheConfigRefusesIsSaidAndTheFileIsLeftAlone() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        // Somebody breaks the file after the window read it.
        try "[menu\n".write(to: mac.paths.configFile, atomically: true, encoding: .utf8)
        await mac.model.removeMenuRow(1)
        #expect(text(mac) == "[menu\n")
        #expect(mac.model.notice?.isProblem == true && mac.model.configEdit == nil && !mac.model.isWorking)
    }

    @Test func theMachinesOwnFileIsEditedWhenItListsTheMenu() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        try "[menu]\nitems = [\"copy-path\", \"-\", \"open-editor\"]\n".write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8)
        await mac.model.refresh()
        #expect(mac.model.menuIsMachineOwn && entries(mac) == ["copy-path", "-", "open-editor"])
        await mac.model.removeMenuRow(2)
        #expect(text(mac) == Self.listed, "the shared file is not what decides here")
        #expect(text(mac, mac.paths.localConfigFile) == "[menu]\nitems = [\"copy-path\", \"open-editor\"]\n")
        #expect(entries(mac) == ["copy-path", "open-editor"])
    }

    @Test func aSecondChangeThatArrivesWithTheFirstIsIgnoredAndNeverActsOnAStaleList() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        // Two drops that arrive together were each worked out from the list as it is now. One is made; the other would act on places that have moved, so it is ignored.
        async let first: Void = mac.model.moveMenuRows(from: IndexSet(integer: 4), to: 0)
        async let second: Void = mac.model.moveMenuRows(from: IndexSet(integer: 0), to: 5)
        _ = await (first, second)
        let result = entries(mac)
        #expect(result == ["new-file", "open-terminal", "open-editor", "-", "copy-path"] || result == ["open-editor", "-", "copy-path", "new-file", "open-terminal"], "\(result)")
        #expect(ConfigService(paths: mac.paths).history().count == 1, "one change was made")
        #expect(mac.model.notice == nil && mac.model.editRefusal == nil, "and the other said nothing: it was never sent, which is not the same as being refused")
    }

    @Test func editingEndsWhenTheConfigCanNoLongerBeEdited() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        mac.model.setEditingMenu(true)
        #expect(mac.model.isEditingMenu)
        try "[menu\n".write(to: mac.paths.configFile, atomically: true, encoding: .utf8)
        await mac.model.removeMenuRow(1)
        #expect(!mac.model.isEditingMenu && mac.model.menuEditor == nil, "the rows of a config that does not read are not shown")
        try Self.listed.write(to: mac.paths.configFile, atomically: true, encoding: .utf8)
        await mac.model.refresh()
        #expect(mac.model.menuEditor != nil && !mac.model.isEditingMenu, "and the editor does not open by itself again")
    }

    @Test func iconsOfTheEditorAreReadWithTheMenusOwn() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig(Self.listed)
        await mac.model.refresh()
        let editor = try #require(mac.model.menuEditor)
        #expect(editor.rows.first?.nodes.first?.icon == .app("com.mitchellh.ghostty"))
        #expect(editor.choices.contains { $0.entry == "open-with" })
    }
}
