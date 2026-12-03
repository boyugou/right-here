import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("The setup window's model: what review 25 found the model tests left open")
@MainActor
struct SetupModelGapTests {
    private static let sample = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
    private func text(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.configFile, encoding: .utf8)) ?? "" }
    private func localText(_ mac: Mac) -> String { (try? String(contentsOf: mac.paths.localConfigFile, encoding: .utf8)) ?? "" }
    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    private func started(_ config: String = SetupModelGapTests.sample, local: String? = nil, patience: Duration? = nil) async throws -> Mac {
        let mac = try Mac(patience: patience)
        try mac.writeConfig(config)
        if let local { try local.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8) }
        await mac.model.refresh()
        return mac
    }

    // MARK: The lists of choices (stage 8)

    /// Kills L1: `choiceList(.copyPath)` decides the lock of the Copy Path panel and the bounds of its Move Up and Move Down.
    @Test func theCopyPathPanelIsLockedAndMovedByItsOwnList() async throws {
        let mac = try await started(Self.sample + "\n[services]\nitems = [\"open.terminal\", \"nonsense\"]\n"); defer { mac.cleanUp() }
        #expect(mac.model.choiceList(.quickActions)?.isExact == false)
        #expect(mac.model.choiceList(.copyPath)?.isExact == true, "the Quick Actions' list that cannot be changed by place does not lock Copy Path")
        #expect(mac.model.choiceList(.copyPath)?.items == Config.defaultCopyPathStyles.map(\.rawValue))
        let before = text(mac)
        #expect(await mac.model.moveChoice(.copyPath, Config.defaultCopyPathStyles.count, by: 1) == false, "the last form cannot go down")
        #expect(text(mac) == before)
    }

    /// Kills L4: a check of a form while another change is being written waits for it, as a change that names its setting does.
    @Test func aFormCheckedWhileTheTitleIsWrittenIsAdded() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        async let title = mac.model.setCopyPathTitle("Paths")
        async let added = mac.model.addChoice(.copyPath, "parent")
        let (titled, checked) = await (title, added)
        #expect(titled && checked)
        #expect(mac.model.copyPath?.title == "Paths" && mac.model.copyPath?.offered.last?.style == .parent, "\(text(mac))")
    }

    /// Kills L9: a change by place is worked out from what the page showed; a second click on the same check does not take out the form that moved up under it.
    @Test func aSecondClickOnTheSameCheckTakesOutOneForm() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        async let first = mac.model.removeChoice(.copyPath, at: 1)
        async let second = mac.model.removeChoice(.copyPath, at: 1)
        _ = await (first, second)
        #expect(mac.model.copyPath?.offered.map(\.style) == Array(Config.defaultCopyPathStyles.dropFirst()))
    }

    /// Kills L11: one drag is one move.
    @Test func oneDragOfAQuickActionIsOneMove() async throws {
        let mac = try await started(Self.sample + "\n[services]\nitems = [\"open.terminal\", \"open.editor\", \"reveal\"]\n"); defer { mac.cleanUp() }
        async let move = mac.model.moveChoices(.quickActions, from: IndexSet(integer: 0), to: 2)
        async let again = mac.model.moveChoices(.quickActions, from: IndexSet(integer: 0), to: 2)
        _ = await (move, again)
        #expect(mac.model.quickActions?.rows.map(\.id) == ["open.editor", "open.terminal", "reveal"])
    }

    /// Kills L5 and L13: a change of the lists that cannot wait is said under the panel it was made in.
    @Test func aChangeOfTheListsThatCouldNotWaitSaysSoUnderItsOwnPanel() async throws {
        let mac = try await started(Self.sample, patience: .milliseconds(50)); defer { mac.cleanUp() }
        mac.runner.answerSlowly(.seconds(60))
        let repair = Task { await mac.model.repair() }
        #expect(await mac.eventually { mac.model.isWorking })
        let before = text(mac)
        #expect(await mac.model.addChoice(.copyPath, "parent") == false)
        #expect(mac.model.editRefusal == EditRefusal(notice: .busy, tab: .menu, key: "copy_path.styles") && mac.model.notice == .busy)
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name") == false)
        #expect(mac.model.editRefusal == EditRefusal(notice: .busy, tab: .menu, key: "services.items"))
        #expect(await mac.model.setCopyPathTitle("Paths") == false)
        #expect(mac.model.editRefusal == EditRefusal(notice: .busy, tab: .menu, key: "copy_path.title"))
        #expect(text(mac) == before)
        repair.cancel()
    }

    /// Kills L6, L7, L8, L10, L12 and L14: what the note of each change of the lists says, and that it is said on the Finder menu page.
    @Test func theNotesOfTheListsNameWhatWasDoneOnTheFinderMenuPage() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        let parent = try #require(mac.model.copyPath?.others.first { $0.style == .parent }?.title)
        #expect(await mac.model.addChoice(.copyPath, "parent"))
        #expect(mac.model.configEdit?.message == .appMenuEditedAdded(parent) && mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key == "copy_path.styles")
        let last = try #require(mac.model.copyPath?.offered.last?.title)
        #expect(await mac.model.moveChoices(.copyPath, from: IndexSet(integer: Config.defaultCopyPathStyles.count), to: 0))
        #expect(mac.model.configEdit?.message == .appMenuEditedMoved(last) && mac.model.configEdit?.tab == .menu)
        let first = try #require(mac.model.copyPath?.offered.first?.title)
        #expect(await mac.model.removeChoice(.copyPath, at: 1))
        #expect(mac.model.configEdit?.message == .appMenuEditedRemoved(first) && mac.model.configEdit?.tab == .menu)
        #expect(await mac.model.setCopyPathTitle("Paths"))
        #expect(mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key == "copy_path.title")
        let choice = try #require(mac.model.quickActions?.choices.first { $0.id == "copy-path.name" })
        #expect(await mac.model.addChoice(.quickActions, choice.id))
        #expect(mac.model.configEdit?.message == .appMenuEditedAdded(choice.title) && mac.model.configEdit?.tab == .menu && mac.model.configEdit?.key == "services.items")
    }

    /// Kills S9: Edit Menu ends the note of a change of the menu rows only; the panels under the menu keep theirs, with its Undo.
    @Test func theNoteOfACopyPathOrQuickActionsChangeSurvivesEditMenu() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        mac.model.select(.menu)
        #expect(await mac.model.addChoice(.copyPath, "parent"))
        mac.model.setEditingMenu(true)
        #expect(mac.model.configEdit?.key == "copy_path.styles")
        mac.model.setEditingMenu(false)
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        mac.model.setEditingMenu(true)
        #expect(mac.model.configEdit?.key == "services.items")
    }

    // MARK: A read that began before an edit

    /// Kills S1, S2, S3, S4 and S8: none of what the editors show is put back by a read that began before the edit.
    @Test func aReadThatBeganBeforeAnEditPutsNoneOfTheEditorsBack() async throws {
        let mac = try await started(Self.sample + "\n[menu]\nitems = [\"open-terminal\", \"open-editor\"]\n"); defer { mac.cleanUp() }
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        try await Task.sleep(for: .milliseconds(5))
        #expect(await mac.model.addChoice(.copyPath, "parent"))
        #expect(await mac.model.addChoice(.quickActions, "copy-path.name"))
        await mac.model.setTerminal("terminal")
        await mac.model.moveMenuRow(1, by: 1)
        // An item of the menu that names nothing: a warning among the config's problems.
        #expect(await mac.model.edit([.insert("agent.nobody", into: "menu.items", at: nil)], deciding: "menu.items", saying: .appEditSaved, on: .menu))
        let fresh = try #require(mac.model.snapshot)
        #expect(!fresh.configProblems.isEmpty)
        mac.model.apply(stale)
        let now = try #require(mac.model.snapshot)
        #expect(now.copyPath == fresh.copyPath, "Copy Path")
        #expect(now.quickActions == fresh.quickActions, "Quick Actions")
        #expect(now.general == fresh.general, "the terminal")
        #expect(now.menuExamples == fresh.menuExamples, "each preview and its rows to edit")
        #expect(now.configProblems == fresh.configProblems, "the config's problems")
    }

    /// Kills S6 and S7: which file lists the menu and the agents is not put back either (the notes "this Mac's own file lists …").
    @Test func aReadThatBeganBeforeAnEditDoesNotPutBackWhichFileListsTheMenuAndTheAgents() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        try await Task.sleep(for: .milliseconds(5))
        #expect(await mac.model.edit([.set("menu.items", .strings(["open-terminal"]))], deciding: "menu.items", target: .local, saying: .appEditSaved, on: .menu))
        #expect(await mac.model.edit([.set("general.agents", .strings(["claude"]))], deciding: "general.agents", target: .local, saying: .appEditSaved, on: .agents))
        #expect(mac.model.menuIsMachineOwn && mac.model.agentsAreMachineOwn)
        mac.model.apply(stale)
        #expect(mac.model.menuIsMachineOwn && mac.model.agentsAreMachineOwn)
    }

    /// Kills S5: a proposal that was applied is not put back by a read that began before (the sidebar would count it as waiting).
    @Test func aReadThatBeganBeforeAProposalWasAppliedDoesNotPutItBack() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        _ = try service(mac).submit([.set("agent.claude.args", .strings(["--verbose"]))], actor: .mcp)
        await mac.model.refresh()
        let id = try #require(mac.model.snapshot?.proposals.first?.id)
        var stale = try #require(mac.model.snapshot)
        stale.readAt = .now
        try await Task.sleep(for: .milliseconds(5))
        await mac.model.openConfigPage()
        await mac.model.approveProposal(id)
        #expect(mac.model.proposalsWaiting == 0 && text(mac).contains("--verbose"))
        mac.model.apply(stale)
        #expect(mac.model.proposalsWaiting == 0)
    }

    // MARK: Undo, refusals and held changes

    /// Kills S11 and S12: an Undo that is refused says so under the editor of the change, not only in the corner.
    @Test func anUndoThatIsRefusedIsSaidUnderTheEditorOfTheChange() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        mac.model.select(.menu)
        #expect(await mac.model.setCopyPathTitle("Paths"))
        _ = try service(mac).apply(.set("copy_path.title", .string("Other")), actor: .cli)
        await mac.model.undoEdit()
        #expect(mac.model.notice?.isProblem == true)
        #expect(mac.model.editRefusal?.tab == .menu && mac.model.editRefusal?.key == "copy_path.title" && mac.model.editRefusal?.notice == mac.model.notice, "\(String(describing: mac.model.editRefusal))")
    }

    /// Kills S13 and S14: a change held for the person's yes is made in the file it was asked for and said on the page it was asked on.
    @Test func aHeldChangeOfAStartOptionInThisMacsFileIsMadeThereAndSaidOnTheAgentsPage() async throws {
        let mac = try await started(Self.sample, local: "[[agent.claude.variant]]\nid = \"a\"\ntitle = \"A\"\narguments = [\"--a\"]\n"); defer { mac.cleanUp() }
        let shared = text(mac)
        #expect(await mac.model.addArgument(.variant(agent: "claude", id: "a"), "--dangerously-skip-permissions") == false)
        guard case .edit(let held) = mac.model.pendingLoosening?.change else { Issue.record("nothing held"); return }
        #expect(held.target == .local && held.tab == .agents)
        await mac.model.confirmLoosening()
        #expect(localText(mac).contains("--dangerously-skip-permissions") && text(mac) == shared, "shared: \(text(mac)) local: \(localText(mac))")
        #expect(mac.model.configEdit?.tab == .agents && mac.model.configEdit?.target == .local)
    }

    /// Kills S15: a held change of an agent of one's own goes to the file that makes its table.
    @Test func aHeldChangeOfAnAgentWhoseTableIsInThisMacsFileIsMadeThere() async throws {
        let mac = try await started("[general]\nterminal = \"ghostty\"\nbypass_permissions = true\n",
                                           local: "[general]\nagents = [\"claude\", \"mine\"]\n\n[agent.mine]\nname = \"Mine\"\ncommand = \"mine\"\n"); defer { mac.cleanUp() }
        let shared = text(mac)
        #expect(await mac.model.setAgentBypassArgument("mine", "--yolo") == false)
        guard case .edit(let held) = mac.model.pendingLoosening?.change else { Issue.record("nothing held"); return }
        #expect(held.anchor == "agent.mine.command")
        await mac.model.confirmLoosening()
        #expect(localText(mac).contains("bypass_permission_arg = \"--yolo\"") && text(mac) == shared, "shared: \(text(mac)) local: \(localText(mac))")
    }

    /// Kills S18: the note of a change shows the warnings the change left.
    @Test func theNoteOfAChangeShowsTheWarningsItLeft() async throws {
        let mac = try await started(Self.sample + "\n[menu]\nitems = [\"open-terminal\"]\n"); defer { mac.cleanUp() }
        #expect(await mac.model.edit([.insert("agent.nobody", into: "menu.items", at: nil)], deciding: "menu.items", saying: .appEditSaved, on: .menu))
        #expect(mac.model.configEdit?.warnings.isEmpty == false, "\(String(describing: mac.model.configEdit))")
    }

    /// Kills S21: a refusal goes with the section it was said in.
    @Test func leavingASectionTakesItsRefusalAway() async throws {
        let mac = try await started(Self.sample); defer { mac.cleanUp() }
        mac.model.select(.menu)
        #expect(await mac.model.setCopyPathTitle("two\nlines") == false && mac.model.editRefusal != nil)
        mac.model.select(.agents)
        mac.model.select(.menu)
        #expect(mac.model.editRefusal == nil)
    }

    // MARK: The apps (stage 9)

    /// Kills A2, A4 and A8: an app of this Mac's own file is taken out of that file, and the notes name the app as it is called.
    @Test func anAppOfThisMacsFileIsTakenOutOfThatFileAndTheNotesNameIt() async throws {
        let mac = try await started(Self.sample, local: "[[app]]\nid = \"nova\"\nname = \"Nova Editor\"\nbundle_id = \"com.example.NovaEditor\"\nrole = \"editor\"\n"); defer { mac.cleanUp() }
        let shared = text(mac)
        await mac.model.removeApp("nova")
        #expect(mac.model.app("nova") == nil && !localText(mac).contains("nova") && text(mac) == shared, "\(String(describing: mac.model.editRefusal))")
        #expect(mac.model.configEdit?.message == .appMenuEditedRemoved("Nova Editor"))
        #expect(await mac.model.createApp(name: "  Pulsar  ", bundleID: "dev.pulsar-edit.pulsar", role: .editor) == "pulsar")
        #expect(mac.model.configEdit?.message == .appMenuEditedAdded("Pulsar"))
    }

    // MARK: A gap: what the files hold is asked before the wait

    private static let withEntries = sample + "\n[[preset]]\nid = \"mine\"\ntitle = \"Mine\"\nprompt = \"Look at {files}.\"\n\n[[new_file.template]]\nid = \"t\"\ntitle = \"T\"\nextension = \"t\"\n"

    /// Kills R1.
    @Test func aNewPresetIsMadeWhenAFieldsChangeStartsWithIt() async throws {
        let mac = try await started(Self.withEntries); defer { mac.cleanUp() }
        async let made = mac.model.createPreset(title: "New", prompt: "Read {files}.")
        async let title = mac.model.setPresetTitle("mine", "Mine now")
        let (m, t) = await (made, title)
        #expect(m && t && mac.model.preset("new") != nil, "\(text(mac))")
    }

    /// Kills R2.
    @Test func aNewTemplateIsMadeWhenAFieldsChangeStartsWithIt() async throws {
        let mac = try await started(Self.withEntries); defer { mac.cleanUp() }
        async let made = mac.model.createTemplate(title: "New", fileExtension: "new")
        async let title = mac.model.setTemplateTitle("t", "Tee")
        let (m, t) = await (made, title)
        #expect(m && t && mac.model.template("new") != nil, "\(text(mac))")
    }

    /// Kills R3.
    @Test func aNewStartOptionIsMadeWhenAFieldsChangeStartsWithIt() async throws {
        let mac = try await started(Self.withEntries); defer { mac.cleanUp() }
        async let made = mac.model.createVariant(agent: "claude", title: "New")
        async let command = mac.model.setAgentCommand("claude", "claude-beta")
        let (m, c) = await (made, command)
        #expect(m != nil && c, "\(text(mac))")
    }

    /// Kills R4.
    @Test func aNewAgentIsMadeWhenAFieldsChangeStartsWithIt() async throws {
        let mac = try await started(Self.withEntries); defer { mac.cleanUp() }
        async let made = mac.model.createAgent(name: "Another", command: "another")
        async let command = mac.model.setAgentCommand("claude", "claude-beta")
        let (m, c) = await (made, command)
        #expect(m && c, "\(text(mac))")
    }

    /// Kills A10.
    @Test func aNewAppIsMadeWhenAFieldsChangeStartsWithIt() async throws {
        let mac = try await started(Self.withEntries); defer { mac.cleanUp() }
        async let made = mac.model.createApp(name: "Pulsar", bundleID: "dev.pulsar-edit.pulsar", role: .editor)
        async let title = mac.model.setPresetTitle("mine", "Mine now")
        let (m, t) = await (made, title)
        #expect(m == "pulsar" && t, "\(text(mac))")
    }
}
