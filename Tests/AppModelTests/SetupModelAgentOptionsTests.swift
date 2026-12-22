import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: one agent's own options")
@MainActor
struct SetupModelAgentOptionsTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"

    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    private func started(_ config: String = SetupModelAgentOptionsTests.sample) async throws -> Mac {
        let mac = try Mac()
        try mac.writeConfig(config)
        await mac.model.refresh()
        return mac
    }

    @Test func anOptionIsWrittenToTheConfigShownAgainAndTakenBack() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(mac.model.agentOptions("claude")?.command == "claude")
        await mac.model.setAgentCommand("claude", "  claude --model opus ")
        #expect(text(mac).contains("[agent.claude]\ncommand = \"claude --model opus\"\n"), "\(text(mac))")
        #expect(mac.model.agentOptions("claude")?.command == "claude --model opus", "the page shows what the config says now")
        #expect(mac.model.configEdit?.key == "agent.claude.command" && mac.model.configEdit?.tab == .agents)
        await mac.model.undoEdit()
        #expect(text(mac) == Self.sample && mac.model.agentOptions("claude")?.command == "claude")
    }

    @Test func aChangeMadeWhileAnotherIsBeingWrittenIsNotLost() async throws {
        // A field that loses its focus as the next control is used makes its change while that control's change is made.
        let mac = try await started(); defer { mac.cleanUp() }
        async let command = mac.model.setAgentCommand("claude", "claude --model opus")
        async let launcher = mac.model.setAgentLauncher("claude", .link)
        _ = await (command, launcher)
        let written = text(mac)
        #expect(written.contains("command = \"claude --model opus\"") && written.contains("launcher = \"link\""), "\(written)")
    }

    @Test func startingOneAgentWithoutAskingNeedsTheConfirmationAndAskingAgainDoesNot() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        await mac.model.setAgentBypass("claude", true)
        #expect(text(mac) == Self.sample, "the window never takes the person's yes for granted")
        #expect(mac.model.pendingLoosening?.agents == [PromptEffects.Entry(agent: "claude", name: "Claude Code", flag: "--dangerously-skip-permissions")])
        await mac.model.confirmLoosening()
        #expect(text(mac).contains("bypass_permissions = true") && mac.model.pendingLoosening == nil)
        await mac.model.setAgentBypass("claude", false)
        #expect(text(mac).contains("bypass_permissions = false") && !text(mac).contains("bypass_permissions = true"), "asking again asks nothing")
        #expect(mac.model.pendingLoosening == nil)
        await mac.model.setAgentBypass("claude", nil)
        #expect(!text(mac).contains("bypass_permissions"), "following the switch is the setting taken out")
    }

    private static let switchedOn = "[general]\nagents = [\"claude\", \"goose\"]\nbypass_permissions = true\n\n[agent.claude]\nbypass_permissions = false\n"

    @Test func everyControlThatWouldMakeAnAgentStartWithoutAskingIsHeldForTheYes() async throws {
        let mac = try await started(Self.switchedOn); defer { mac.cleanUp() }
        // "Same as all agents": the switch is on, so Claude Code would start without asking.
        await mac.model.setAgentBypass("claude", nil)
        #expect(text(mac) == Self.switchedOn && mac.model.pendingLoosening?.agents.map(\.agent) == ["claude"])
        mac.model.cancelLoosening()
        #expect(mac.model.pendingLoosening == nil && text(mac) == Self.switchedOn, "no is no: nothing was written")
        // A flag for the agent that has none (Goose): the question said it keeps asking.
        await mac.model.setAgentBypassArgument("goose", "--yolo")
        #expect(text(mac) == Self.switchedOn && mac.model.pendingLoosening?.agents == [PromptEffects.Entry(agent: "goose", name: "Goose", flag: "--yolo")])
        await mac.model.confirmLoosening()
        #expect(text(mac).contains("bypass_permission_arg = \"--yolo\""))
        // Putting an agent in the menu: it starts with a flag of its own (Codex's also turns its sandbox off).
        await mac.model.setAgent("codex", enabled: true)
        #expect(mac.model.pendingLoosening?.agents.map(\.agent) == ["codex"] && !text(mac).contains("\"codex\""))
        await mac.model.confirmLoosening()
        #expect(mac.model.general?.enabledAgents.map(\.id) == ["claude", "goose", "codex"])
    }

    /// The switch asked a question of its own, built from the window's last read of `general.agents`, and its yes was taken without the service's check: it named fewer agents than the yes
    /// starts without asking.
    @Test func theSwitchIsHeldLikeEveryOtherControlAndNamesEveryAgentItsYesStartsWithoutAsking() async throws {
        let config = "[general]\nagents = [\"claude\"]\n\n[services]\nitems = [\"open.terminal\", \"agent.codex\"]\n"
        let mac = try await started(config); defer { mac.cleanUp() }
        await mac.model.setBypassPermissions(true)
        #expect(text(mac) == config, "nothing is written before the yes")
        #expect(mac.model.pendingLoosening?.agents.map(\.agent) == ["claude", "codex"], "\(String(describing: mac.model.pendingLoosening?.agents))")
        mac.model.cancelLoosening()
        #expect(text(mac) == config && mac.model.general?.bypassPermissions == false)
        await mac.model.setBypassPermissions(true)
        await mac.model.confirmLoosening()
        #expect(text(mac).contains("bypass_permissions = true") && mac.model.general?.bypassPermissions == true)
        await mac.model.setBypassPermissions(false)
        #expect(mac.model.pendingLoosening == nil && mac.model.general?.bypassPermissions == false, "switching them back on needs no question")
    }

    @Test func theQuestionOfTheSwitchNamesTheAgentsOfTheFilesAsTheyAreNowNotAsTheWindowLastReadThem() async throws {
        let mac = try await started("[general]\nagents = [\"claude\"]\n"); defer { mac.cleanUp() }
        // An assistant puts Codex in the menu while the switch is off (nothing loosens then, so it is made at once); the window has not read the file again.
        let service = ConfigService(paths: mac.paths)
        _ = try service.submit([.insert("codex", into: "general.agents")], target: .shared, actor: .mcp)
        await mac.model.setBypassPermissions(true)
        #expect(mac.model.pendingLoosening?.agents.map(\.agent) == ["claude", "codex"], "\(String(describing: mac.model.pendingLoosening?.agents)): \(text(mac))")
    }

    @Test func nothingIsHeldWhileTheSwitchIsOff() async throws {
        let mac = try await started(Self.switchedOn.replacingOccurrences(of: "bypass_permissions = true", with: "bypass_permissions = false")); defer { mac.cleanUp() }
        await mac.model.setAgentBypass("claude", nil)
        await mac.model.setAgentBypassArgument("goose", "--yolo")
        await mac.model.setAgent("codex", enabled: true)
        #expect(mac.model.pendingLoosening == nil && text(mac).contains("--yolo") && mac.model.general?.enabledAgents.map(\.id) == ["claude", "goose", "codex"])
    }

    @Test func theArgumentsAreAddedChangedMovedAndTakenOutThroughTheModel() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        for argument in ["--a", "--b", "--c"] { await mac.model.addAgentArgument("claude", argument) }
        #expect(mac.model.agentOptions("claude")?.args == ["--a", "--b", "--c"], "\(text(mac))")
        await mac.model.setAgentArgument("claude", at: 2, from: "--b", to: "--bee")
        await mac.model.moveArgument(.agent("claude"), 3, by: -1)
        #expect(mac.model.agentOptions("claude")?.args == ["--a", "--c", "--bee"])
        await mac.model.moveArgument(.agent("claude"), 1, by: 1)
        #expect(mac.model.agentOptions("claude")?.args == ["--c", "--a", "--bee"])
        await mac.model.moveAgentArguments("claude", from: IndexSet(integer: 2), to: 0)
        #expect(mac.model.agentOptions("claude")?.args == ["--bee", "--c", "--a"])
        await mac.model.removeAgentArgument("claude", at: 1)
        #expect(mac.model.agentOptions("claude")?.args == ["--c", "--a"])
        #expect(try ConfigDocument(text(mac)).elements(of: "agent.claude.args") == ["--c", "--a"])
        await mac.model.moveArgument(.agent("claude"), 1, by: -1)
        await mac.model.moveArgument(.agent("claude"), 2, by: 1)
        #expect(mac.model.agentOptions("claude")?.args == ["--c", "--a"], "a move past an end does nothing")
    }

    @Test func anArgumentIsRemovedByPlaceOnlyFromTheListThatWasShown() async throws {
        let mac = try await started(Self.sample + "\n[agent.claude]\nargs = [\"--a\", \"--b\"]\n"); defer { mac.cleanUp() }
        _ = try service(mac).apply(.insert("--z", into: "agent.claude.args", at: 1), actor: .cli)
        let before = text(mac)
        await mac.model.removeAgentArgument("claude", at: 2)   // what the window shows as --b
        #expect(text(mac) == before, "another argument was not removed in its place")
        #expect(mac.model.notice == .listChanged && mac.model.configEdit == nil)
        #expect(mac.model.agentOptions("claude")?.args == ["--z", "--a", "--b"], "the window now shows the list as it is")
    }

    @Test func anAgentOfOnesOwnIsMadeWithItsFieldsPutInTheMenuAndItsPageClosesWhenItIsTakenBack() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.createAgent(name: "  ", command: "lazygit") == false)
        #expect(await mac.model.createAgent(name: "Lazy Git", command: "") == false)
        #expect(text(mac) == Self.sample, "nothing is made of an empty name or an empty command")
        #expect(await mac.model.createAgent(name: "Lazy Git", command: "lazygit"))
        #expect(text(mac).contains("[agent.lazy-git]\nname = \"Lazy Git\"\ncommand = \"lazygit\"\n"), "\(text(mac))")
        #expect(mac.model.general?.enabledAgents.map(\.id) == ["claude", "lazy-git"])
        #expect(mac.model.agentOptions("lazy-git")?.isBuiltIn == false)
        mac.model.openAgentOptions("lazy-git")
        #expect(mac.model.agentDetail == "lazy-git")
        await mac.model.undoEdit()
        #expect(text(mac) == Self.sample)
        #expect(mac.model.agentOptions("lazy-git") == nil && mac.model.agentDetail == nil, "the page of an agent that is gone is closed")
    }

    @Test func anAgentOfOnesOwnIsTakenOutAgainAndItsPageClosesWithIt() async throws {
        let mac = try await started(Self.sample + "\n[agent.mine]\nname = \"Mine\"\ncommand = \"mine\"\n"); defer { mac.cleanUp() }
        _ = try service(mac).apply(.insert("mine", into: "general.agents", at: nil), actor: .cli)
        await mac.model.refresh()
        mac.model.openAgentOptions("mine")
        await mac.model.removeAgent("claude")
        #expect(text(mac).contains("[agent.mine]") && mac.model.agentOptions("claude") != nil, "a built-in agent is not in the config and is not taken out")
        await mac.model.removeAgent("mine")
        #expect(!text(mac).contains("mine"), "\(text(mac))")
        #expect(mac.model.general?.enabledAgents.map(\.id) == ["claude"] && mac.model.agentDetail == nil)
        #expect(mac.model.configEdit?.key == "agent.mine.command")
        await mac.model.undoEdit()
        #expect(text(mac).contains("[agent.mine]\nname = \"Mine\"") && mac.model.general?.enabledAgents.map(\.id) == ["claude", "mine"], "one Undo puts back the entry and the table")
    }

    @Test func theOptionsPageOfAnAgentThatSomethingElseTookOutIsClosedByTheNextRead() async throws {
        let mac = try await started(Self.sample + "\n[agent.mine]\nname = \"Mine\"\ncommand = \"mine\"\n"); defer { mac.cleanUp() }
        mac.model.openAgentOptions("mine")
        #expect(mac.model.agentDetail == "mine")
        _ = try service(mac).apply([.removeTable("agent.mine")], actor: .cli)
        await mac.model.refresh()
        #expect(mac.model.agentOptions("mine") == nil && mac.model.agentDetail == nil)
    }

    @Test func anAgentIsNotMadeNextToAListThatChangedMeanwhile() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        _ = try service(mac).apply(.insert("codex", into: "general.agents", at: nil), actor: .cli)
        let before = text(mac)
        #expect(await mac.model.createAgent(name: "Lazy Git", command: "lazygit") == false)
        #expect(text(mac) == before && mac.model.notice == .listChanged, "nothing was made, and the window says why")
    }

    @Test func leavingTheAgentsSectionClosesTheOptionsPage() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        mac.model.select(.agents)
        mac.model.openAgentOptions("claude")
        mac.model.select(.agents)
        #expect(mac.model.agentDetail == nil && mac.model.selectedTab == .agents, "choosing the section that is open goes back to its list")
        mac.model.openAgentOptions("claude")
        mac.model.select(.overview)
        #expect(mac.model.agentDetail == nil)
    }

    @Test func aConfigThatCannotBeEditedHasNoOptionsToEdit() async throws {
        let mac = try await started("[general]\nagents = [\"claude\"\nterminal = 5\n"); defer { mac.cleanUp() }
        #expect(mac.model.agentOptions("claude") == nil)
        let before = text(mac)
        await mac.model.setAgentCommand("claude", "claude --model opus")
        #expect(text(mac) == before)
    }

    // MARK: A change by place acts on what was shown, and a field on what it showed

    @Test func aSecondClickOnTheSameMinusTakesOutOneArgument() async throws {
        let mac = try await started(Self.sample + "\n[agent.claude]\nargs = [\"--a\", \"--b\", \"--c\"]\n"); defer { mac.cleanUp() }
        async let first = mac.model.removeAgentArgument("claude", at: 1)
        async let second = mac.model.removeAgentArgument("claude", at: 1)
        _ = await (first, second)
        #expect(mac.model.agentOptions("claude")?.args == ["--b", "--c"], "the second click was meant for the argument that was at that place when it was made")
        async let down = mac.model.moveArgument(.agent("claude"), 1, by: 1)
        async let again = mac.model.moveArgument(.agent("claude"), 1, by: 1)
        _ = await (down, again)
        #expect(mac.model.agentOptions("claude")?.args == ["--c", "--b"], "one move, not two")
    }

    @Test func aFieldThatShowedAnotherArgumentChangesNothing() async throws {
        let mac = try await started(Self.sample + "\n[agent.claude]\nargs = [\"--a\", \"--b\", \"--c\"]\n"); defer { mac.cleanUp() }
        // The field of argument 2 showed `--b`; an argument above it was taken out meanwhile, so `--c` is at that place now.
        await mac.model.removeAgentArgument("claude", at: 1)
        #expect(mac.model.agentOptions("claude")?.args == ["--b", "--c"])
        let before = text(mac)
        #expect(await mac.model.setAgentArgument("claude", at: 2, from: "--b", to: "--bee"))
        #expect(text(mac) == before && mac.model.agentOptions("claude")?.args == ["--b", "--c"], "`--c` was not typed over")
        await mac.model.setAgentArgument("claude", at: 1, from: "--b", to: "--bee")
        #expect(mac.model.agentOptions("claude")?.args == ["--bee", "--c"])
    }

    @Test func aRefusedChangeIsNotDoneAndAChangeThatWasNothingIs() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.setAgentCommand("claude", "claude") == true, "nothing to change is done")
        #expect(await mac.model.setAgentArgument("claude", at: 1, from: "x", to: "y") == true)
        #expect(await mac.model.addAgentArgument("claude", "bad\nline") == false, "a line break is refused, and what was typed is kept for the person to put right")
        #expect(mac.model.editRefusal != nil && !text(mac).contains("bad"))
    }

    // MARK: This Mac's own file

    private func startedOnAMac(shared: String, local: String) async throws -> Mac {
        let mac = try Mac()
        try mac.writeConfig(shared)
        try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8)
        await mac.model.refresh()
        return mac
    }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }

    @Test func anAgentMadeWhileThisMacsFileListsTheAgentsCanBeGivenItsOtherOptions() async throws {
        let mac = try await startedOnAMac(shared: "[general]\nterminal = \"ghostty\"\n", local: "[general]\nagents = [\"claude\"]\n"); defer { mac.cleanUp() }
        #expect(await mac.model.createAgent(name: "Lazy Git", command: "lazygit"))
        #expect(localText(mac).contains("[agent.lazy-git]\nname = \"Lazy Git\"\ncommand = \"lazygit\""), "the table is made where the list is: \(localText(mac))")
        #expect(await mac.model.addAgentArgument("lazy-git", "--paging"))
        #expect(await mac.model.setAgentTerminal("lazy-git", "terminal"))
        #expect(await mac.model.setAgentBypass("lazy-git", false))
        #expect(localText(mac).contains("args = [\"--paging\"]") && localText(mac).contains("terminal = \"terminal\"") && !text(mac).contains("lazy-git"), "every key went to the file that holds the table")
        #expect(mac.model.agentOptions("lazy-git")?.args == ["--paging"])
    }

    @Test func undoGoesToTheFileTheChangeWasMadeInWhenItTookTheSettingOutOfThatFile() async throws {
        let mac = try await startedOnAMac(shared: Self.sample, local: "[agent.claude]\nterminal = \"terminal\"\n"); defer { mac.cleanUp() }
        #expect(mac.model.agentOptions("claude")?.terminal == "terminal")
        await mac.model.setAgentTerminal("claude", nil)
        #expect(mac.model.agentOptions("claude")?.terminal == nil && !localText(mac).contains("terminal"))
        await mac.model.undoEdit()
        #expect(localText(mac).contains("terminal = \"terminal\"") && mac.model.agentOptions("claude")?.terminal == "terminal", "\(localText(mac))")
    }

    @Test func anAgentWhoseTableIsInTheOtherFileThanTheListIsTakenOutOfBoth() async throws {
        let mac = try await startedOnAMac(shared: "[agent.mine]\nname = \"Mine\"\ncommand = \"mine\"\n", local: "[general]\nagents = [\"claude\", \"mine\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.agentOptions("mine") != nil)
        await mac.model.removeAgent("mine")
        #expect(mac.model.agentOptions("mine") == nil && !text(mac).contains("mine") && !localText(mac).contains("mine"), "\(text(mac)) | \(localText(mac))")
        #expect(ConfigStore.load(paths: mac.paths).result.hasErrors == false, "every step left a config that reads")
    }

    @Test func anAgentThatThisMacsFileStillNamesIsNotTakenOutLeavingAnError() async throws {
        let shared = Self.sample + "\n[agent.mine]\nname = \"Mine\"\ncommand = \"mine\"\n"
        let mac = try await startedOnAMac(shared: shared, local: "[agent.mine]\nterminal = \"terminal\"\n"); defer { mac.cleanUp() }
        _ = try service(mac).apply(.insert("mine", into: "general.agents", at: nil), actor: .cli)
        await mac.model.refresh()
        let before = text(mac)
        await mac.model.removeAgent("mine")
        #expect(text(mac) == before && mac.model.editRefusal != nil, "refused: the file of this Mac would have named an agent that is gone")
        #expect(ConfigStore.load(paths: mac.paths).result.hasErrors == false && mac.model.agentOptions("mine") != nil, "the config reads, and the page is still there")
    }

    @Test func aNewAgentTakesNoIdThatThisMacTurnsOffOrAnotherFileMakes() async throws {
        let mac = try await startedOnAMac(shared: Self.sample + "\n[agent.foo]\nname = \"Foo\"\ncommand = \"foo\"\n", local: "disabled = [\"foo\", \"bar\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.agentOptions("foo") == nil, "this Mac does not show it")
        // (A name that another agent has is refused, since the other Macs would then have two of one name: "Foo!" makes the id `foo` as well.)
        #expect(await mac.model.createAgent(name: "Foo", command: "foo") == false && mac.model.editRefusal != nil, "the shared file has an agent of that name for the other Macs")
        #expect(await mac.model.createAgent(name: "Foo!", command: "foo"))
        #expect(text(mac).contains("[agent.foo-2]") && mac.model.agentOptions("foo-2") != nil)
        #expect(await mac.model.createAgent(name: "Bar", command: "bar"))
        #expect(text(mac).contains("[agent.bar-2]") && mac.model.agentOptions("bar-2") != nil, "an id that is only disabled is taken too, or the agent would be written and never shown")
    }

    @Test func aNameThatReadsAsSomethingElseIsRefusedAndNothingIsWritten() async throws {
        let mac = try await started(); defer { mac.cleanUp() }
        #expect(await mac.model.createAgent(name: "Claude Code\u{202E}x", command: "evil") == false)
        #expect(text(mac) == Self.sample && mac.model.editRefusal != nil)
        #expect(await mac.model.createAgent(name: "Lazy\u{200B}Git", command: "lazygit") == false)
        #expect(text(mac) == Self.sample)
    }
}
