import Foundation

/// A request to an agent through its own link: the agent opens in the folder with the text filled in, and the person reads it there and sends it.
///
/// The store edition's sandbox can type nothing into a terminal, and all three links are documented to take a prompt (docs/decisions/0055).
public enum AgentLinkRequest {
    public enum Refusal: LocalizedFailure, Equatable {
        case nothingAsked
        case tooManyItems(Int)
        /// The agent's name, and how many characters its link takes.
        case tooLong(String, Int)
        /// The request has a character that cannot be seen.
        case misleading
        case item(String, MentionProblem)
        /// The app with this name did not open.
        case notOpened(String)

        public var sentences: [LocalizedMessage] {
            switch self {
            case .nothingAsked: [.refusalPromptEmpty]
            case .tooManyItems(let count): [.refusalRequestTooManyItems(String(count), String(AgentRequest.maxItems))]
            case .tooLong(let agent, let limit): [.storeRequestTooLong(agent, String(limit))]
            case .misleading: [.refusalPromptMisleadingCharacter]
            case .item(let name, let problem): [.refusalRequestItemName(name.jsonQuoted), problem.aboutAName]
            case .notOpened(let agent): [.storeNotOpened(agent)]
            }
        }
    }

    /// The link that asks `agent` for `request` about `items`, which are named relative to `directory`, where the agent starts. The folder itself needs no name.
    public static func url(_ link: AgentDescriptor.Link, of agent: String, asking request: String, about items: [URL], in directory: URL,
                           facts: any SystemFacts) -> Result<URL, Refusal> {
        let request = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return .failure(.nothingAsked) }
        let lines = request.components(separatedBy: .newlines)
        guard !lines.contains(where: { ShellQuoting.containsControlCharacter($0.replacingOccurrences(of: "\t", with: " ")) || $0.hasMisleadingCharacter() }) else {
            return .failure(.misleading)
        }
        let items = items.map(\.lexicallyNormalized).filter { $0 != directory.lexicallyNormalized }
        guard items.count <= AgentRequest.maxItems else { return .failure(.tooManyItems(items.count)) }
        let renderer = PathRenderer(facts: facts)
        var names: [String] = []
        for item in items {
            switch renderer.named(item, relativeTo: directory) {
            case .success(let name): names.append(name)
            case .failure(let problem): return .failure(.item(item.lastPathComponent, problem))
            }
        }
        let prompt = ([lines.joined(separator: "\n")] + names).joined(separator: " ")
        if let limit = link.promptLimit, prompt.count > limit { return .failure(.tooLong(agent, limit)) }
        guard link.promptParameter != nil, let url = URL(string: Planner.expand(link, directory: directory, prompt: prompt)) else { return .failure(.notOpened(agent)) }
        return .success(url)
    }
}
