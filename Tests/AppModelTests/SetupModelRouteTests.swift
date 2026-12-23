import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: the routes the window takes, and what review 24 found in them")
@MainActor
struct SetupModelRouteTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
    private static let withVariant = sample + "\n[[agent.claude.variant]]\nid = \"a\"\ntitle = \"A\"\narguments = [\"--a\", \"--b\", \"--c\"]\n"
    private static let switchedOn = "[general]\nagents = [\"claude\", \"goose\"]\nbypass_permissions = true\n"
    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }

    private func started(_ config: String = SetupModelRouteTests.sample, local: String? = nil, patience: Duration? = nil) async throws -> Mac {
        let mac = try Mac(patience: patience)
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    // MARK: The lists of arguments, as the window changes them

    @Test func theAgentsOwnArgumentsAreChangedThroughTheListTheWindowShows() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        let owner = ArgumentListOwner.agent("claude")
        #expect(await mac.model.addArgument(owner, "--a"))
        #expect(await mac.model.addArgument(owner, "--b"))
        #expect(mac.model.argumentList(of: owner)?.items == ["--a", "--b"])
        #expect(await mac.model.setArgument(owner, at: 1, from: "--a", to: "--aa"))
        #expect(await mac.model.moveArgument(owner, 1, by: 1))
        #expect(mac.model.agentOptions("claude")?.args == ["--b", "--aa"])
        #expect(await mac.model.moveArguments(owner, from: IndexSet(integer: 1), to: 0))
        #expect(mac.model.agentOptions("claude")?.args == ["--aa", "--b"])
        #expect(await mac.model.removeArgument(owner, at: 1))
        #expect(mac.model.agentOptions("claude")?.args == ["--b"])
    }

    @Test func aFieldOfAStartOptionThatShowedAnotherArgumentChangesNothing() async throws {
        let mac = try await started(Self.withVariant); defer { mac.cleanUp() }
        let owner = ArgumentListOwner.variant(agent: "claude", id: "a")
        #expect(await mac.model.removeArgument(owner, at: 1))
        let before = text(mac)
        _ = await mac.model.setArgument(owner, at: 2, from: "--b", to: "--bee")
        #expect(text(mac) == before && mac.model.variant("claude", "a")?.arguments.items == ["--b", "--c"], "`--c` was not typed over")
    }

    @Test func anArgumentOfAStartOptionMovesDownAndNotPastAnEnd() async throws {
        let mac = try await started(Self.withVariant); defer { mac.cleanUp() }
        let owner = ArgumentListOwner.variant(agent: "claude", id: "a")
        #expect(await mac.model.moveArgument(owner, 1, by: 1))
        #expect(mac.model.variant("claude", "a")?.arguments.items == ["--b", "--a", "--c"])
        #expect(await mac.model.moveArgument(owner, 3, by: 1) == false)
        #expect(await mac.model.moveArgument(owner, 1, by: -1) == false)
        #expect(mac.model.variant("claude", "a")?.arguments.items == ["--b", "--a", "--c"])
    }

    @Test func aSecondClickOnTheSameMinusOfAStartOptionTakesOutOneArgumentAndOneMoveIsOneMove() async throws {
        let mac = try await started(Self.withVariant); defer { mac.cleanUp() }
        let owner = ArgumentListOwner.variant(agent: "claude", id: "a")
        async let first = mac.model.removeArgument(owner, at: 1)
        async let second = mac.model.removeArgument(owner, at: 1)
        _ = await (first, second)
        #expect(mac.model.variant("claude", "a")?.arguments.items == ["--b", "--c"], "the second click was meant for the argument that was at that place when it was made")
        async let down = mac.model.moveArgument(owner, 1, by: 1)
        async let again = mac.model.moveArgument(owner, 1, by: 1)
        _ = await (down, again)
        #expect(mac.model.variant("claude", "a")?.arguments.items == ["--c", "--b"], "one move, not two")
    }

    @Test func anUndoIsRefusedWhenSomethingElseChangedTheSettingAndChangedItBack() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"); defer { mac.cleanUp() }
        #expect(await mac.model.setPresetTitle("mine", "First"))
        let service = ConfigService(paths: mac.paths, environment: [:])
        _ = try service.apply(.set("preset.1.title", .string("Second")), actor: .cli)
        _ = try service.apply(.set("preset.1.title", .string("First")), actor: .cli)
        let before = text(mac)
        await mac.model.undoEdit()
        #expect(text(mac) == before && mac.model.notice == .undoRefused, "the file reads as the window left it, but the newest change is somebody else's and replaced other text")
    }

    @Test func aDoubleClickOnARemoveButtonTakesOutOnlyTheEntryThePageShowedWhenBothFilesWriteTheId() async throws {
        let preset = "[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"
        let template = "[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\n"
        let variant = "[[agent.claude.variant]]\nid = \"a\"\ntitle = \"A\"\narguments = [\"--a\"]\n"
        let mac = try await started(Self.sample + "\n" + preset.replacingOccurrences(of: "Mine", with: "Shared") + "\n" + template.replacingOccurrences(of: "\"T\"", with: "\"Shared\"") + "\n" + variant.replacingOccurrences(of: "\"A\"", with: "\"Shared\""),
                                    local: preset + "\n" + template + "\n" + variant, patience: .seconds(30)); defer { mac.cleanUp() }
        #expect(mac.model.preset("mine")?.entry?.target == .local && mac.model.template("t")?.entry?.target == .local && mac.model.variant("claude", "a")?.entry.target == .local)
        async let p1: Void = mac.model.removePreset("mine"); async let p2: Void = mac.model.removePreset("mine")
        async let t1: Void = mac.model.removeTemplate("t"); async let t2: Void = mac.model.removeTemplate("t")
        async let v1: Void = mac.model.removeVariant("claude", "a"); async let v2: Void = mac.model.removeVariant("claude", "a")
        _ = await (p1, p2, t1, t2, v1, v2)
        let shared = text(mac)
        #expect(shared.contains("title = \"Shared\"\nprompt") && shared.contains("id = \"t\"") && shared.contains("id = \"a\""), "the entries that every Mac reads are all still there: \(shared)")
    }

    // MARK: A change that cannot wait says so, under its own editor

    @Test func everyChangeThatCouldNotWaitSaysSoUnderItsOwnEditor() async throws {
        let config = Self.withVariant + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n\n[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\n"
            + "\n[agent.own]\ncommand = \"own\"\n"
        let mac = try await started(config.replacingOccurrences(of: "agents = [\"claude\"]", with: "agents = [\"claude\", \"own\"]"), patience: .milliseconds(50)); defer { mac.cleanUp() }
        mac.runner.answerSlowly(.seconds(60))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.isWorking })
        func said(_ tab: SetupTab, _ key: String) -> Bool {
            mac.model.editRefusal?.notice == .busy && mac.model.editRefusal?.tab == tab && mac.model.editRefusal?.key == key && mac.model.notice == .busy
        }
        let before = text(mac)
        _ = await mac.model.setVariantTitle("claude", "a", "Aye")
        #expect(said(.agents, "agent.claude.variant.a"), "a start option's title")
        _ = await mac.model.createVariant(agent: "claude", title: "New")
        #expect(said(.agents, "agent.claude.variant"), "a new start option")
        _ = await mac.model.setTemplateTitle("t", "Tee")
        #expect(said(.menu, "new_file.template.t"), "a template's title")
        _ = await mac.model.createPreset(title: "New", prompt: "Look at {files}.")
        #expect(said(.agents, "preset"), "a new preset")
        await mac.model.removePreset("mine")
        #expect(said(.agents, "preset.mine"), "taking a preset out")
        _ = await mac.model.createAgent(name: "Another", command: "another")
        #expect(said(.agents, GeneralSettingsState.agentsKey), "a new agent")
        await mac.model.removeAgent("own")
        #expect(said(.agents, "agent.own.command"), "taking an agent out")
        #expect(text(mac) == before, "nothing was written")
        repair.cancel()
    }

    @Test func aChangeThatIsCalledOffWhileItWaitsIsNotSaidToBeBusyAndDoesNotSpinForTheRest() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\n"); defer { mac.cleanUp() }
        mac.runner.answerSlowly(.seconds(60))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.isWorking })
        let typing = Task { await mac.model.setTemplateContents("t", "x", announcing: false) }
        try await Task.sleep(for: .milliseconds(100))
        typing.cancel()
        let started = ContinuousClock.now
        let done = await typing.value
        // The window's patience in a test is 30 seconds: stopping within 25 tells calling off from waiting out the rest, on a machine that runs every suite at once.
        #expect(done == false && ContinuousClock.now - started < .seconds(25), "it stopped waiting when it was called off")
        #expect(mac.model.editRefusal == nil && mac.model.notice != .busy, "the window was not too busy: the typing went on")
        repair.cancel()
    }

    @Test func aRefusalGoesWithTheNextChangeThatIsMade() async throws {
        let mac = try await started(Self.sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n"); defer { mac.cleanUp() }
        #expect(await mac.model.setPresetPrompt("mine", "line\nbreak {files}") == false && mac.model.editRefusal != nil)
        #expect(await mac.model.setPresetTitle("mine", "Mine now"))
        #expect(mac.model.editRefusal == nil && mac.model.configEdit != nil)
    }

    @Test func aChangeThatChangedNothingMakesNoNote() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        let done = await mac.model.edit([.set("general.terminal", .string("ghostty"))], deciding: "general.terminal", saying: .appEditSaved, on: .overview)
        #expect(done && mac.model.configEdit == nil, "a note of a change that was not made would undo somebody else's")
    }

    @Test func removingAStartOptionWhileItsTitleIsWrittenIsNotDropped() async throws {
        let mac = try await started(Self.withVariant); defer { mac.cleanUp() }
        async let title = mac.model.setVariantTitle("claude", "a", "Aye")
        async let removal: Void = mac.model.removeVariant("claude", "a")
        _ = await (title, removal)
        #expect(mac.model.variant("claude", "a") == nil && !text(mac).contains("id = \"a\""), "\(text(mac))")
    }

    // MARK: Where a start option that was made is, and what says so

    @Test func theStartOptionThatWasMadeIsTheOneTheFormOpens() async throws {
        let mac = try await started(local: "[[agent.claude.variant]]\nid = \"b\"\ntitle = \"B\"\n"); defer { mac.cleanUp() }
        let made = await mac.model.createVariant(agent: "claude", title: "Use Opus")
        #expect(made == "use-opus")
        #expect(mac.model.agentOptions("claude")?.variants.last?.id == "b", "this Mac's own start option comes after the shared one that was made, so the last of the list is not the one made")
        #expect(made.flatMap { mac.model.variant("claude", $0) }?.title == "Use Opus")
    }

    @Test func theNotesOfStartOptionsAreSaidOnThePagesOfTheAgent() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.createVariant(agent: "claude", title: "Use Opus") != nil)
        #expect(mac.model.configEdit?.tab == .agents && mac.model.configEdit?.key.hasPrefix("agent.claude.") == true)
        #expect(await mac.model.setVariantTitle("claude", "use-opus", "Opus"))
        #expect(mac.model.configEdit?.tab == .agents && mac.model.configEdit?.key.hasPrefix("agent.claude.") == true)
    }

    @Test func aReadThatBeganBeforeAnEditDoesNotPutTheOldStartOptionsBack() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.agents)
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        try await Task.sleep(for: .milliseconds(5))
        #expect(await mac.model.createVariant(agent: "claude", title: "Use Opus") != nil)
        mac.model.openAgentOptions("claude")
        mac.model.openVariant(VariantRef(agent: "claude", id: "use-opus"))
        mac.model.apply(stale)
        #expect(mac.model.variant("claude", "use-opus") != nil && mac.model.variantDetail == VariantRef(agent: "claude", id: "use-opus"))
    }

    // MARK: A block of text that rests, and a change that the person said no to

    @Test func aBlockThatRestsIsWrittenWithoutBeingAnnouncedAndTheChangeThatEndsItIs() async throws {
        let mac = try await started(Self.sample + "\n[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\n"); defer { mac.cleanUp() }
        #expect(await mac.model.setTemplateContents("t", "one", announcing: false))
        #expect(mac.model.template("t")?.contents == "one" && mac.model.configEdit != nil, "it is written, and the note that offers Undo is there")
        #expect(mac.model.lastAnnouncement == nil, "the person is still typing: VoiceOver is not interrupted")
        #expect(await mac.model.setTemplateContents("t", "two"))
        #expect(mac.model.lastAnnouncement != nil, "the change that ends the typing is told")
        #expect(await mac.model.setTemplateTitle("t", "Tee"))
        #expect(mac.model.lastAnnouncement == Localizer.system.render(.appAgentEdited("T")), "any other change is announced")
    }

    @Test func theAnswerToAHeldChangeIsTold_ANoAndAYesThatWasMade_AndTheAlertClosingIsNeitherOfThem() async throws {
        let mac = try await started(Self.switchedOn); defer { mac.cleanUp() }
        let before = text(mac)
        #expect(await mac.model.setAgentBypassArgument("goose", "--yolo") == false && mac.model.pendingLoosening != nil)
        let token = mac.model.fieldAnswerToken
        mac.model.cancelLoosening()
        #expect(mac.model.pendingLoosening == nil && mac.model.fieldAnswerToken == token, "the alert closing is not the person's no")
        #expect(await mac.model.setAgentBypassArgument("goose", "--yolo") == false && mac.model.pendingLoosening != nil)
        mac.model.declineLoosening()
        #expect(mac.model.pendingLoosening == nil && mac.model.fieldAnswerToken == token + 1 && text(mac) == before, "a no is told")
        #expect(await mac.model.setAgentBypassArgument("goose", "--yolo") == false && mac.model.pendingLoosening != nil)
        await mac.model.confirmLoosening()
        #expect(mac.model.fieldAnswerToken == token + 2, "a yes that was made is told, so that the field that raised it does not make the change again")
        #expect(text(mac).contains("--yolo"))
    }
}
