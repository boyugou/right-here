import Foundation
import RightHereCore

/// One line of the Finder menu as the setup window draws it.
public struct MenuPreviewRow: Sendable, Equatable, Identifiable {
    /// Where the line is in the menu: `2` is the third entry, `2.0` the first entry of that entry's submenu. It is how a
    /// submenu is named in the set of open ones, and it stays the same while the menu does.
    public let id: String
    public let kind: MenuNode.Kind
    /// 0 in the menu itself, one more for each submenu above the line.
    public let level: Int
    public let title: String
    public let icon: Icon?
    /// A submenu with entries in it; only such a line can be opened.
    public let hasChildren: Bool
    public let isExpanded: Bool
}

/// The three Finder clicks represented in the setup window. The file names belong only to the example.
public enum MenuPreviewSample: String, CaseIterable, Sendable {
    case folder, oneFile, twoFiles

    fileprivate func context(folder: URL, files: [URL]) -> HereContext {
        switch self {
        case .folder: .finder(kind: .container, selected: [], targeted: folder)
        case .oneFile: .finder(kind: .items, selected: Array(files.prefix(1)), targeted: folder)
        case .twoFiles: .finder(kind: .items, selected: files, targeted: folder)
        }
    }
}

/// An example has a fixed folder and two ordinary files, and the Mac's actual installed applications. No example path is inspected.
private struct MenuSampleFacts: SystemFacts {
    let apps: CachingSystemFacts
    let homeDirectory: URL
    let files: [URL]
    init(apps: any SystemFacts) {
        self.apps = CachingSystemFacts(base: apps)
        let folder = URL(fileURLWithPath: "/Menu Preview", isDirectory: true)
        self.homeDirectory = folder
        files = ["Notes.txt", "Draft.txt"].map { folder.appendingPathComponent($0, isDirectory: false) }
    }

    var currentDirectory: URL { homeDirectory }
    var loginShell: String { apps.loginShell }
    func isDirectory(_ url: URL) -> Bool? {
        if url.path == homeDirectory.path { return true }
        return files.contains(where: { $0.path == url.path }) ? false : nil
    }
    func isPackage(_ url: URL) -> Bool { false }
    func fileExists(_ url: URL) -> Bool { isDirectory(url) != nil }
    func itemState(_ url: URL) -> ItemState { fileExists(url) ? .present : .missing }
    func onDiskPath(_ url: URL) -> String { url.path }
    func gitRoot(containing url: URL) -> URL? { nil }
    func applicationURL(bundleID: String) -> URL? { apps.applicationURL(bundleID: bundleID) }
    func displayName(bundleID: String) -> String? { apps.displayName(bundleID: bundleID) }
    func runsShellScripts(bundleID: String) -> Bool { apps.runsShellScripts(bundleID: bundleID) }
    func bundleVersion(bundleID: String) -> String? { apps.bundleVersion(bundleID: bundleID) }
    func applicationCopies(bundleID: String) -> [AppCopy] { apps.applicationCopies(bundleID: bundleID) }
    func isRunning(bundleID: String) -> Bool { apps.isRunning(bundleID: bundleID) }
    func environment(_ key: String) -> String? { apps.environment(key) }
}

public struct MenuExample: Equatable, Sendable {
    public let nodes: [MenuNode]
    public let editor: MenuEditorState?
}

/// The Finder menu as the setup window previews it, without Finder.
public enum MenuPreview {
    /// All examples share one config read and one cache of installed apps. A config file left out of that read cannot be previewed.
    public static func examples(_ config: ConfigLoadResult, facts: any SystemFacts, localizer: Localizer, separators: Bool,
                                editable: Bool, inFile: [String]?) -> [MenuPreviewSample: MenuExample] {
        guard !config.fileLeftOut else { return [:] }
        let machine = MenuSampleFacts(apps: facts)
        let builder = MenuBuilder(config: config.config, facts: machine, localizer: localizer)
        return Dictionary(uniqueKeysWithValues: MenuPreviewSample.allCases.map { sample in
            let context = sample.context(folder: machine.homeDirectory, files: machine.files)
            let menu = FinderMenuPresentation.nodes(builder.build(for: context), separators: separators)
            let editor = editable ? MenuEditor.state(config: config.config, facts: machine, localizer: localizer, context: context, inFile: inFile) : nil
            return (sample, MenuExample(nodes: menu, editor: editor))
        })
    }

    /// The disclosure path to a preset action includes its ancestors even when presets live inside More Agent Options.
    public static func presetSubmenus(_ nodes: [MenuNode]) -> Set<String> {
        var open = Set<String>()
        func visit(_ nodes: [MenuNode], parents: [String]) {
            for (index, node) in nodes.enumerated() {
                let path = parents + [String(index)]
                if node.kind == .submenu { visit(node.children, parents: path) }
                if let id = node.actionID, case .preset? = ActionRef(parsing: id) {
                    for length in 1..<path.count { open.insert(path.prefix(length).joined(separator: ".")) }
                }
            }
        }
        visit(nodes, parents: [])
        return open
    }

    /// The lines that can be seen: each entry in order, and after a submenu whose id is in `expanded` its own entries,
    /// one level deeper. An entry in a submenu that is shut stays out of sight whatever the set says about it.
    public static func rows(_ nodes: [MenuNode], expanded: Set<String> = []) -> [MenuPreviewRow] {
        var rows: [MenuPreviewRow] = []
        func append(_ nodes: [MenuNode], level: Int, path: [Int]) {
            for (index, node) in nodes.enumerated() {
                let position = path + [index]
                let id = position.map(String.init).joined(separator: ".")
                let hasChildren = node.kind == .submenu && !node.children.isEmpty
                let isExpanded = hasChildren && expanded.contains(id)
                rows.append(MenuPreviewRow(id: id, kind: node.kind, level: level, title: node.title, icon: node.icon, hasChildren: hasChildren, isExpanded: isExpanded))
                if isExpanded { append(node.children, level: level + 1, path: position) }
            }
        }
        append(nodes, level: 0, path: [])
        return rows
    }

    /// The positions of every submenu with entries in it, at any depth.
    public static func submenuIDs(_ nodes: [MenuNode]) -> Set<String> {
        var ids = Set<String>()
        func collect(_ nodes: [MenuNode], path: [Int]) {
            for (index, node) in nodes.enumerated() where node.kind == .submenu && !node.children.isEmpty {
                let position = path + [index]
                ids.insert(position.map(String.init).joined(separator: "."))
                collect(node.children, path: position)
            }
        }
        collect(nodes, path: [])
        return ids
    }

    /// Finder groups have distinct icons that survive translations and renamed titles. Match each sibling once so duplicates
    /// keep their order. A moved group stays open, while a different group at its old position starts closed.
    public static func keepingOpen(_ open: Set<String>, from previous: [MenuNode], in current: [MenuNode]) -> Set<String> {
        guard !open.isEmpty else { return [] }
        var kept = Set<String>()
        func match(_ old: [MenuNode], _ new: [MenuNode], oldPrefix: String, newPrefix: String) {
            var available = new.indices.filter { new[$0].kind == .submenu && !new[$0].children.isEmpty }
            for (index, node) in old.enumerated() where node.kind == .submenu && !node.children.isEmpty {
                guard let slot = available.firstIndex(where: {
                    let candidate = new[$0]
                    return node.icon == candidate.icon && (node.icon != nil || node.title == candidate.title)
                }) else { continue }
                let next = available.remove(at: slot)
                let oldPath = oldPrefix + String(index), newPath = newPrefix + String(next)
                if open.contains(oldPath) { kept.insert(newPath) }
                match(node.children, new[next].children, oldPrefix: oldPath + ".", newPrefix: newPath + ".")
            }
        }
        match(previous, current, oldPrefix: "", newPrefix: "")
        return kept
    }
}
