import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: an agent's start options")
@MainActor
struct SetupModelVariantTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"

    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }
    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    private func started(_ config: String = SetupModelVariantTests.sample, local: String? = nil) async throws -> Mac {
        let mac = try Mac()
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    private func arguments(_ mac: Mac, _ id: String = "use-opus") -> [String]? { mac.model.variant("claude", id)?.arguments.items }

    @Test func aStartOptionIsMadeEditedAndTakenOut() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(mac.model.agentOptions("claude")?.variants.isEmpty == true && mac.model.agentOptions("claude")?.fixedVariants.map(\.id) == ["continue", "resume"])
        #expect(await mac.model.createVariant(agent: "claude", title: "Use Opus") != nil)
        #expect(text(mac).contains("[[agent.claude.variant]]\nid = \"use-opus\"\ntitle = \"Use Opus\"\n"), "\(text(mac))")
        let owner = ArgumentListOwner.variant(agent: "claude", id: "use-opus")
        let first = await mac.model.addArgument(owner, "--model"), second = await mac.model.addArgument(owner, "opus"), third = await mac.model.addArgument(owner, "--verbose")
        #expect(first && second && third)
        #expect(arguments(mac) == ["--model", "opus", "--verbose"] && text(mac).contains("arguments = [\"--model\", \"opus\", \"--verbose\"]"), "\(text(mac))")
        #expect(await mac.model.setArgument(owner, at: 2, from: "opus", to: "sonnet"))
        #expect(await mac.model.moveArgument(owner, 3, by: -1))
        #expect(arguments(mac) == ["--model", "--verbose", "sonnet"])
        #expect(await mac.model.removeArgument(owner, at: 2))
        #expect(arguments(mac) == ["--model", "sonnet"])
        #expect(await mac.model.setVariantTitle("claude", "use-opus", "Use Sonnet"))
        #expect(mac.model.variant("claude", "use-opus")?.title == "Use Sonnet")
        await mac.model.undoEdit()
        #expect(mac.model.variant("claude", "use-opus")?.title == "Use Opus", "one Undo takes back the last change")
        mac.model.openVariant(VariantRef(agent: "claude", id: "use-opus"))
        await mac.model.removeVariant("claude", "use-opus")
        #expect(mac.model.variant("claude", "use-opus") == nil && mac.model.variantDetail == nil && !text(mac).contains("use-opus"), "its page closes with it")
    }

    @Test func aStartOptionInThisMacsFileIsChangedInThatFile() async throws {
        let shared = Self.sample + "\n[[agent.claude.variant]]\nid = \"a\"\ntitle = \"A\"\narguments = [\"--a\"]\n"
        let mac = try await started(shared, local: "[[agent.claude.variant]]\nid = \"b\"\ntitle = \"B\"\narguments = [\"--b\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.variant("claude", "a")?.entry == EntryLocation(target: .shared, position: 1) && mac.model.variant("claude", "b")?.entry == EntryLocation(target: .local, position: 1), "place 1 of each file is another start option")
        #expect(await mac.model.addArgument(.variant(agent: "claude", id: "b"), "--more"))
        #expect(localText(mac).contains("arguments = [\"--b\", \"--more\"]") && text(mac) == shared)
        #expect(await mac.model.setVariantTitle("claude", "a", "Aye"))
        #expect(text(mac).contains("title = \"Aye\"") && localText(mac).contains("title = \"B\""))
        await mac.model.undoEdit()
        #expect(text(mac) == shared && localText(mac).contains("--more"), "Undo goes to the file the change was made in")
    }

    @Test func aStartOptionThatMovedUnderTheEditIsNotChangedInPlaceOfAnother() async throws {
        let shared = Self.sample + "\n[[agent.claude.variant]]\nid = \"mine\"\ntitle = \"Mine\"\narguments = [\"--x\"]\n"
        let mac = try await started(shared); defer { mac.cleanUp() }
        _ = try service(mac).apply(.addEntry(to: "agent.claude.variant", fields: [ConfigField("id", .string("first")), ConfigField("title", .string("First"))], at: 1), actor: .cli)
        var before = text(mac)
        #expect(await mac.model.setVariantTitle("claude", "mine", "Changed") == false)
        #expect(text(mac) == before && mac.model.notice == .listChanged, "refused, and the window says the list changed")
        #expect(mac.model.variant("claude", "mine")?.entry.position == 2, "and it reads again")
        // The same for a change of its arguments, which is worked out from the place too.
        _ = try service(mac).apply(.addEntry(to: "agent.claude.variant", fields: [ConfigField("id", .string("second")), ConfigField("title", .string("Second"))], at: 1), actor: .cli)
        before = text(mac)
        #expect(await mac.model.addArgument(.variant(agent: "claude", id: "mine"), "--y") == false)
        #expect(text(mac) == before && mac.model.variant("claude", "mine")?.entry.position == 3)
    }

    @Test func aNewStartOptionTakesNoIdThatAFileHasEvenWhenTheWindowDoesNotShowItYet() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        try (Self.sample + "\n[[agent.claude.variant]]\nid = \"use-opus\"\ntitle = \"Theirs\"\n").write(to: mac.paths.configFile, atomically: true, encoding: .utf8)
        #expect(mac.model.variant("claude", "use-opus") == nil)
        #expect(await mac.model.createVariant(agent: "claude", title: "Use Opus") != nil)
        #expect(text(mac).contains("id = \"use-opus-2\"") && text(mac).contains("title = \"Theirs\""), "\(text(mac))")
    }

    @Test func aStartOptionOfAnAgentOfOnesOwnIsWrittenInTheFileThatMadeTheAgent() async throws {
        let mine = "[general]\nagents = [\"claude\", \"mine\"]\n\n[agent.mine]\nname = \"Mine\"\ncommand = \"mine\"\n"
        let mac = try await started(Self.sample, local: mine); defer { mac.cleanUp() }
        #expect(mac.model.agentOptions("mine") != nil)
        #expect(await mac.model.createVariant(agent: "mine", title: "Fast") != nil)
        #expect(localText(mac).contains("[[agent.mine.variant]]\nid = \"fast\"") && !text(mac).contains("agent.mine"), "the entry goes where the agent is defined, so that the shared file alone still reads")
    }

    @Test func aTitleOrAnArgumentTheConfigRefusesIsNotWrittenAndWhatWasTypedIsKept() async throws {
        let mac = try await started(Self.sample + "\n[[agent.claude.variant]]\nid = \"a\"\ntitle = \"A\"\narguments = [\"--a\"]\n"); defer { mac.cleanUp() }
        let before = text(mac)
        let owner = ArgumentListOwner.variant(agent: "claude", id: "a")
        #expect(await mac.model.setVariantTitle("claude", "a", "two\nlines") == false)
        #expect(await mac.model.addArgument(owner, "line\nbreak") == false)
        #expect(await mac.model.setArgument(owner, at: 1, from: "--a", to: "bad\\slash") == false)
        #expect(text(mac) == before && mac.model.editRefusal != nil)
        #expect(await mac.model.createVariant(agent: "claude", title: "bad\u{202E}title") == nil && text(mac) == before)
    }

    @Test func thePromptArgumentOfAnAgentIsSetThroughTheModel() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.setAgentPromptArgument("claude", "-i"))
        #expect(text(mac).contains("[agent.claude]\nprompt_arg = \"-i\"") && mac.model.agentOptions("claude")?.promptArgument == "-i", "\(text(mac))")
        #expect(await mac.model.setAgentPromptArgument("claude", "not a flag") == false && mac.model.editRefusal != nil, "the config says which words are not one")
        #expect(await mac.model.setAgentPromptArgument("claude", "positional"), "the built-in way is the setting taken out")
        #expect(mac.model.agentOptions("claude")?.promptArgument == nil && !text(mac).contains("prompt_arg"))
    }

    @Test func aStartOptionsPageIsClosedWhenSomethingElseTakesItOutAndTheWindowReadsAgain() async throws {
        let mac = try await started(Self.sample + "\n[[agent.claude.variant]]\nid = \"a\"\ntitle = \"A\"\n"); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.model.openAgentOptions("claude")
        mac.model.openVariant(VariantRef(agent: "claude", id: "a"))
        #expect(mac.model.variantDetail == VariantRef(agent: "claude", id: "a"))
        _ = try service(mac).apply(.removeEntry(at: 1, from: "agent.claude.variant"), actor: .cli)
        await mac.model.refresh()
        #expect(mac.model.variant("claude", "a") == nil && mac.model.variantDetail == nil)
    }

    @Test func aStartOptionsPageIsLeftWhenItsAgentsPageOrTheSectionIsLeft() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.model.openAgentOptions("claude")
        mac.model.openVariant(VariantRef(agent: "claude", id: "continue"))
        #expect(mac.model.variantDetail == VariantRef(agent: "claude", id: "continue"))
        mac.model.openAgentOptions(nil)
        #expect(mac.model.variantDetail == nil)
        mac.model.openVariant(VariantRef(agent: "claude", id: "x"))
        mac.model.select(.overview)
        #expect(mac.model.variantDetail == nil)
    }
}
