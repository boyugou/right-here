import Foundation
import RightHereCore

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
}
