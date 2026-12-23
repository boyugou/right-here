import CryptoKit
import Foundation
import Synchronization
import SwiftUI
import Testing
import RightHereCore
import RightHereKit
@testable import AppModel

@Suite("Setup window: a yes, an Undo and Apply make what the person saw")
@MainActor
struct EditingFlowTests {
    private func text(_ mac: Mac, _ file: URL? = nil) -> String {
        (try? String(contentsOf: file ?? mac.paths.configFile, encoding: .utf8)) ?? ""
    }

    private func service(_ mac: Mac) -> ConfigService { ConfigService(paths: mac.paths, environment: [:]) }

    /// The Config page's "Recent changes" puts Undo on the row it shows as the newest. The page is read when it is chosen and at a full read, not when an assistant changes the file,
    /// and the Undo asks the service for "the last edit, whoever made it". The row the person pressed Undo on is not the change that is taken back.
    @Test func theUndoOfTheNewestRowTakesBackThatRowsChangeAndNotOneThePageDoesNotShow() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        await mac.model.setEditor("vscode")
        await mac.model.openConfigPage()
        let row = try #require(mac.model.configPage?.history.first)
        #expect(row.actor == .window && row.summary.contains("general.editor"), "the page shows the person's change as the newest, with Undo")
        // An assistant changes a plain setting meanwhile (applied at once, not proposed); nothing reads the page again.
        guard case .applied = try service(mac).submit([.set("general.terminal_placement", .string("tab"))], actor: .mcp) else { Issue.record("not applied"); return }
        #expect(mac.model.configPage?.history.first == row, "the page still shows the window's change as the newest")
        await mac.model.undoConfigChange()
        #expect(text(mac).contains("terminal_placement = \"tab\""), "Undo on the row of the window's change took back the assistant's change, which the page did not show: \(text(mac))")
        // And it cannot be had back: an undo writes the text before and removes the entry, so no row of the history holds the assistant's change any more (there is no redo).
        #expect(service(mac).history().contains { $0.summary.contains("terminal_placement") }, "the assistant's change is gone from the file and from the history: \(service(mac).history().map(\.summary))")
    }

    private func local(_ mac: Mac, _ text: String) throws {
        try text.write(to: mac.paths.localConfigFile, atomically: true, encoding: .utf8)
    }

    /// The alert names the agents that the change would start without asking when it was raised. The yes is then made with `confirmed: true`, which skips the question, against
    /// the files as they are when the yes comes: an agent that was put in the menu while the alert was up (a plain change while the prompts are on) starts with its flag, unnamed.
    @Test func aYesMakesOnlyWhatTheAlertNamed() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        await mac.model.setBypassPermissions(true)
        let held = try #require(mac.model.pendingLoosening)
        #expect(held.agents.map(\.agent) == ["claude"], "the alert names Claude Code and its flag")
        // While the alert is up, an assistant puts Codex in the menu. The prompts are still on, so this is made at once.
        guard case .applied = try service(mac).submit([.insert("codex", into: "general.agents", at: nil)], actor: .mcp) else { Issue.record("not applied"); return }
        await mac.model.confirmLoosening(held)
        let config = ConfigStore.load(paths: mac.paths).config
        let codexWithoutAsking = config.bypassPermissions && config.enabledAgents.contains("codex")
        #expect(!codexWithoutAsking || mac.model.pendingLoosening?.agents.contains { $0.agent == "codex" } == true,
                "the yes to \"Claude Code would start with its flag\" made Codex start with --dangerously-bypass-approvals-and-sandbox, which nobody was asked about")
    }

    /// Undo never asks. When the agents are listed in this Mac's own file and the switch in the shared one, an Undo of the switch (the Config page's, of the shared file) turns the prompts off
    /// for an agent that was put in the menu while they were on: the alert that every control raises for that (`edit`) is not raised, and the agent was never named.
    @Test func anUndoThatTurnsThePromptsOffForAnAgentNobodyWasAskedAboutAsksFirst() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nbypass_permissions = true\n")
        try local(mac, "[general]\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        #expect(mac.model.agentsAreMachineOwn)
        await mac.model.setBypassPermissions(false)
        #expect(mac.model.pendingLoosening == nil && text(mac).contains("bypass_permissions = false"))
        await mac.model.setAgent("codex", enabled: true)
        #expect(mac.model.pendingLoosening == nil, "the prompts are on: putting Codex in the menu asks nothing, rightly")
        await mac.model.openConfigPage()
        #expect(mac.model.configTarget == .shared && mac.model.configPage?.history.first?.summary.contains("bypass_permissions") == true)
        await mac.model.undoConfigChange()
        let config = ConfigStore.load(paths: mac.paths).config
        #expect(mac.model.pendingLoosening != nil || !config.bypassPermissions,
                "the Undo switched the prompts off for Codex (enabled: \(config.enabledAgents)) with no question naming it")
    }

    /// The banner's Undo of the switch, after an assistant put Codex in this Mac's list while the prompts were on.
    @Test func theBannersUndoOfTheSwitchAsksWhenItWouldStartAnAgentNobodyWasAskedAbout() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nbypass_permissions = true\n")
        try local(mac, "[general]\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        await mac.model.setBypassPermissions(false)
        #expect(mac.model.configEdit?.key == "general.bypass_permissions")
        guard case .applied = try service(mac).submit([.insert("codex", into: "general.agents", at: nil)], target: .local, actor: .mcp) else { Issue.record("not applied"); return }
        await mac.model.undoEdit()
        let config = ConfigStore.load(paths: mac.paths).config
        #expect(mac.model.pendingLoosening != nil || !(config.bypassPermissions && config.enabledAgents.contains("codex")),
                "the banner's Undo switched the prompts off for Codex with no question naming it")
    }

    /// A default row says what choosing it comes to. When this Mac's own file and config.toml both set a key, Automatic, Same as macOS and Same as all agents take the
    /// key out of this Mac's file and config.toml's value holds: the row names that value instead of the built-in default, choosing it gives that value, and
    /// config.toml, which the other Macs read, is not written. (It said "Automatic (Ghostty)" and gave config.toml's Terminal.)
    @Test func aDefaultRowSaysWhatChoosingItGivesWhenConfigTomlSetsTheKeyToo() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let shared = "[general]\nterminal = \"terminal\"\neditor = \"vscode\"\nlanguage = \"de\"\nagents = [\"claude\"]\n\n[agent.claude]\nterminal = \"terminal\"\nbypass_permissions = false\n"
        try mac.writeConfig(shared)
        try local(mac, "[general]\nterminal = \"ghostty\"\nlanguage = \"fr\"\n\n[agent.claude]\nterminal = \"ghostty\"\nbypass_permissions = true\n")
        await mac.model.refresh()
        #expect(mac.model.snapshot?.underneath == ["general.terminal": "terminal", "general.language": "de", "agent.claude.terminal": "terminal", "agent.claude.bypass_permissions": "false"],
                "the editor is config.toml's alone: its Automatic takes it out of config.toml, and is automatic")
        let said = mac.model.defaultChoiceTitle(for: "general.terminal", automatic: "Automatic (Ghostty)") { $0 == "terminal" ? "Terminal" : $0 }
        #expect(said == mac.model.localizer.render(.appChoiceShared("config.toml", "Terminal")))
        #expect(mac.model.defaultChoiceTitle(for: "general.editor", automatic: "Automatic (VS Code)") { $0 } == "Automatic (VS Code)")
        await mac.model.setTerminal(nil)
        #expect(mac.model.general?.terminal == "terminal", "the row named config.toml's terminal, and that is what was chosen")
        await mac.model.setLanguage(nil)
        #expect(mac.model.snapshot?.language == "de")
        #expect(text(mac) == shared, "config.toml, which the other Macs read, was not written")
        #expect(mac.model.snapshot?.underneath["general.terminal"] == nil && mac.model.defaultChoiceTitle(for: "general.terminal", automatic: "Automatic (Ghostty)") { $0 } == "Automatic (Ghostty)",
                "this Mac's file no longer sets the terminal: its default row is Automatic again")
    }

    /// A save of the Config page's text that switches the prompts off is written at once: it does not go through `edit`, so the alert that names the agents and their flags is not raised.
    @Test func aSavedTextThatSwitchesThePromptsOffAsksFirst() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let before = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\", \"codex\"]\n"
        try mac.writeConfig(before)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        mac.model.draftText = before + "bypass_permissions = true\n"
        await mac.model.saveConfigText()
        #expect(mac.model.pendingLoosening != nil || text(mac) == before, "saved with no question naming Claude Code and Codex and their flags")
    }

    /// A change made in an editor is told to VoiceOver ("Removed Copy Path from the menu"); taking it back with the banner's Undo, the Config page's Undo, or applying an assistant's
    /// proposal tells it nothing: the button that had the focus goes away and nothing is said. (`lastAnnouncement` is what VoiceOver was last told.)
    @Test func anUndoAndAnAppliedProposalAreToldToVoiceOver() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[menu]\nitems = [\"open-terminal\", \"open-editor\", \"-\", \"copy-path\", \"new-file\"]\n")
        await mac.model.refresh()
        await mac.model.removeMenuRow(4)
        let told = mac.model.lastAnnouncement
        #expect(told?.contains("Copy Path") == true)
        await mac.model.undoEdit()
        #expect(mac.model.configEdit == nil && text(mac).contains("copy-path"), "the change was taken back")
        #expect(mac.model.lastAnnouncement == "Change undone.", "VoiceOver was told nothing of the banner's Undo; the last thing it heard is \"\(mac.model.lastAnnouncement ?? "")\"")
        // The Config page's Undo.
        await mac.model.removeMenuRow(4)
        #expect(mac.model.lastAnnouncement == told)
        await mac.model.openConfigPage()
        await mac.model.undoConfigChange()
        #expect(text(mac).contains("copy-path"), "the change was taken back")
        #expect(mac.model.lastAnnouncement == "Change undone.", "VoiceOver was told nothing of the Config page's Undo")
        // Apply on a proposal card.
        guard case .proposed(let proposal, _) = try service(mac).submit([.set("agent.claude.args", .strings(["--verbose"]))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.openConfigPage()
        #expect(mac.model.lastAnnouncement == "Change undone.")
        await mac.model.approveProposal(proposal.id)
        #expect(text(mac).contains("--verbose"), "the proposal was made")
        #expect(mac.model.lastAnnouncement == "Saved to your config file", "VoiceOver was told nothing of the proposal that was applied")
    }

    /// Apply on a proposal card asks the service what the change would start without asking before it marks the window busy (`edit` marks it first). A second click on Apply in that gap
    /// passes the guard too: both apply the same proposal, and the second says that the change "is no longer waiting", after the first made it.
    @Test func aDoubleClickOnApplyMakesTheProposalOnceAndSaysNothingWrong() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        guard case .proposed(let proposal, _) = try service(mac).submit([.set("agent.claude.args", .strings(["--verbose"]))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await mac.model.openConfigPage()
        async let first: Void = mac.model.approveProposal(proposal.id)
        async let second: Void = mac.model.approveProposal(proposal.id)
        _ = await (first, second)
        #expect(text(mac).contains("--verbose") && mac.model.proposalsWaiting == 0)
        #expect(mac.model.notice == nil, "the second click said: \(mac.model.notice.map { $0.text(in: .english) } ?? "")")
    }

    /// The question asked again after a yes names every agent, and a yes to it makes the change.
    @Test func aYesToTheWiderQuestionMakesTheChange() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        await mac.model.setBypassPermissions(true)
        let first = try #require(mac.model.pendingLoosening)
        guard case .applied = try service(mac).submit([.insert("codex", into: "general.agents", at: nil)], actor: .mcp) else { Issue.record("not applied"); return }
        await mac.model.confirmLoosening(first)
        let again = try #require(mac.model.pendingLoosening, "asked again")
        #expect(again.agents.map(\.agent) == ["claude", "codex"] && !text(mac).contains("bypass_permissions"))
        await mac.model.confirmLoosening(again)
        #expect(mac.model.pendingLoosening == nil && text(mac).contains("bypass_permissions = true"))
        #expect(mac.model.configEdit?.key == "general.bypass_permissions", "the banner says the change, to take back")
    }

    /// An Undo held for the yes is made after it, and the banner goes.
    @Test func anUndoHeldForTheYesIsMadeAfterIt() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nbypass_permissions = true\nagents = [\"claude\"]\n")
        await mac.model.refresh()
        await mac.model.setBypassPermissions(false)
        await mac.model.undoEdit()
        let held = try #require(mac.model.pendingLoosening, "turning the switch back on asks, as the switch does")
        #expect(held.agents.map(\.agent) == ["claude"] && text(mac).contains("bypass_permissions = false") && mac.model.configEdit != nil, "nothing was taken back yet, and the banner stays")
        await mac.model.confirmLoosening(held)
        #expect(text(mac).contains("bypass_permissions = true") && mac.model.configEdit == nil && mac.model.lastAnnouncement == "Change undone.")
    }

    /// A no to a saved text leaves the draft as it was typed, to be changed; a yes saves it.
    @Test func aNoToASavedTextKeepsTheDraft() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let before = "[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n"
        try mac.writeConfig(before)
        await mac.model.refresh()
        await mac.model.openConfigPage()
        let draft = before + "bypass_permissions = true\n"
        mac.model.draftText = draft
        await mac.model.saveConfigText()
        #expect(mac.model.pendingLoosening?.agents.map(\.agent) == ["claude"])
        mac.model.declineLoosening()
        #expect(mac.model.draftText == draft && mac.model.textHasChanges && text(mac) == before)
        await mac.model.saveConfigText()
        await mac.model.confirmLoosening()
        #expect(text(mac) == draft && !mac.model.textHasChanges && mac.model.lastAnnouncement == "Saved your changes.")
    }

    /// A temporary git repository with one commit and a `.gitignore` of `patterns`. None of the person's git configuration is read.
    private func ignoringRepository(_ patterns: [String]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rh-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        func git(_ arguments: [String]) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            process.arguments = ["-C", directory.path, "-c", "commit.gpgsign=false", "-c", "user.name=Test", "-c", "user.email=test"] + arguments
            process.environment = ["PATH": "/usr/bin:/bin", "HOME": FileManager.default.temporaryDirectory.path, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
            try process.run()
            process.waitUntilExit()
        }
        try git(["init", "-q"])
        try "initial".write(to: directory.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        try (patterns.joined(separator: "\n") + "\n").write(to: directory.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try git(["add", "-A"])
        try git(["commit", "-q", "-m", "initial"])
        return directory
    }

    /// A worktree that holds files git ignores (a `.env`, which exists nowhere else) is not removed by the first yes: the window asks a second time, naming them, and that yes is
    /// held to exactly those: one that appeared meanwhile asks again. Real git, in a temporary repository.
    @Test func aWorktreeWithIgnoredFilesIsRemovedOnlyForTheFilesTheSecondYesNamed() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        let repository = try ignoringRepository([".env", ".secret"]); defer { try? FileManager.default.removeItem(at: repository) }
        let made = try await GitWorktreeManager.prepareWorktree(gitRoot: repository, branch: "keys")
        try "KEY=1\n".write(to: made.worktreeURL.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
        mac.model.selectRepository(repository)
        // Choosing the repository starts the listing itself.
        for _ in 0..<500 { if case .loaded = mac.model.worktrees { break }; try await Task.sleep(for: .milliseconds(10)) }
        guard case .loaded(let rows) = mac.model.worktrees, let row = rows.first(where: { $0.canBeRemoved }) else { Issue.record("no worktree to remove: \(mac.model.worktrees)"); return }
        let request = try #require(mac.model.removalRequest(for: row))
        await mac.model.remove(request)
        let held = try #require(mac.model.pendingIgnoredRemoval, "the first yes does not delete files that exist only there")
        #expect(held.files == [".env"] && FileManager.default.fileExists(atPath: made.worktreeURL.path))
        // Another file git ignores appears while the question is up.
        try "more\n".write(to: made.worktreeURL.appendingPathComponent(".secret"), atomically: true, encoding: .utf8)
        await mac.model.confirmIgnoredRemoval(held)
        let again = try #require(mac.model.pendingIgnoredRemoval, "a file that was not named asks again")
        #expect(Set(again.files) == [".env", ".secret"] && FileManager.default.fileExists(atPath: made.worktreeURL.path))
        await mac.model.confirmIgnoredRemoval(again)
        #expect(mac.model.pendingIgnoredRemoval == nil && !FileManager.default.fileExists(atPath: made.worktreeURL.path), "removed, once the person had agreed to lose exactly those")
    }

    /// An update that replaced the app made macOS forget the Finder extension, and the Finder menu was gone: the window's first look registers it again, once, on a Mac that
    /// was set up, and the person's choice to use it comes back with it. A Mac that has no config yet (its first run) is left to its Set Up.
    @Test func theFinderExtensionAnUpdateUnregisteredIsRegisteredAgainOnceOnAMacThatWasSetUp() async throws {
        let app = try makeTemporaryDirectory().appendingPathComponent("Right Here.app")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/PlugIns/FinderExtension.appex"), withIntermediateDirectories: true)
        let firstRun = try Mac(app: app); defer { firstRun.cleanUp() }
        firstRun.runner.forgetAfterUpdate()
        await firstRun.model.refresh()
        await firstRun.model.restoreExtensionIfMissing()
        #expect(!firstRun.runner.calls.contains { $0.arguments.first == "-a" }, "a first run is the person's Set Up")
        let mac = try Mac(app: app); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        mac.runner.forgetAfterUpdate()
        await mac.model.refresh()
        #expect(mac.model.check(.finderExtension)?.status == .fail)
        await mac.model.restoreExtensionIfMissing()
        #expect(mac.model.check(.finderExtension)?.status == .ok, "\(String(describing: mac.model.check(.finderExtension)))")
        await mac.model.restoreExtensionIfMissing()
        #expect(mac.runner.calls.filter { $0.arguments.first == "-a" }.count == 1 && !mac.runner.calls.contains { $0.arguments.first == "-e" }, "once, and nothing switched on")
        // A registration that did not take (pluginkit did not keep it) is not asked for again at every look of the same launch.
        let stubborn = try Mac(app: app); defer { stubborn.cleanUp() }
        try stubborn.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await stubborn.model.refresh()
        await stubborn.model.restoreExtensionIfMissing()
        await stubborn.model.restoreExtensionIfMissing()
        #expect(stubborn.runner.calls.filter { $0.arguments.first == "-a" }.count == 1, "asked again at every look")
    }

    /// A version with the action panel that was put in the place of one without it by hand: macOS does not know the panel until the window's first look registers it.
    @Test func theActionPanelIsRegisteredOnceOnAMacThatWasSetUp() async throws {
        let app = try makeTemporaryDirectory().appendingPathComponent("Right Here.app")
        defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: HostApp.panelURL(in: app), withIntermediateDirectories: true)
        let helper = app.appendingPathComponent("Contents/Helpers/rh").path
        func registrations(_ mac: Mac) -> Int { mac.runner.calls.filter { $0.executable.hasSuffix("/lsregister") }.count }
        let firstRun = try Mac(helper: helper, app: app); defer { firstRun.cleanUp() }
        await firstRun.model.refresh()
        await firstRun.model.restorePanelIfMissing()
        #expect(registrations(firstRun) == 0, "a first run is the person's Set Up")
        let mac = try Mac(helper: helper, app: app); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\n")
        await mac.model.refresh()
        #expect(mac.model.check(.panel)?.status == .warn)
        #expect(mac.model.panelKey == nil, "a key that does nothing is not shown")
        await mac.model.restorePanelIfMissing()
        await mac.model.restorePanelIfMissing()
        #expect(registrations(mac) == 1)
    }

    /// Apply is held to the files its card was drawn for: with no card drawn, nothing is made.
    @Test func applyWithNoCardDrawnMakesNothing() async throws {
        let mac = try Mac(); defer { mac.cleanUp() }
        try mac.writeConfig("[general]\nterminal = \"ghostty\"\nagents = [\"claude\"]\n")
        guard case .proposed(let proposal, _) = try service(mac).submit([.set("agent.claude.args", .strings(["--verbose"]))], actor: .mcp) else { Issue.record("not proposed"); return }
        await mac.model.refresh()
        await mac.model.approveProposal(proposal.id)
        #expect(!text(mac).contains("--verbose") && mac.model.proposalsWaiting == 1 && mac.model.notice == .proposalStale)
        #expect(mac.model.configPage?.proposals.first?.digest != nil, "the card is drawn now, to be looked at")
    }
}
