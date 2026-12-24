import Foundation
@testable import RightHereCore
import Testing

private let folder = "/Users/tester/code"

private func machine(panel: Bool = true, terminal: String = "com.mitchellh.ghostty") -> FakeSystemFacts {
    var applications = [terminal: URL(fileURLWithPath: "/Applications/T.app")]
    if panel { applications[AppIdentity.panelBundleID] = URL(fileURLWithPath: "/Applications/Right Here.app/Contents/Helpers/RightHerePanel.app") }
    return FakeSystemFacts(directories: [folder, folder + "/docs"], files: Set((0...60).map { "\(folder)/\($0).md" } + [folder + "/it's a \"test\".md"]), applications: applications)
}

private func context(_ names: [String], _ origin: HereContext.Origin = .items) -> HereContext {
    HereContext(origin: origin, items: names.map { URL(fileURLWithPath: "\(folder)/\($0)") }, container: URL(fileURLWithPath: folder))
}

@Suite("Ask an Agent in the Finder menu")
struct AskActionTests {
    private let config = Config(enabledAgents: ["claude"])

    private func titles(_ config: Config, _ facts: FakeSystemFacts, _ context: HereContext) -> [String] {
        MenuBuilder(config: config, facts: facts).build(for: context).map(\.title)
    }

    @Test func itIsBelowTheAgents() throws {
        let shown = titles(config, machine(), context([], .container))
        let place = try #require(shown.firstIndex(of: "Ask an Agent…"))
        #expect(shown[place - 1] == "Claude Code Here")
    }

    @Test func itIsLeftOutWhereItWouldDoNothing() {
        #expect(!titles(Config(), machine(), context([])).contains("Ask an Agent…"), "no agent")
        #expect(!titles(config, machine(panel: false), context([])).contains("Ask an Agent…"), "macOS does not know the panel")
        #expect(!titles(config, machine(), context((0...50).map { "\($0).md" })).contains("Ask an Agent…"), "a request names 50 items")
        #expect(titles(config, machine(), context((1...50).map { "\($0).md" })).contains("Ask an Agent…"))
        #expect(!titles(config, machine(), context([], .panel)).contains("Ask an Agent…"), "the panel has a field for it")
        #expect(!titles(config, machine(terminal: "dev.warp.Warp-Stable"), context([])).contains("Ask an Agent…"), "Warp starts no agent")
    }

    @Test func itsAbsenceIsExplainedToWhoeverListedIt() {
        func isExplained(_ config: Config, _ facts: FakeSystemFacts, _ names: [String] = []) -> Bool {
            MenuBuilder(config: config, facts: facts).explain(for: context(names)).notes.contains { $0.entry == "Ask an Agent…" }
        }
        #expect(!isExplained(Config(), machine()), "the Agents group says it")
        #expect(!isExplained(config, machine(panel: false)), "the doctor's check of the panel says it")
        #expect(isExplained(config, machine(), (0...50).map { "\($0).md" }), "nothing else says it")
        var listed = Config()
        listed.menuItems = ["agents", "ask"]
        #expect(isExplained(listed, machine()))
    }

    @Test func thePanelGetsWhatIsSelected() throws {
        let selected = context(["it's a \"test\".md", "docs"])
        let plan = try Planner(config: config, facts: machine()).plan(.ask, context: selected)
        guard case .run(let step)? = plan.steps.first else { Issue.record("expected a program"); return }
        #expect(step.executable == "/usr/bin/open")
        #expect(step.arguments.prefix(4) == ["-n", "-b", AppIdentity.panelBundleID, "--args"])
        let call = try #require(PanelCall(arguments: Array(step.arguments.dropFirst(4))))
        #expect(call.items == selected.items.map(\.path) && call.folder == folder)
        #expect(!step.arguments.dropFirst(4).contains { $0.hasPrefix("/") }, "AppKit opens a path among the arguments as a document")
    }

    @Test func aFolderAloneIsTheFolderOfThePanel() throws {
        var facts = machine()
        facts.currentDirectory = URL(fileURLWithPath: folder)
        let plan = try Planner(config: config, facts: facts).plan(.ask, context: HereContext(origin: .cli))
        guard case .run(let step)? = plan.steps.first else { Issue.record("expected a program"); return }
        #expect(PanelCall(arguments: Array(step.arguments.dropFirst(4)))?.folder == folder)
    }

    @Test func aPackageOfTheSidebarIsAskedAboutInTheFolderAroundIt() throws {
        var facts = machine()
        facts.directories.insert(folder + "/Tool.app")
        facts.packages = [folder + "/Tool.app"]
        let plan = try Planner(config: config, facts: facts).plan(.ask, context: HereContext(origin: .sidebar, container: URL(fileURLWithPath: folder + "/Tool.app")))
        guard case .run(let step)? = plan.steps.first else { Issue.record("expected a program"); return }
        #expect(PanelCall(arguments: Array(step.arguments.dropFirst(4)))?.folder == folder, "the panel does not know that it was the sidebar")
    }

    @Test func whatEveryRequestWouldBeRefusedForIsSaidBeforeTyping() {
        let many = context((0...50).map { "\($0).md" })
        #expect(throws: PlanError.refused(.refusalRequestTooManyItems("51", "50"))) { try Planner(config: config, facts: machine()).plan(.ask, context: many) }
        #expect(throws: PlanError.refused(.refusalRequestNoAgent)) { try Planner(config: Config(), facts: machine()).plan(.ask, context: context([])) }
        #expect(throws: PlanError.pathNotFound(folder + "/gone.md")) { try Planner(config: config, facts: machine()).plan(.ask, context: context(["gone.md"])) }
        #expect(throws: PlanError.self) { try Planner(config: config, facts: machine(panel: false)).plan(.ask, context: context([])) }
    }

    @Test("Only what rh sends opens the panel for a request", arguments: [[], ["--ask"], ["--ask", "x"], ["--ask", "{}"], ["-psn_0_1"], ["--ask", "{\"items\":[]}", "more"]])
    func otherArguments(_ arguments: [String]) {
        #expect(PanelCall(arguments: arguments) == nil)
    }
}
