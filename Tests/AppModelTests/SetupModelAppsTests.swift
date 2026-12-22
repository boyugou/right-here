import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the apps the config adds")
@MainActor
struct SetupModelAppsTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
    private static let withApps = sample + "\n[[app]]\nid = \"pulsar\"\nname = \"Pulsar\"\nbundle_id = \"dev.pulsar-edit.pulsar\"\nrole = \"editor\"\n"
        + "\n[[app]]\nid = \"tabby\"\nname = \"Tabby\"\nbundle_id = \"org.tabby\"\nrole = \"terminal\"\nopen_args = [\"/usr/bin/open\", \"-a\", \"{app}\", \"{dir}\"]\n"
    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }

    private func started(_ config: String = SetupModelAppsTests.sample, local: String? = nil, patience: Duration? = nil) async throws -> Mac {
        let mac = try Mac(patience: patience)
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    /// A folder that is an application as far as its `Info.plist` goes.
    private func application(_ name: String, bundleID: String?, in mac: Mac) throws -> URL {
        let app = mac.home.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleName": name]
        if let bundleID { info["CFBundleIdentifier"] = bundleID }
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }

    @Test func anAppIsAddedChangedAndTakenOutAndEachChangeCanBeUndone() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(mac.model.apps?.rows.isEmpty == true)
        let id = await mac.model.createApp(name: "Pulsar", bundleID: "dev.pulsar-edit.pulsar", role: .editor)
        #expect(id == "pulsar")
        #expect(text(mac).contains("[[app]]\nid = \"pulsar\"\nname = \"Pulsar\"\nbundle_id = \"dev.pulsar-edit.pulsar\"\nrole = \"editor\"\n"), "\(text(mac))")
        #expect(mac.model.app("pulsar")?.role == .editor && mac.model.app("pulsar")?.entry == EntryLocation(target: .shared, position: 1))
        #expect(mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key == "app.pulsar")
        #expect(await mac.model.setAppName("pulsar", "Pulsar Edit"))
        #expect(mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key == "app.pulsar", "the note of a change is said in the Finder menu section, where the page of an app is")
        #expect(await mac.model.setAppRole("pulsar", .general))
        #expect(mac.model.app("pulsar")?.name == "Pulsar Edit" && mac.model.app("pulsar")?.role == .general)
        await mac.model.undoEdit()
        #expect(mac.model.app("pulsar")?.role == .editor, "Undo takes the role back")
        await mac.model.removeApp("pulsar")
        #expect(mac.model.apps?.rows.isEmpty == true && !text(mac).contains("[[app]]"))
        #expect(mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key == "app.pulsar")
        await mac.model.undoEdit()
        #expect(mac.model.app("pulsar")?.name == "Pulsar Edit")
    }

    @Test func aTerminalThatTheConfigStartsThroughTemplatesKeepsItsRoleAndItsTemplates() async throws {
        let mac = try await started(Self.withApps); defer { mac.cleanUp() }
        #expect(mac.model.app("tabby")?.usesTemplates == true)
        let before = text(mac)
        #expect(await mac.model.setAppRole("tabby", .editor) == true && text(mac) == before, "nothing to change is made, and nothing is written")
        #expect(await mac.model.setAppName("tabby", "Tabby 2"))
        #expect(text(mac).contains("open_args = [\"/usr/bin/open\", \"-a\", \"{app}\", \"{dir}\"]") && text(mac).contains("name = \"Tabby 2\""))
    }

    @Test func anAppThatThisMacsFileWritesIsChangedThereAndANewOneGoesToTheSharedFile() async throws {
        let mac = try await started(local: "[[app]]\nid = \"nova\"\nname = \"Nova Editor\"\nbundle_id = \"com.example.NovaEditor\"\nrole = \"editor\"\n"); defer { mac.cleanUp() }
        #expect(mac.model.app("nova")?.entry?.target == .local)
        #expect(await mac.model.setAppName("nova", "Nova 2"))
        #expect(localText(mac).contains("name = \"Nova 2\"") && text(mac) == Self.sample)
        #expect(await mac.model.createApp(name: "Pulsar", bundleID: "dev.pulsar-edit.pulsar", role: .editor) == "pulsar")
        #expect(text(mac).contains("id = \"pulsar\"") && !localText(mac).contains("pulsar"))
        #expect(mac.model.app("nova")?.entry?.target == .local && mac.model.app("pulsar")?.entry?.target == .shared)
    }

    @Test func aNewAppTakesNoIdThatAFileHasEvenWhenTheWindowDoesNotShowItYet() async throws {
        let mac = try await started(local: "disabled = [\"pulsar\"]\n"); defer { mac.cleanUp() }
        #expect(await mac.model.createApp(name: "Pulsar", bundleID: "dev.pulsar-edit.pulsar", role: .editor) == "pulsar-2", "the id that this Mac turns off is in use")
        let zed = await mac.model.createApp(name: "Zed Nightly", bundleID: "dev.zed.Zed-Nightly", role: .editor)
        #expect(zed == "zed-nightly" && mac.model.app("zed-nightly") != nil)
        #expect(await mac.model.createApp(name: "Zed Mine", bundleID: "dev.zed.ZedMine", role: .editor) == "zed-mine")
        // A built-in app is not replaced by accident, and no app passes for it in the menu: its name is taken.
        #expect(await mac.model.createApp(name: "Zed", bundleID: "dev.zed.ZedOther", role: .editor) == nil && mac.model.app("zed-2") == nil)
    }

    @Test func theChosenApplicationIsReadAndOneThatIsThereAlreadyOrHasNoIdentifierIsSaid() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        let pulsar = try application("Pulsar", bundleID: "dev.pulsar-edit.pulsar", in: mac)
        #expect(mac.model.pickedApp(at: pulsar) == AppBundleInfo(bundleID: "dev.pulsar-edit.pulsar", name: "Pulsar") && mac.model.notice == nil)
        let ghostty = try application("Ghostty Copy", bundleID: "com.mitchellh.ghostty", in: mac)
        #expect(mac.model.pickedApp(at: ghostty) == nil && mac.model.notice == .appAlreadyAvailable("Ghostty"), "the app that Right Here offers already is said, and not added twice")
        let bare = try application("Bare", bundleID: nil, in: mac)
        #expect(mac.model.pickedApp(at: bare) == nil && mac.model.notice == .appNotFound("Bare"))
        #expect(mac.model.pickedApp(at: mac.home.appendingPathComponent("Missing.app")) == nil && mac.model.notice == .appNotFound("Missing"))
        _ = await mac.model.createApp(name: "Pulsar", bundleID: "dev.pulsar-edit.pulsar", role: .editor)
        #expect(mac.model.pickedApp(at: pulsar) == nil && mac.model.notice == .appAlreadyAvailable("Pulsar"), "an app that the config added is there already too")
    }

    @Test func theAppsPageClosesWhenTheAppIsTakenOutOrTheSectionIsLeft() async throws {
        let mac = try await started(Self.withApps); defer { mac.cleanUp() }
        mac.model.openApp("pulsar")
        await mac.model.removeApp("pulsar")
        #expect(mac.model.appDetail == nil, "the page of an app that is gone is not left open")
        mac.model.openApp("tabby")
        mac.model.select(.agents)
        #expect(mac.model.appDetail == nil)
        mac.model.select(.overview)
        mac.model.openApp("tabby")
        _ = try service(mac).apply(.removeEntry(at: 1, from: "app"), actor: .cli)
        await mac.model.refresh()
        #expect(mac.model.appDetail == nil && mac.model.apps?.rows.isEmpty == true, "something else took it out, and the window read again")
    }

    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    @Test func aBuiltInAppThatThisMacTurnsOffIsSaidUnderTheAppsAndNeverAddedAgain() async throws {
        let mac = try await started(local: "disabled = [\"terminal\"]\n"); defer { mac.cleanUp() }
        let terminal = try application("Terminal Copy", bundleID: "com.apple.Terminal", in: mac)
        #expect(mac.model.pickedApp(at: terminal) == nil)
        #expect(mac.model.notice == .appTurnedOff("Terminal") && mac.model.editRefusal == EditRefusal(notice: .appTurnedOff("Terminal"), tab: .menu, key: "app"), "said under the apps, where Add App… was pressed")
        let before = text(mac)
        #expect(await mac.model.createApp(name: "Terminal", bundleID: "com.apple.Terminal", role: .editor) == nil && text(mac) == before, "not as an editor, which would hand a terminal files")
        let pulsar = try application("Pulsar", bundleID: "dev.pulsar-edit.pulsar", in: mac)
        #expect(mac.model.pickedApp(at: pulsar) != nil && mac.model.editRefusal == nil, "the next choice that can be added takes the note away")
    }

    @Test func aWindowThatHasNotReadAgainDoesNotAddTheSameAppTwiceOrAnApplicationItCannotUse() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        let pulsar = try application("Pulsar", bundleID: "dev.pulsar-edit.pulsar", in: mac)
        #expect(mac.model.pickedApp(at: pulsar) != nil)
        // Something else adds the same app after the window read the config.
        _ = try service(mac).apply(.addEntry(to: "app", fields: [ConfigField("id", .string("pulsar")), ConfigField("name", .string("Pulsar")), ConfigField("bundle_id", .string("dev.pulsar-edit.pulsar"))], at: nil), actor: .cli)
        let before = text(mac)
        #expect(await mac.model.createApp(name: "Pulsar", bundleID: "dev.pulsar-edit.pulsar", role: .editor) == nil && text(mac) == before)
        #expect(mac.model.editRefusal?.notice == .appAlreadyAvailable("Pulsar") && mac.model.editRefusal?.key == "app", "the files say it is there, though the window has not read them")
        let odd = try application("Odd", bundleID: "com.example.odd app", in: mac)
        #expect(mac.model.pickedApp(at: odd) == nil && mac.model.editRefusal?.notice == .appNotFound("Odd"), "an identifier that the config would refuse is said now, not by a button that does nothing")
    }

    @Test func theRoleOfATerminalThatComesWithRightHereIsNotChangedByTheWindow() async throws {
        let mac = try await started(Self.sample + "\n[[app]]\nid = \"my-iterm\"\nname = \"My iTerm\"\nbundle_id = \"com.googlecode.iterm2\"\nrole = \"terminal\"\n"); defer { mac.cleanUp() }
        #expect(mac.model.app("my-iterm")?.isKnownTerminal == true)
        let before = text(mac)
        #expect(await mac.model.setAppRole("my-iterm", .editor) == true && text(mac) == before, "nothing to change is made: it would hand a terminal files")
    }

    @Test func aNewAppTemplateOrAgentTakesNoIdThatAnotherKindHasBecauseDisabledNamesAllThree() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"notes\"\ntitle = \"Notes\"\nextension = \"md\"\n"); defer { mac.cleanUp() }
        #expect(await mac.model.createApp(name: "Claude", bundleID: "com.anthropic.claudefordesktop", role: .general) == "claude-2", "an agent's id")
        #expect(await mac.model.createApp(name: "Notes", bundleID: "com.example.notes", role: .general) == "notes-2", "a template's id")
        #expect(await mac.model.createTemplate(title: "Zed", fileExtension: "txt") == true)
        #expect(mac.model.template("zed-2") != nil && mac.model.template("zed") == nil, "a template called like a built-in app takes another id")
        #expect(await mac.model.createAgent(name: "Notes", command: "notes") == true && mac.model.agentOptions("notes-3") != nil && mac.model.agentOptions("notes") == nil && mac.model.agentOptions("notes-2") == nil,
                "and an agent called like a template and like the app made above")
    }

    @Test func aDoubleClickOnRemoveAppTakesOutOnlyThisMacsEntry() async throws {
        let entry = "[[app]]\nid = \"pulsar\"\nname = \"Pulsar here\"\nbundle_id = \"dev.pulsar-edit.pulsar\"\nrole = \"editor\"\n"
        let mac = try await started(Self.sample + entry.replacingOccurrences(of: "Pulsar here", with: "Pulsar shared"), local: entry); defer { mac.cleanUp() }
        #expect(mac.model.app("pulsar")?.entry?.target == .local)
        async let first: Void = mac.model.removeApp("pulsar")
        async let second: Void = mac.model.removeApp("pulsar")
        _ = await (first, second)
        #expect(text(mac).contains("Pulsar shared"), "the second click was for this Mac's entry, which is gone: the shared one, which every Mac reads, stays")
        #expect(mac.model.notice == .listChanged)
    }

    @Test func aReadThatBeganBeforeAnEditDoesNotPutTheOldAppsBack() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        try await Task.sleep(for: .milliseconds(5))
        #expect(await mac.model.createApp(name: "Pulsar", bundleID: "dev.pulsar-edit.pulsar", role: .editor) == "pulsar")
        mac.model.openApp("pulsar")
        mac.model.apply(stale)
        #expect(mac.model.app("pulsar") != nil && mac.model.appDetail == "pulsar", "the apps that were read before the edit are not put back, and the page of the new app stays open")
    }

    @Test func aChangeOfAnAppThatCouldNotWaitSaysSoUnderTheOverview() async throws {
        let mac = try await started(Self.withApps, patience: .milliseconds(50)); defer { mac.cleanUp() }
        mac.runner.answerSlowly(.seconds(60))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.isWorking })
        let before = text(mac)
        #expect(await mac.model.setAppName("pulsar", "Other") == false)
        #expect(mac.model.editRefusal?.notice == .busy && mac.model.editRefusal?.tab == .menu && mac.model.editRefusal?.key == "app.pulsar")
        #expect(await mac.model.createApp(name: "New", bundleID: "com.example.New", role: .editor) == nil && mac.model.editRefusal?.key == "app")
        await mac.model.removeApp("pulsar")
        #expect(mac.model.editRefusal?.key == "app.pulsar" && text(mac) == before)
        repair.cancel()
    }

    @Test func anAppCannotBeAddedTwiceOrFromWhatTheConfigWouldRefuse() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.createApp(name: "", bundleID: "com.example.A", role: .editor) == nil)
        #expect(await mac.model.createApp(name: "A", bundleID: "not a bundle id", role: .editor) == nil)
        #expect(await mac.model.createApp(name: "Ghostty", bundleID: "com.mitchellh.ghostty", role: .terminal) == nil)
        #expect(await mac.model.createApp(name: "Line\nbreak", bundleID: "com.example.Break", role: .editor) == nil && mac.model.editRefusal != nil, "the config refuses a name with a line break, and says so")
        #expect(!text(mac).contains("[[app]]"))
    }
}
