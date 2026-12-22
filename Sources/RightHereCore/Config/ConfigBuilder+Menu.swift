import Foundation

/// `[menu]`, `[open_with]`, `[services]` and `[copy_path]`, and the check that the action ids they list name something.
extension ConfigBuilder {
    func readMenu(_ root: ConfigReader, into config: inout Config) {
        guard let menu = root.subtable("menu") else { return }
        menu.checkKnownKeys()
        config.menuItems = menu.stringArray("items")
        if let items = config.menuItems, items.count > 256 {
            sink.warning(["menu", "items"], "the list has \(items.count) entries; the menu takes the first 256")
            config.menuItems = Array(items.prefix(256))
        }
        if config.menuItems?.contains(where: { $0 != "-" }) == false {
            sink.warning(["menu", "items"], "the list has no entries, so the Finder menu will be empty; remove the key to use the default menu")
        }
        for entry in config.menuItems ?? [] where entry != "-" && !MenuBuilder.groups.contains(entry) && ActionRef(parsing: entry) == nil {
            sink.warning(["menu", "items"], "\"\(entry)\" is neither a menu group nor an action id",
                         suggestion: Suggestion.didYouMean(entry, in: Array(MenuBuilder.groups)))
        }
        // An entry twice is two lines of the menu that do the same: `rh config add menu.items open-editor` on a default menu does that, since the default has it.
        var seen = Set<String>()
        for entry in config.menuItems ?? [] where entry != "-" && !seen.insert(entry).inserted {
            sink.warning(["menu", "items"], "\"\(entry)\" is listed twice, so the menu shows it twice; take one out with `rh config remove menu.items \(entry)`")
        }
    }

    /// Runs after the apps are read: the list names apps by their ids.
    func readOpenWith(_ root: ConfigReader, into config: inout Config) {
        guard let table = root.subtable("open_with") else { return }
        table.checkKnownKeys()
        guard let hidden = table.stringArray("hidden") else { return }
        // A built-in app that this Mac turns off with `disabled` is still the name of an app.
        let known = config.allApps.map { ($0.id, $0.name) } + KnownApps.all.map { ($0.id, $0.name) }
        for (index, id) in hidden.enumerated() where !known.contains(where: { $0.0 == id }) {
            sink.warning(["open_with", "hidden", String(index + 1)], "no app \"\(id)\"", suggestion: Suggestion.didYouMean(id, in: known))
        }
        config.openWith = Config.OpenWithSettings(hidden: hidden, writesHidden: true)
    }

    func readServices(_ root: ConfigReader, into config: inout Config) {
        guard let services = root.subtable("services") else { return }
        services.checkKnownKeys()
        if let items = services.stringArray("items") {
            var seen = Set<String>()
            config.serviceItems = items.filter { item in
                guard ActionRef(parsing: item) != nil else {
                    sink.warning(["services", "items"], "\"\(item)\" is not an action id; see `rh docs actions`")
                    return false
                }
                // An action twice would be two Quick Actions of one name, and two rows of one id in the window.
                guard seen.insert(item).inserted else {
                    sink.warning(["services", "items"], "\"\(item)\" is listed twice; the second is ignored")
                    return false
                }
                return true
            }
            if let kept = config.serviceItems, kept.count > 256 {
                sink.warning(["services", "items"], "the list has \(kept.count) entries; the Quick Actions are made from the first 256")
                config.serviceItems = Array(kept.prefix(256))
            }
        }
    }

    func readCopyPath(_ root: ConfigReader, into config: inout Config) {
        guard let copyPath = root.subtable("copy_path") else { return }
        copyPath.checkKnownKeys()
        // An empty title is the default one: this Mac's own file can then give the default where config.toml names another title (and no entry has a title of nothing).
        if let title = copyPath.string("title"), !title.trimmingCharacters(in: .whitespaces).isEmpty, isPlainName(title, at: ["copy_path", "title"], noun: "title") {
            config.copyPathTitle = title
        }
        if let names = copyPath.stringArray("styles") {
            var seen = Set<String>()
            config.copyPathStyles = names.compactMap { name in
                guard seen.insert(name).inserted else {
                    sink.warning(["copy_path", "styles"], "\"\(name)\" is listed twice; the second is ignored")
                    return nil
                }
                if let style = PathStyle(rawValue: name) { return style }
                sink.error(["copy_path", "styles"], "unknown style \"\(name)\"; known styles: " + PathStyle.allCases.map(\.rawValue).joined(separator: ", "),
                           suggestion: Suggestion.didYouMean(name, in: PathStyle.allCases.map(\.rawValue)))
                return nil
            }
        }
    }

    /// An id can be well formed and still name nothing (an agent, terminal, app or template that is not defined);
    /// such an entry would just be left out of the menu without a word.
    func checkActionTargets(_ config: Config) {
        let agentIDs = (config.customAgents + KnownAgents.all).map(\.id)
        func check(_ entry: String, in path: [String]) {
            guard let ref = ActionRef(parsing: entry) else { return }
            var problem: (what: String, word: String, choices: [String])?
            switch ref {
            case .agent(let id, let variant, let launcher):
                if let agent = config.agent(id: id) {
                    if let variant, !agent.variants.contains(where: { $0.id == variant }) { problem = ("agent \"\(id)\" has no variant \"\(variant)\"", variant, agent.variants.map(\.id)) }
                    else if case .terminal(let terminal?) = launcher, config.app(id: terminal)?.role != .terminal { problem = ("no terminal \"\(terminal)\"", terminal, config.allApps.filter { $0.role == .terminal }.map(\.id)) }
                } else { problem = ("no agent \"\(id)\"", id, agentIDs) }
            case .openTerminal(let id?):
                if config.app(id: id)?.role != .terminal { problem = ("no terminal \"\(id)\"", id, config.allApps.filter { $0.role == .terminal }.map(\.id)) }
            case .openApp(let id):
                if config.app(id: id) == nil { problem = ("no app \"\(id)\"", id, config.allApps.map(\.id)) }
            case .preset(let id, let terminal):
                if config.preset(id: id) == nil { problem = ("no preset \"\(id)\"", id, config.presets.map(\.id)) }
                else if let terminal, config.app(id: terminal)?.role != .terminal { problem = ("no terminal \"\(terminal)\"", terminal, config.allApps.filter { $0.role == .terminal }.map(\.id)) }
            case .newFile(let id):
                if !config.newFile.templates.contains(where: { $0.id == id }) { problem = ("no new-file template \"\(id)\"", id, config.newFile.templates.map(\.id)) }
            default: break
            }
            guard let problem else { return }
            let word = problem.word
            sink.warning(path, "\"\(entry)\" names something that is not defined (\(problem.what)), so it is left out",
                         suggestion: Suggestion.didYouMean(word, in: problem.choices).map { Hint(text: $0.text, replacement: entry.replacingOccurrences(of: word, with: $0.replacement ?? word)) })
        }
        for entry in config.menuItems ?? [] where entry != "-" && !MenuBuilder.groups.contains(entry) { check(entry, in: ["menu", "items"]) }
        for entry in config.serviceItems ?? [] { check(entry, in: ["services", "items"]) }
    }
}
