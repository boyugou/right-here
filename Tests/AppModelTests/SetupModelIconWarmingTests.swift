import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: icons are read before a page draws them")
struct SetupModelIconWarmingTests {
    @Test func theFirstRunsAppsAreWarmedWithTheRest() {
        let offer = SetupOffer(terminals: [.init(id: "ghostty", name: "Ghostty", available: true, icon: .app("com.mitchellh.ghostty"))],
                               editors: [.init(id: "vscode", name: "Visual Studio Code", available: true, icon: .app("com.microsoft.VSCode"))],
                               agents: [.init(id: "claude", name: "Claude Code", available: true)])
        let wanted = SetupModel.iconsToWarm([], offer: offer)
        #expect(wanted == [.app("com.mitchellh.ghostty"), .app("com.microsoft.VSCode")], "the chips of a first run draw these; an agent has no icon")
        #expect(SetupModel.iconsToWarm([]) == [])
    }

    @Test func aNewFilesLineInTheListsHasTheNewFileGlyphAndAnAppKeepsItsIcon() {
        #expect(SetupModel.listIcon(.fileType("md")) == .symbol("doc.badge.plus"), "the file type's own icon, a white page, drew as a faint sliver among glyphs")
        #expect(SetupModel.listIcon(.app("com.mitchellh.ghostty")) == .app("com.mitchellh.ghostty"))
        #expect(SetupModel.listIcon(.symbol("terminal")) == .symbol("terminal"))
        #expect(SetupModel.listIcon(nil) == nil)
    }
}

/// From an independent review of the window's editing (2026-11-05): what a yes, an Undo, a saved text and Apply make, against files that something else changes meanwhile.
