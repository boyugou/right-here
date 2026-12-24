import Foundation
import RightHereCore

extension ConfigService {
    // MARK: Reading

    /// The text of the file of `target` as a document, to look things up in. The shared file has to be there; the machine's own may be missing, which is an empty one.
    public func document(of target: ConfigTarget = .shared) throws -> ConfigDocument {
        let shared = try sharedText()
        if target == .shared { return ConfigDocument(shared) }
        return ConfigDocument(try localText() ?? "", validation: .overlay(over: shared))
    }

    /// What one file of the config writes for a setting. `rh config get` and the MCP server's `right_here_config_get` say this.
    public struct Reading: Codable, Sendable, Equatable {
        public var key: String
        public var file: String
        public var isSet: Bool
        /// The value of a `key = value` line, as the file writes it.
        public var value: String?
        /// For a table: its keys.
        public var keys: [String]?
        /// For a list of tables: the ids of its entries, in order (`null` for one without).
        public var entries: [String?]?
        /// The name of the other of the two files, when that one sets this too. This Mac's own file is laid over the shared one, so without this a setting that only `config.local.toml` has
        /// reads as one that nobody set.
        public var alsoSetIn: String?
    }

    public func reading(_ key: String, in target: ConfigTarget = .shared) throws -> Reading {
        _ = try ConfigDocument.node(at: key)
        let document = try document(of: target)
        let value = document.rawValue(at: key)
        var found = Reading(key: key, file: file(of: target).path, isSet: value != nil, value: value)
        // A table or a list of tables is set though it is no `key = value` line.
        switch value == nil ? document.written(at: key) : nil {
        case .table(let keys)?: (found.isSet, found.keys) = (true, keys)
        case .entries(let ids)?: (found.isSet, found.entries) = (true, ids)
        case nil: break
        }
        // A place in a list (`preset.1.title`) is another entry in the other file. One that cannot be read is not said to set anything.
        let other: ConfigTarget = target == .shared ? .local : .shared
        if Self.entryPlace(of: key) == nil, let document = try? self.document(of: other), document.rawValue(at: key) != nil || document.written(at: key) != nil {
            found.alsoSetIn = file(of: other).lastPathComponent
        }
        return found
    }

    /// What a file of the config holds, for an editor of its text: the text, and the digest to hand back with `apply(... unchangedSince:)`.
    public struct ConfigText: Sendable, Equatable {
        public var text: String
        public var digest: String
        public var exists: Bool

        public init(text: String, digest: String, exists: Bool) {
            self.text = text
            self.digest = digest
            self.exists = exists
        }
    }

    /// The text of a file of the config as it is now. The machine's own file may be missing, which is an empty text; the shared one has to be there (`noConfig`).
    public func text(of target: ConfigTarget = .shared) throws -> ConfigText {
        let shared = try sharedText()
        if target == .shared { return ConfigText(text: shared, digest: ConfigHistory.digest(shared), exists: true) }
        let local = try localText()
        return ConfigText(text: local ?? "", digest: ConfigHistory.digest(local ?? ""), exists: local != nil)
    }

    /// How a text for the file of `target` is read, for an editor that shows what is wrong with it as it is typed: the shared file on its own, the machine's own laid over the
    /// shared one as it is now.
    public func validation(for target: ConfigTarget = .shared) throws -> ConfigDocument.Validation {
        target == .shared ? .standalone : .overlay(over: try sharedText())
    }

    /// The file that decides a setting on this Mac: the machine's own file when it sets the key, else the shared one. An edit made there is the one that is seen here.
    /// - Parameter anchor: A key that the table of `path` stands on: the command of an agent of one's own is in the file that makes its table, and a key that goes to the other file
    ///   makes a table there that has no name or command. When this Mac's own file does not write `path` itself but does write the anchor, the key goes there with it.
    public func owner(of path: String, anchor: String? = nil) -> ConfigTarget {
        guard let text = try? localText() else { return .shared }
        let document = ConfigDocument(text)
        if document.rawValue(at: path) != nil { return .local }
        if let anchor, document.rawValue(at: anchor) != nil { return .local }
        return .shared
    }

    /// Where each entry of a list of tables (`preset`, `agent.claude.variant`) that the config shows is written, by its id: the file that holds the entry the config uses (this Mac's own when it
    /// writes it, else the shared one) and its place among the entries of that file, which is what an edit of one of its fields names it by. The merge of the two files says which entry that is
    /// (`ConfigLoadResult.entryOrigins`), so an entry that the other file replaces, that this Mac turns off, or that the config leaves out has no place here: the window edits what it shows. An
    /// entry that the file does not write at that place as a table of an array of tables with that id (an inline array, say) cannot be edited by place and has none either.
    /// - Parameter loaded: The config as it was just read; read again when it is not given.
    public func entryLocations(of table: String, in loaded: ConfigLoadResult? = nil) -> [String: EntryLocation] {
        // An entry the config refused has no place: the row of that id is the built-in preset or start option that stands in for it, and a change of the row is not one of the entry.
        let origins = (loaded ?? ConfigStore.load(paths: paths, withOrigins: true).result).usedOrigins(of: table)
        var found: [String: EntryLocation] = [:]
        var written: [ConfigTarget: [String?]] = [:]
        for origin in origins {
            guard let id = origin.id, found[id] == nil else { continue }
            if written[origin.target] == nil { written[origin.target] = (try? document(of: origin.target))?.entryIDs(in: table) ?? [] }
            guard let ids = written[origin.target], ids.indices.contains(origin.position - 1), ids[origin.position - 1] == id else { continue }
            found[id] = EntryLocation(target: origin.target, position: origin.position)
        }
        return found
    }

    /// Every id that an entry of a list of tables has or could be mistaken for: those of both files whether or not the config shows them (an entry it left out for an error, or that this Mac
    /// turns off, still has its id) and those this Mac's `disabled` names. A new entry takes none of them.
    public func entryIDsInUse(of table: String) -> Set<String> {
        var ids = Set<String>()
        for target in [ConfigTarget.shared, .local] {
            guard let document = try? document(of: target) else { continue }
            ids.formUnion(document.entryIDs(in: table).compactMap { $0 })
            ids.formUnion(document.parsedEntryIDs(in: table))
            if target == .local, let disabled = (try? document.elements(of: "disabled")) ?? nil { ids.formUnion(disabled) }
        }
        ids.formUnion((ConfigStore.load(paths: paths, withOrigins: true).result.entryOrigins[table] ?? []).compactMap(\.id))
        return ids
    }

    /// Every id that an app, a new-file template or an agent has, or could be mistaken for: those the files mention (`entryIDsInUse`, `agentIDsInUse`) and those that come with Right Here. `disabled` in
    /// this Mac's own file is one list of ids for the three kinds, so a new entry of one kind that takes an id of another would be turned off with it.
    public func disableableIDsInUse() -> Set<String> {
        entryIDsInUse(of: "app").union(entryIDsInUse(of: "new_file.template")).union(agentIDsInUse())
            .union(KnownApps.all.map(\.id)).union(NewFileTemplate.builtIn.map(\.id)).union(KnownAgents.all.map(\.id))
    }

    /// The apps the files offer, by bundle identifier in lower case, whether or not this Mac turns them off or the window has read them: the built-in ones, and those of the merged config and of the
    /// shared file alone. A new app is not made from an application that is among them.
    public func appsAvailable() -> [String: String] {
        var found: [String: String] = [:]
        let loaded = ConfigStore.load(paths: paths).config
        for app in KnownApps.all + loaded.allApps + ConfigStore.sharedConfig(paths: paths).apps {
            for bundleID in app.bundleIDs where found[bundleID.lowercased()] == nil { found[bundleID.lowercased()] = app.name }
        }
        return found
    }

    /// The ids of the entries that a file writes and the config does not show (an entry this Mac drops: its preset names an agent that it turns off).
    public func hiddenEntryIDs(of table: String, in target: ConfigTarget, loaded: ConfigLoadResult) -> Set<String> {
        let shown = Set((loaded.entryOrigins[table] ?? []).compactMap(\.id))
        return ((try? document(of: target))?.parsedEntryIDs(in: table) ?? []).subtracting(shown)
    }

    public func presetEntries(in loaded: ConfigLoadResult? = nil) -> [String: PresetRowState.Entry] { entryLocations(of: "preset", in: loaded) }

    public func presetIDsInUse() -> Set<String> { entryIDsInUse(of: "preset") }

    /// Every id of an agent that a file of the config mentions: a table (whether or not this Mac's own file turns the agent off) and an id that file disables. A new agent takes none of them.
    public func agentIDsInUse() -> Set<String> {
        var ids = Set<String>()
        if let shared = try? sharedText() { ids.formUnion(ConfigDocument(shared).tableIDs(of: "agent")) }
        if let local = (try? localText()) ?? nil {
            let document = ConfigDocument(local)
            ids.formUnion(document.tableIDs(of: "agent"))
            if let disabled = (try? document.elements(of: "disabled")) ?? nil { ids.formUnion(disabled) }
        }
        return ids
    }

    /// What the file that decides the list of text `key` on this Mac writes for it: the items in order, or `nil` when it does not write the list (or does not read). A window that
    /// changes the list by place holds the change to this, so that something that changed the file meanwhile is not mistaken for what was shown.
    public func listed(_ key: String) -> [String]? {
        listed(key, in: owner(of: key))
    }

    /// The same for the file that holds an entry of a list of tables, whose fields it is the one to ask.
    public func listed(_ key: String, in target: ConfigTarget) -> [String]? {
        (try? document(of: target).elements(of: key)) ?? nil
    }

    /// What the file that holds each start option of `agent` writes for its `arguments`, by the id of the start option (`entries` says where each is).
    public func variantArguments(of agent: String, entries: [String: EntryLocation]) -> [String: [String]] {
        var found: [String: [String]] = [:]
        for (id, entry) in entries {
            if let items = listed("\(AgentVariants.table(of: agent)).\(entry.position).arguments", in: entry.target) { found[id] = items }
        }
        return found
    }

    /// The changes a request asks for, on the file as it is now. For looking: a change is made with `apply(_ request:)` or `submit(_ request:)`, which look at the file under the lock, so that
    /// an item named in the request is the item that is there when the change is made.
    public func operations(for request: ConfigRequest, target: ConfigTarget = .shared) throws -> [ConfigOperation] {
        let merged = ConfigStore.load(paths: paths).config
        let seeds: (String) -> [ConfigOperation] = { key in
            // The built-in templates go out with the first template of a config that defines none, as the window writes them out: the config would otherwise lose them on every Mac.
            key == "new_file.template" && !merged.newFile.definesTemplates ? NewFileOptions.builtInEntries(localizer: merged.localizer) : []
        }
        return try request.operations(in: try document(of: target), defaultList: defaultList(for: target, merged: merged), seedEntries: seeds)
    }

    /// The lists a request may change while the file it goes to does not write them, as they are for whoever reads that file: for the shared file, what another Mac gets from it alone (the
    /// default list of the shared file's own agents), and for this Mac's own file, the list this Mac shows (what the shared file writes, else the default), so that the first change adds to
    /// the list and does not replace it.
    private func defaultList(for target: ConfigTarget, merged: Config) -> (String) -> [String]? {
        if target == .local { return { ConfigDefaults.shown(for: $0, config: merged) } }
        let shared = ConfigStore.sharedConfig(paths: paths)
        return { ConfigDefaults.list(for: $0, config: shared) }
    }
}
