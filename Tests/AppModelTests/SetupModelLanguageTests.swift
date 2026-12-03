import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the language")
@MainActor
struct SetupModelLanguageTests {
    @Test func choosingALanguageWritesItAndTheWindowIsInItAtOnce() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        #expect(mac.model.localizer == .system)
        await mac.model.setLanguage("ar")
        #expect(try String(contentsOf: mac.paths.configFile, encoding: .utf8).contains("language = \"ar\""))
        #expect(mac.model.localizer.resolvedLanguage == "ar" && mac.model.localizer.isRightToLeft, "the window is written, and laid out, in the language before the next full read")
        #expect(mac.model.configEdit?.message == .appEditSaved)
        await mac.model.setLanguage(nil)
        #expect(mac.model.snapshot?.language == nil && mac.model.localizer == .system)
        #expect(try !String(contentsOf: mac.paths.configFile, encoding: .utf8).contains("language"))
        await mac.model.setLanguage("klingon")
        #expect(mac.model.snapshot?.language == nil, "a language the app does not have is not written")
    }
}
