import Testing
@testable import RightHereCore

/// macOS lists Finder extensions under File Providers in System Settings. Its entry named Finder has only the Quick Actions, and every text of
/// Right Here sent people there until 1.6 (docs/decisions/0018-setup.md).
@Suite("Where the Finder extension is switched on")
struct ExtensionPlaceTests {
    /// The text of the topic `mcp` is in RightHereMCP, and it does not name the page.
    @Test(arguments: Documentation.topics.filter { $0 != "mcp" }) func noGuideSendsAPersonToTheEntryNamedFinder(topic: String) throws {
        let text = try #require(Documentation.text(for: topic)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(!text.contains("Login Items & Extensions › Finder"))
        #expect(!text.contains("Login Items & Extensions, Finder"))
    }

    @Test(arguments: Localizations.languages) func theSwitchNamesTheInstalledEdition(_ language: String) {
        let localizer = Localizer(languages: [language])
        let direct = localizer.render(.appStepTwoBody(AppIdentity.productName))
        let store = localizer.render(.appStepTwoBody("Right Here for Finder"))
        #expect(direct.contains("Right Here"))
        #expect(!direct.contains("Right Here for Finder"))
        #expect(store.contains("Right Here for Finder"))
    }

    @Test func theTextsOfTheAppNameFileProviders() {
        let texts: [LocalizedMessage] = [.appFixExtensionEnable, .doctorFixExtensionEnable, .appStepTwoBody(AppIdentity.productName)]
        for text in texts {
            let english: String = text.english()
            #expect(english.contains("File Providers"), "\(english)")
        }
    }
}
