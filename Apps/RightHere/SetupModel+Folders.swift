import AppKit
import RightHereCore
import RightHereKit

extension SetupModel {
    /// Changes the folders only while no read of the state is running: a read that started before the change could finish after
    /// it and put the old list back. The buttons that do this are off meanwhile.
    func unpin(_ folder: String) async {
        guard !isWorking, !isRefreshing else { return }
        isWorking = true
        say(await actions.unpin(folder))
        isWorking = false
        await refreshFolders()
    }

    func pin(_ folder: String) async {
        guard !isWorking, !isRefreshing else { return }
        isWorking = true
        say(await actions.pin(folder))
        isWorking = false
        await refreshFolders()
    }

    /// Pins a folder the person chooses.
    func choosePinnedFolder() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = localizer.string(.appPinChooseMessage)
        panel.prompt = localizer.string(.appPin)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        await pin(folder.standardizedFileURL.path)
    }

    func clearRecents() async {
        guard !isWorking, !isRefreshing else { return }
        isWorking = true
        say(await actions.clearRecents())
        isWorking = false
        await refreshFolders()
    }

    func retryFolders() async {
        guard !isWorking, !isRefreshing else { return }
        isWorking = true
        defer { isWorking = false }
        say(nil)
        await refreshFolders()
    }

    func revealSavedFolders() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        say(await actions.revealSavedFolders())
    }
}
