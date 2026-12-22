import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the page of one thing, which the header names and the section shows")
@MainActor
struct SetupModelDetailHeaderTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
        + "\n[[agent.claude.variant]]\nid = \"use-opus\"\ntitle = \"Use Opus\"\narguments = [\"--model\", \"opus\"]\n"
        + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"
        + "\n[[app]]\nid = \"pulsar\"\nname = \"Pulsar\"\nbundle_id = \"dev.pulsar-edit.pulsar\"\nrole = \"editor\"\n"

    private func started() async throws -> Mac {
        let mac = try Mac()
        try mac.writeConfig(Self.sample)
        await mac.model.refresh()
        return mac
    }

    @Test func eachPageOfOneThingIsNamedWithThePageItsBackButtonReturnsTo() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        let model = mac.model, l10n = mac.model.localizer
        model.select(.agents)
        #expect(model.openDetailPage == nil && model.detailHeader(l10n) == nil, "the section's own page has no back button")

        model.openAgentOptions("claude")
        let agent = try #require(model.agentOptions("claude")?.name)
        #expect(model.openDetailPage == .agent("claude"))
        #expect(model.detailHeader(l10n)?.title == agent && model.detailHeader(l10n)?.parent == l10n.string(.appTabAgents))

        model.openVariant(VariantRef(agent: "claude", id: "use-opus"))
        #expect(model.openDetailPage == .variant(VariantRef(agent: "claude", id: "use-opus")), "a start option's page is in front of its agent's")
        #expect(model.detailHeader(l10n)?.title == "Use Opus" && model.detailHeader(l10n)?.parent == agent)
        model.closeDetail()
        #expect(model.openDetailPage == .agent("claude"), "back from a start option is its agent's page, not the list")
        model.closeDetail()
        #expect(model.openDetailPage == nil)

        model.openPreset("mine")
        #expect(model.openDetailPage == .preset("mine") && model.detailHeader(l10n)?.title == "Mine" && model.detailHeader(l10n)?.parent == l10n.string(.appTabAgents))
        model.closeDetail()
        #expect(model.openDetailPage == nil && model.presetDetail == nil)

        model.select(.menu)
        await model.customizeTemplates()
        model.openTemplate("txt")
        #expect(model.openDetailPage == .template("txt") && model.detailHeader(l10n)?.parent == l10n.string(.groupNewFile))
        model.closeDetail()
        #expect(model.templateDetail == nil && model.openDetailPage == .menu(.newFile), "back from a template is New File, not the menu")
        #expect(model.detailHeader(l10n)?.title == l10n.string(.groupNewFile) && model.detailHeader(l10n)?.parent == l10n.string(.appMenuTitle))

        model.openMenuPage(nil)
        model.openApp("pulsar")
        #expect(model.openDetailPage == .app("pulsar") && model.detailHeader(l10n)?.title == "Pulsar" && model.detailHeader(l10n)?.parent == l10n.string(.groupOpenWith))
        model.closeDetail()
        #expect(model.appDetail == nil && model.openDetailPage == .menu(.openWith))
        model.closeDetail()
        #expect(model.openDetailPage == nil)
    }

    @Test func aClickOnTheSectionThatIsOpenGoesBackToItsList() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.menu)
        for page in MenuSubpage.allCases {
            mac.model.openMenuPage(page)
            #expect(mac.model.openDetailPage == .menu(page))
            mac.model.select(.menu)
            #expect(mac.model.openDetailPage == nil && mac.model.selectedTab == .menu)
        }
        mac.model.openApp("pulsar")
        mac.model.select(.overview)
        mac.model.select(.menu)
        #expect(mac.model.openDetailPage == nil, "a section that is come back to starts at its list")
    }

    @Test func aPageOfAThingThatIsNotThereIsNoPage() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.model.openAgentOptions("nobody")
        #expect(mac.model.openDetailPage == nil && mac.model.detailHeader(mac.model.localizer) == nil, "the header names no page that the section does not show")
        mac.model.openVariant(VariantRef(agent: "claude", id: "gone"))
        #expect(mac.model.openDetailPage == nil)
    }

    @Test func theWindowsButtonsStandOverTheHeaderWhenTheWindowRunsTheOtherWayFromTheMac() {
        #expect(!SetupModel.windowButtonsOverHeader(titlebarRightToLeft: false, windowRightToLeft: false))
        #expect(!SetupModel.windowButtonsOverHeader(titlebarRightToLeft: true, windowRightToLeft: true), "Arabic on an Arabic Mac: the buttons are over the sidebar")
        #expect(SetupModel.windowButtonsOverHeader(titlebarRightToLeft: false, windowRightToLeft: true), "Arabic on an English Mac")
        #expect(SetupModel.windowButtonsOverHeader(titlebarRightToLeft: true, windowRightToLeft: false), "English on a Hebrew Mac")
    }

    @Test func theHeaderAndThePageStandInTheMiddleOfAWideWindowByOneInset() {
        #expect(SetupModel.pageInset(columnWidth: 628, widestPage: 780) == 0, "a window of its default width: the page fills the space")
        #expect(SetupModel.pageInset(columnWidth: 1168, widestPage: 780) == 194, "a window 1400 points wide")
        // The scroll view's own width is not what places the page: with a scroll bar of 17 points it would be 8.5 points off the header.
        #expect(SetupModel.pageInset(columnWidth: 1168 - 17, widestPage: 780) != SetupModel.pageInset(columnWidth: 1168, widestPage: 780))
    }

    @Test func theHeaderLeavesTheWindowsButtonsRoomOnlyWhereTheyStandOverIt() {
        #expect(SetupModel.headerRoomForWindowButtons(over: false, columnWidth: 568, widestHeader: 780) == 0)
        #expect(SetupModel.headerRoomForWindowButtons(over: true, columnWidth: 568, widestHeader: 780) == 56, "the narrowest window")
        #expect(SetupModel.headerRoomForWindowButtons(over: true, columnWidth: 628, widestHeader: 780) == 56, "a window of its default width")
        #expect(SetupModel.headerRoomForWindowButtons(over: true, columnWidth: 800, widestHeader: 780) == 46, "the header begins to move away from the edge")
        #expect(SetupModel.headerRoomForWindowButtons(over: true, columnWidth: 1168, widestHeader: 780) == 0, "a wide window: the header is far from the buttons")
    }
}
