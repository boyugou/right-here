import AppKit
import FinderSync
import Observation
import RightHereCore
import RightHereKit

/// The selection in the window, what can be done with it, and what the person set.
@MainActor @Observable
final class StoreModel {
    /// What the window asks of the Mac around it, so that a test or a preview can have its own.
    struct Surroundings {
        var library = StoreLibrary.shared
        var folders = StoreFolders(library: .shared)
        var defaults = UserDefaults.standard
        var facts: any SystemFacts = LiveSystemFacts()
        var localizer = Localizer.system.isolatingNames()
        /// Every app that can be shown, hidden ones too.
        var destinations: (StoreSettings) -> [StoreDestination] = { settings in
            StoreDestination.installed(settings: settings, facts: LiveSystemFacts(), localizer: Localizer.system.isolatingNames(), includingHidden: true)
        }
        var agents: () -> [StoreAgent] = StoreAgent.installed
        var isExtensionEnabled: () -> Bool = { FIFinderSyncController.isExtensionEnabled }
        var copy: (String) -> Bool = { text in
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.setString(text, forType: .string)
        }
        var openPage: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    }

    /// The button that shows a check mark, since what it copied is on the clipboard.
    enum Copied { case path, link }

    enum SettingsPane: Hashable { case apps, templates, folders }
    var settingsPane = SettingsPane.apps

    @ObservationIgnored let around: Surroundings
    var l10n: Localizer { around.localizer }

    private(set) var urls: [URL] = []
    /// Whether the first selected item is in a git repository. Finding `.git` above it needs no permission.
    private(set) var isInRepository = false
    private(set) var settings: StoreSettings
    private(set) var destinations: [StoreDestination] = []
    private(set) var agents: [StoreAgent] = []
    /// The folders the person let the edition open.
    private(set) var folders: [URL] = []
    private(set) var isExtensionEnabled = false
    private(set) var isBusy = false
    private(set) var copied: Copied?
    /// The paths in the chosen form, or why they cannot be copied in it.
    private(set) var pathText: String?
    private(set) var pathRefusal: String?
    var request = "" { didSet { requestProblem = nil } }
    private(set) var requestProblem: String?
    var failure: String?
    /// The Finder menu's "Ask an Agent…": the cursor belongs in the field for the request.
    var wantsRequestField = false
    var pendingNewFile: StoreNewFileRequest?
    /// The folder that has to be chosen before something can go on.
    var neededAccess: FolderAccess?

    struct FolderAccess: Equatable {
        enum Purpose: Equatable {
            /// Read the repository in `folder`, for a link.
            case link(ActionRef)
            /// Open the selection, with `folder` in it, in the app with this id.
            case open(String)
            /// Nothing yet: the person chooses ahead of the first action, or adds one in the settings.
            case later
        }

        let purpose: Purpose
        /// What the chosen folder has to be, or to have in it.
        let folder: URL?
        /// Where the panel starts.
        let start: URL
        /// The selection a pending action was made for. A service can replace it while the sheet is open.
        var selection: [URL]?
    }

    var format: StorePathFormat {
        didSet {
            around.defaults.set(format.rawValue, forKey: "copyPathFormat")
            describePaths()
        }
    }

    @ObservationIgnored private var scoped: [URL] = []
    @ObservationIgnored private var arriving: [URL] = []
    @ObservationIgnored private var arrival: Task<Void, Never>?

    init(_ around: Surroundings = Surroundings()) {
        self.around = around
        settings = around.library.settings()
        format = around.defaults.string(forKey: "copyPathFormat").flatMap(StorePathFormat.init(rawValue:)) ?? .absolute
        refresh()
    }

    // MARK: What is installed

    func refresh() {
        destinations = around.destinations(settings)
        agents = around.agents()
        folders = around.folders.all
        isExtensionEnabled = around.isExtensionEnabled()
    }

    /// The Finder menu is there, and what it opens in other apps is still closed to it.
    var needsFolder: Bool { isExtensionEnabled && folders.isEmpty }

    var shownDestinations: [StoreDestination] { destinations.filter { !settings.hidden.contains($0.id) } }

    /// The apps for the selection, with the two that have a line of their own in the Finder menu first.
    var available: [StoreDestination] {
        let shown = shownDestinations
        let first = [StoreMenu.defaultTerminal(settings, shown), StoreMenu.defaultEditor(settings, shown)].compactMap { $0?.id }
        let usable = shown.filter { $0.accepts(urls) }
        return first.compactMap { id in usable.first { $0.id == id } } + usable.filter { !first.contains($0.id) }
    }

    var shownAgents: [StoreAgent] { agents.filter { !settings.hidden.contains($0.id) } }
    /// The agent that was asked last, else the first.
    var agent: StoreAgent? { shownAgents.first { $0.id == settings.agent } ?? shownAgents.first }

    // MARK: The selection

    /// A link or a file that macOS hands to the app: from the Finder menu, a service, or the Dock.
    func open(_ url: URL) {
        if url.isFileURL { return arrive(url) }
        switch StoreRequest(url: url) {
        case .newFile(let request): pendingNewFile = request
        case .handover(let id): around.library.take(id).map(take)
        case .window, nil: break
        }
    }

    private func take(_ handover: StoreHandover) {
        guard select(handover.items, holding: []) else { return }
        switch handover.purpose {
        case .window: break
        case .ask: wantsRequestField = true
        case .open(let id): destinations.first { $0.id == id }.map { open(in: $0) }
        }
    }

    /// The files of one selection arrive one by one.
    private func arrive(_ url: URL) {
        arriving.append(url)
        arrival?.cancel()
        arrival = Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let items = arriving
            arriving = []
            _ = select(items, holding: [])
        }
    }

    /// - Parameter scopes: The items whose access was started for this selection. It ends with the selection.
    @discardableResult
    func select(_ items: [URL], holding scopes: [URL]) -> Bool {
        guard !isBusy, !items.isEmpty, items.allSatisfy(\.isLocalStoreItem) else {
            for url in scopes { url.stopAccessingSecurityScopedResource() }
            return false
        }
        release()
        scoped = scopes
        urls = items
        isInRepository = items.first.flatMap(around.facts.gitRoot) != nil
        requestProblem = nil
        describePaths()
        return true
    }

    func clear() {
        arrival?.cancel()
        arriving = []
        pendingNewFile = nil
        neededAccess = nil
        wantsRequestField = false
        release()
        urls = []
        isInRepository = false
        request = ""
        describePaths()
    }

    private func release() {
        for url in scoped { url.stopAccessingSecurityScopedResource() }
        scoped = []
    }

    // MARK: Paths

    private func describePaths() {
        copied = nil
        pathText = format.text(for: urls, facts: around.facts)
        pathRefusal = format.refusal(for: urls, facts: around.facts).map { l10n.render($0.escapingValues(), isolatingValues: true) }
    }

    func copyPaths() {
        guard let pathText else { return }
        finishCopy(pathText, as: .path)
    }

    private func finishCopy(_ text: String, as what: Copied) {
        copied = around.copy(text) ? what : nil
        if copied == nil { NSSound.beep() }
    }

    // MARK: Apps and agents

    /// - Parameter granted: Whether the person has just chosen a folder for it. An item that stays closed then is not asked about again.
    func open(in destination: StoreDestination, granted: Bool = false) {
        perform { [urls, around] in
            do {
                try await destination.open(urls, with: around.folders)
            } catch let closed as StoreFolders.Closed where !granted {
                guard self.urls == urls else { return }
                self.neededAccess = FolderAccess(purpose: .open(destination.id), folder: closed.item,
                                                 start: StoreFolders.suggestion(for: closed.item), selection: urls)
            } catch {
                self.failure = self.l10n.describe(error)
            }
        }
    }

    func ask() {
        guard let agent else { return }
        perform { [urls, request] in
            do {
                try await agent.ask(request, about: urls)
                self.request = ""
                if self.settings.agent != agent.id { self.change { $0.agent = agent.id } }
            } catch {
                self.requestProblem = self.l10n.describe(error)
            }
        }
    }

    private func perform(_ work: @escaping @MainActor () async -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            await work()
            isBusy = false
        }
    }

    // MARK: Repositories

    var canMakeLink: Bool { isInRepository && !isBusy }

    /// Copies the link of the selected items to the web, or opens the page of the one that is selected.
    /// - Parameter granted: The folder the person has just chosen for it. A folder in it that still cannot be read is not asked for again.
    func makeLink(_ action: ActionRef, granted: URL? = nil) {
        let items = urls
        let (folders, facts, localizer) = (around.folders, around.facts, l10n)
        perform {
            do {
                // A repository can have thousands of commits to look through, and the window goes on meanwhile.
                let steps = try await Task.detached {
                    try folders.whileOpen {
                        let states = try RepositoryFiles.read(items: items, facts: facts)
                        return try Planner(facts: facts, localizer: localizer, repositories: states).plan(action, context: HereContext(origin: .items, items: items)).steps
                    }
                }.value
                guard self.urls == items else { return }
                for step in steps {
                    switch step {
                    case .copyToPasteboard(let text): self.finishCopy(text, as: .link)
                    case .openURL(let page): if let url = URL(string: page), !self.around.openPage(url) { NSSound.beep() }
                    default: break
                    }
                }
            } catch let needed as RepositoryFiles.NeedsAccess {
                guard self.urls == items else { return }
                if let granted, StoreFolders.contains(granted, needed.folder) {
                    self.failure = localizer.render(.refusalRepositoryGitFailed(needed.folder.lastPathComponent), isolatingValues: true)
                } else {
                    self.neededAccess = FolderAccess(purpose: .link(action), folder: needed.folder, start: needed.folder, selection: items)
                }
            } catch {
                self.failure = localizer.describe(error)
            }
        }
    }

    // MARK: Folders

    func chooseFolder() {
        let home = around.facts.homeDirectory
        neededAccess = FolderAccess(purpose: .later, folder: nil, start: home)
    }

    /// - Parameter folder: What the person chose for `access`; `nil` when they cancelled.
    func grant(_ folder: URL?, for access: FolderAccess) {
        guard let folder else { return }
        if let selection = access.selection, selection != urls { return }
        if let needed = access.folder, !StoreFolders.contains(folder, needed) {
            failure = l10n.render(.storeOtherFolder(needed.lastPathComponent), isolatingValues: true)
            return
        }
        do {
            try around.folders.add(folder)
            folders = around.folders.all
            switch access.purpose {
            case .link(let action): makeLink(action, granted: folder)
            case .open(let id): destinations.first { $0.id == id }.map { open(in: $0, granted: true) }
            case .later: break
            }
        } catch {
            failure = l10n.describe(error)
        }
    }

    func forget(_ folder: URL) {
        do {
            try around.folders.remove(folder)
            folders = around.folders.all
        } catch {
            failure = l10n.describe(error)
        }
    }

    // MARK: New files

    func document(_ id: String) throws -> StoreDocument? {
        try StoreDocument(id: id, settings: settings, library: around.library, localizer: l10n)
    }

    // MARK: Settings

    /// - Returns: Whether the settings are as `edit` left them. When they cannot be saved, they stay as they were.
    @discardableResult
    func change(_ edit: (inout StoreSettings) -> Void) -> Bool {
        var changed = settings
        edit(&changed)
        guard changed != settings else { return true }
        do {
            try around.library.save(changed)
            settings = changed
            return true
        } catch {
            failure = l10n.describe(error)
            return false
        }
    }

    func setHidden(_ hidden: Bool, _ id: String) {
        change {
            $0.hidden.removeAll { $0 == id }
            if hidden { $0.hidden.append(id) }
        }
    }

    func addApp(_ application: URL) {
        guard let bundle = Bundle(url: application), let id = bundle.bundleIdentifier else { return }
        let known = destinations.first {
            $0.bundleID.caseInsensitiveCompare(id) == .orderedSame || $0.application.resolvingSymlinksInPath() == application.resolvingSymlinksInPath()
        }
        if let known { return setHidden(false, known.id) }
        if let saved = settings.apps.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
            setHidden(false, saved.id)
            return refresh()
        }
        let name = FileManager.default.displayName(atPath: application.path)
        change { $0.apps.append(.init(id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)) }
        destinations = around.destinations(settings)
    }

    func removeApp(_ id: String) {
        change {
            $0.apps.removeAll { $0.id == id }
            $0.hidden.removeAll { $0 == id }
            if $0.terminal == id { $0.terminal = nil }
            if $0.editor == id { $0.editor = nil }
        }
        destinations = around.destinations(settings)
    }

    func addTemplates(_ files: [URL]) {
        do {
            for file in files {
                let template = try around.library.addTemplate(file)
                guard change({ $0.templates.append(template) }) else { return try around.library.removeTemplate(template) }
            }
        } catch {
            failure = l10n.describe(error)
        }
    }

    func removeTemplate(_ template: StoreSettings.Template) {
        guard change({ $0.templates.removeAll { $0.id == template.id } }) else { return }
        try? around.library.removeTemplate(template)
    }
}
