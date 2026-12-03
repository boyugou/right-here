import AppKit
import RightHereCore
import RightHereKit

extension SetupModel {
    /// Lists the worktrees of the repository the tab shows. A repository chosen meanwhile has its own list coming; this one is dropped.
    func refreshWorktrees() async {
        guard !isRemovingWorktree else { return }
        await loadWorktrees()
    }

    private func loadWorktrees() async {
        #if PREVIEW
        if previewIsSimulated { return }
        #endif
        worktreeRequest += 1
        let request = worktreeRequest
        guard let repository else {
            worktrees = .idle
            return
        }
        worktrees = .loading
        let listing = await browser.list(in: repository)
        // Newer than this listing: a later request, or a repository chosen meanwhile.
        guard request == worktreeRequest, self.repository == repository else { return }
        worktrees = listing
    }

    /// Lets the person pick a folder; the git repository it is in is the one the worktrees tab lists.
    func chooseRepository() async {
        guard !isWorking, pendingIgnoredRemoval == nil else { return }
        isWorking = true
        defer { isWorking = false }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = localizer.string(.appChooseFolderMessage)
        panel.prompt = localizer.string(.appChooseFolderPrompt)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        guard let root = await actions.repository(containing: folder) else {
            say(.notARepository(PathDisplay.abbreviatingHome(folder.path, home: homePath)))
            return
        }
        showRepository(root)
    }

    func selectRepository(_ root: URL) {
        guard !isWorking, pendingIgnoredRemoval == nil else { return }
        showRepository(root)
    }

    private func showRepository(_ root: URL) {
        chosenRepository = root
        if !chosenRepositories.contains(where: { $0.path == root.path }) { chosenRepositories.append(root) }
        say(nil)
        // The new heading must never be paired with the previous repository's actionable rows, even before this Task starts.
        worktreeRequest += 1
        worktrees = .loading
        Task {
            guard repository == root else { return }
            await refreshWorktrees()
        }
    }

    func removalRequest(for row: WorktreeRow) -> WorktreeRemovalRequest? {
        guard !isWorking, pendingIgnoredRemoval == nil, let repository, case .loaded(let rows) = worktrees,
              row.canBeRemoved, rows.contains(row) else { return nil }
        return WorktreeRemovalRequest(row: row, repository: repository)
    }

    /// A yes is for the repository and row the question named. Git refuses uncommitted work; the branch stays.
    func remove(_ request: WorktreeRemovalRequest) async {
        guard !isWorking, pendingIgnoredRemoval == nil else { return }
        await performRemoval(request, ignoredAgreed: [])
    }

    private func performRemoval(_ request: WorktreeRemovalRequest, ignoredAgreed: [String]) async {
        isWorking = true
        isRemovingWorktree = true
        worktreeRequest += 1
        defer { isWorking = false; isRemovingWorktree = false }
        say(nil)
        let result = await browser.remove(request.row, in: request.repository, ignoredAgreed: ignoredAgreed)
        var ignored: PendingIgnoredRemoval?
        switch result {
        case .worktreeRemoved(let path):
            say(.worktreeRemoved(PathDisplay.abbreviatingHome(path, home: homePath)))
        case .worktreeHasIgnoredFiles(_, let files):
            ignored = PendingIgnoredRemoval(request: request, files: files)
        default:
            say(result)
        }
        await loadWorktrees()
        // Do not show a second question whose Yes would still be disabled by the final read of the first attempt.
        pendingIgnoredRemoval = ignored
    }

    /// The person agreed to lose the files the second question named: the worktree is removed with them, and with nothing else that git ignores.
    func confirmIgnoredRemoval(_ held: PendingIgnoredRemoval) async {
        guard !isWorking else { return }
        pendingIgnoredRemoval = nil
        await performRemoval(held.request, ignoredAgreed: held.files)
    }

    func cancelIgnoredRemoval() {
        pendingIgnoredRemoval = nil
    }

    func applyWorktreeFolders(_ loaded: FolderSnapshot) {
        let previousRepository = repository
        folders = loaded
        // A refresh of saved folders can change the inferred repository without a manual selection.
        if repository != previousRepository {
            worktreeRequest += 1
            worktrees = repository == nil ? .idle : .loading
        }
    }
}
