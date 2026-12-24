import Foundation

/// What a person asks an agent in their own words, for what is selected (docs/decisions/0051-ask-an-agent-from-the-panel.md).
public enum AgentRequest {
    /// An agent that can be asked, as the panel shows it.
    public struct Agent: Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        /// "Ask Claude Code".
        public var title: String
        public var icon: Icon?

        public init(id: String, name: String, title: String, icon: Icon? = nil) {
            self.id = id
            self.name = name
            self.title = title
            self.icon = icon
        }
    }

    /// The most items a request names, as for a preset. More are refused and never cut: the agent would work on fewer than were selected.
    public static let maxItems = AgentPreset.maxFilesLimit

    /// What was typed as one line. A line break, which a pasted text can have, would press Return in the terminal.
    public static func line(_ typed: String) -> String {
        typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Whether the text reads as a request and not as the name of an action that was mistyped: it has two words, or four characters of a script that puts no
    /// spaces between its words.
    public static func isSentence(_ typed: String) -> Bool {
        typed.split(whereSeparator: \.isWhitespace).count > 1 || typed.unicodeScalars.count(where: isWrittenWithoutSpaces) >= 4
    }

    private static func isWrittenWithoutSpaces(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0x20000...0x3FFFF: true // kana and Chinese characters
        case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF: true // Thai, Lao, Burmese, Khmer
        default: false
        }
    }
}

extension ActionRegistry {
    /// The enabled agents that take a first prompt, in the order of `general.agents`. None without a terminal that can run a command.
    public func agentsToAsk() -> [AgentRequest.Agent] {
        config.enabledAgents.compactMap { id in
            guard let agent = config.agent(id: id), config.promptRefusal(agent) == nil,
                  case .success = AgentLaunchResolution.resolve(agent: agent, hasVariant: true, explicit: nil, config: config, facts: facts).route else { return nil }
            return AgentRequest.Agent(id: id, name: agent.name, title: localizer.askAgent(agent.name), icon: icon(of: agent))
        }
    }
}

extension Planner {
    /// Opens the action panel to type a request in. What would refuse every request is refused here, before anything is typed.
    func askInPanel(ref: ActionRef, context: HereContext) throws -> LaunchPlan {
        let directory = try workingDirectory(for: context)
        let info = ActionRegistry(config: config, facts: facts).info(ref, context: context)
        if let refusal = info.unavailableMessage { throw PlanError.refused(refusal) }
        var target = context
        // The folder that was worked out: the panel does not know that a package was clicked in the sidebar.
        if context.items.isEmpty { target.container = directory }
        return LaunchPlan(action: ref.id, summary: "Ask an agent in \(directory.lastPathComponent)",
                          steps: [.run(NewInstance.launch(bundleID: AppIdentity.panelBundleID, arguments: PanelCall(target).arguments))])
    }

    /// Starts an agent with what the person asks, followed by a mention of each selected item: `claude 'Compare these @a.md @b.md'`. The one folder that is selected,
    /// or the one that is open, needs no mention, since the agent starts in it.
    ///
    /// The text is the person's and is typed as it is: braces are no placeholders, as they are in a preset. The agent keeps its permission prompts, as with a preset.
    public func plan(request: String, to agentID: String, in terminal: String? = nil, context named: HereContext) throws -> LaunchPlan {
        let context = try checked(named)
        guard let agent = config.agent(id: agentID) else { throw PlanError.unknownAgent(agentID, choices: config.allAgents.map(\.id)) }
        if let refusal = config.promptRefusal(agent) { throw PlanError.refused(refusal) }
        guard let promptArgument = agent.promptArgument else { throw PlanError.refused(.refusalPresetNoAgent) }
        let directory = try workingDirectory(for: context)
        // The person's own words first: their file names are not to blame for a backslash in them.
        if let problem = PresetTemplate.typingProblem(request) { throw PlanError.unsafeRequest(problem) }
        let items = context.items.filter { $0 != directory }
        guard items.count <= AgentRequest.maxItems else {
            throw PlanError.refused(.refusalRequestTooManyItems(String(items.count), String(AgentRequest.maxItems)))
        }
        let renderer = PathRenderer(facts: facts)
        let names = try items.map { item in
            switch renderer.named(item, relativeTo: directory) {
            case .success(let name): return name
            case .failure(let problem): throw PlanError.unsafeRequestItem(item.lastPathComponent, problem)
            }
        }
        let prompt = ([request] + names).joined(separator: " ")
        if let problem = PresetTemplate.typingProblem(prompt, limit: AgentPreset.maxExpandedPromptBytes) { throw PlanError.unsafeRequest(problem) }
        // As for a preset, and `start` would refuse it too, with the sentence about a preset.
        if config.bypassFlagTyped(by: agent) != nil || config.commandHidesBypassFlag(of: agent) { throw PlanError.refused(.refusalRequestPermissions(agent.name)) }
        let ref = ActionRef.agent(id: agentID, variant: nil, launcher: terminal.map { .terminal($0) })
        return try start(agent, with: prompt, as: promptArgument, terminal: terminal, summary: "with a request", directory: directory, ref: ref, context: context, notices: [])
    }
}
