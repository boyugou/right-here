import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the forms of Copy Path and the Quick Actions")
@MainActor
struct SetupModelListTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }

    private func started(_ config: String = SetupModelListTests.sample, local: String? = nil) async throws -> Mac {
        let mac = try Mac()
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    @Test func theFormsOfCopyPathAreAddedMovedAndTakenOutAndTheFirstChangeWritesTheDefaultList() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(mac.model.copyPath?.offered.map(\.style) == Config.defaultCopyPathStyles && mac.model.copyPath?.list.usesDefaults == true)
        #expect(await mac.model.addChoice(.copyPath, "parent"))
        #expect(text(mac).contains("[copy_path]\nstyles = ["), "\(text(mac))")
        #expect(ConfigParser.parse(text(mac)).config.copyPathStyles == Config.defaultCopyPathStyles + [.parent], "the whole default list was written, and the form after it")
        #expect(mac.model.copyPath?.offered.last?.style == .parent && mac.model.copyPath?.list.usesDefaults == false)
        #expect(await mac.model.moveChoices(.copyPath, from: IndexSet(integer: 6), to: 0))
        #expect(mac.model.copyPath?.offered.first?.style == .parent)
        #expect(await mac.model.removeChoice(.copyPath, at: 2))
        #expect(mac.model.copyPath?.offered.map(\.style) == [.parent, .tilde, .gitRelative, .name, .shellEscaped, .aiMention])
        #expect(mac.model.configEdit?.key == "copy_path.styles" && mac.model.configEdit?.tab == .menu)
        await mac.model.undoEdit()
        #expect(mac.model.copyPath?.offered.first?.style == .parent && mac.model.copyPath?.offered.count == 7, "one Undo takes back the last change")
    }

    @Test func theTitleOfCopyPathIsSetAndTheEmptyOneTakesItOut() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.setCopyPathTitle("Paths"))
        #expect(text(mac).contains("[copy_path]\ntitle = \"Paths\"") && mac.model.copyPath?.title == "Paths")
        #expect(await mac.model.setCopyPathTitle("two\nlines") == false && mac.model.editRefusal?.key == "copy_path.title", "the config refuses a title that is not a plain name, and says so under this editor")
        #expect(await mac.model.setCopyPathTitle(""))
        #expect(mac.model.copyPath?.title == nil && !text(mac).contains("title ="))
    }

    @Test func theQuickActionsAreAddedAndTakenOutInTheFileThatDecidesThem() async throws {
        let mac = try await started(local: "[services]\nitems = [\"open.terminal\", \"agent.claude\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.quickActions?.rows.map(\.id) == ["open.terminal", "agent.claude"] && mac.model.quickActions?.list.usesDefaults == false)
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        #expect(localText(mac).contains("items = [\"open.terminal\", \"agent.claude\", \"copy-path.name\"]") && text(mac) == Self.sample, "this Mac's own file writes the list, so the change goes there: \(localText(mac))")
        #expect(await mac.model.moveChoice(.quickActions, 3, by: -1) && mac.model.quickActions?.rows.map(\.id) == ["open.terminal", "copy-path.name", "agent.claude"])
        #expect(await mac.model.moveChoice(.quickActions, 1, by: 1) && mac.model.quickActions?.rows.map(\.id) == ["copy-path.name", "open.terminal", "agent.claude"])
        #expect(await mac.model.moveChoice(.quickActions, 1, by: -1) == false, "the first one cannot go up")
        #expect(await mac.model.removeChoice(.quickActions, at: 1))
        #expect(mac.model.quickActions?.rows.map(\.id) == ["open.terminal", "agent.claude"])
        await mac.model.undoEdit()
        #expect(mac.model.quickActions?.rows.map(\.id) == ["copy-path.name", "open.terminal", "agent.claude"])
    }

    @Test func theFirstChangeOfTheQuickActionsGoesToThisMacsFileWhenItsDefaultIsNotTheOthersAndOtherwiseToTheSharedOne() async throws {
        let shared = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\", \"codex\"]\n"
        let mac = try await started(shared, local: "disabled = [\"claude\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.quickActions?.rows.map(\.id).contains("agent.claude") == false && mac.model.quickActions?.list.firstChangeTarget == .local)
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        #expect(text(mac) == shared, "the shared file, which the other Macs read, did not take this Mac's list")
        #expect(localText(mac).contains("services") && localText(mac).contains("copy-path.name") && !localText(mac).contains("agent.claude"), Comment(rawValue: localText(mac)))
        #expect(ConfigStore.sharedConfig(paths: mac.paths).serviceItems == nil, "the others keep the default, with Claude Code in it")
        // With nothing turned off the two are the same, and the first change goes where the setting is decided.
        let plain = try await started(shared); defer { plain.cleanUp() }
        #expect(plain.model.quickActions?.list.firstChangeTarget == nil)
        #expect(await plain.model.addChoice(.quickActions, "copy-path.name") && text(plain).contains("copy-path.name") && !FileManager.default.fileExists(atPath: plain.paths.localConfigFile.path))
    }

    @Test func theAddQuickActionMenuDoesNotOfferAnAgentThisMacTurnsOff() async throws {
        let mac = try await started("[general]\nterminal = \"ghostty\"\nagents = [\"claude\", \"codex\"]\n", local: "disabled = [\"claude\"]\n"); defer { mac.cleanUp() }
        let offered = mac.model.quickActions?.choices.map(\.id) ?? []
        #expect(!offered.isEmpty && !offered.contains { $0.hasPrefix("agent.claude") }, Comment(rawValue: "\(offered)"))
        let plain = try await started("[general]\nterminal = \"ghostty\"\nagents = [\"claude\", \"codex\"]\n\n[services]\nitems = [\"open.terminal\"]\n"); defer { plain.cleanUp() }
        #expect(plain.model.quickActions?.choices.map(\.id).contains("agent.claude") == true, "an agent that is not turned off is offered")
        #expect(mac.model.quickActions?.list.isExact == true)
    }

    @Test func theQuickActionsFollowAChangeMadeInTheWindowAtOnce() async throws {
        // They were left as the last Install or Repair made them, and the check said they differ until the person pressed it again: an agent put in the menu had no Quick Action.
        // English to start with, so that German renames them on a Mac of any language.
        let mac = try await started("[general]\nlanguage = \"en\"\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"); defer { mac.cleanUp() }
        await mac.model.repair()
        let installer = Installer(home: mac.home)
        let before = installer.installedServices().count
        #expect(mac.model.check(.services)?.status == .ok, "what Install or Repair made is what the config asks for")
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        #expect(mac.model.check(.services)?.status == .ok, "the window wrote them again: \(mac.model.check(.services)?.detail?.english() ?? "")")
        #expect(installer.installedServices().count == before + 1)
        let english = Set(installer.installedServices().map(\.lastPathComponent))
        await mac.model.setLanguage("de")
        #expect(mac.model.check(.services)?.status == .ok, "their names follow the language")
        #expect(Set(installer.installedServices().map(\.lastPathComponent)) != english, "they are named in German now")
    }

    @Test func whereThereAreNoQuickActionsYetAChangeMakesNone() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        #expect(Installer(home: mac.home).installedServices().isEmpty, "setting up is the person's to start")
    }

    @Test func anActionListedTwiceIsOneRowWithOneId() async throws {
        let mac = try await started(local: "[services]\nitems = [\"open.terminal\", \"agent.claude\", \"open.terminal\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.quickActions?.rows.map(\.id) == ["open.terminal", "agent.claude"])
    }

    @Test func aListThatChangedUnderTheEditIsNotChangedInPlaceOfAnother() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        _ = try ConfigService(paths: mac.paths, environment: [:]).apply(.set("copy_path.styles", .strings(["name"])), actor: .cli)
        let before = text(mac)
        #expect(await mac.model.removeChoice(.copyPath, at: 1) == false, "the window showed the default list, and the file writes another one now")
        #expect(text(mac) == before && mac.model.notice == .listChanged)
        #expect(mac.model.copyPath?.offered.map(\.style) == [.name], "and it reads again")
    }

    @Test func anIdThatTheConfigDoesNotReadAsAnActionIsNotAnEditableList() async throws {
        let mac = try await started(Self.sample + "\n[services]\nitems = [\"open.terminal\", \"nonsense\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.quickActions?.list.isExact == false)
        let before = text(mac)
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name") == true && text(mac) == before, "nothing is changed by place: the page says the list can only be changed as text")
    }
}
