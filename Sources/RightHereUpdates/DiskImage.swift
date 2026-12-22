import Foundation
import RightHereCore
import RightHereKit

/// A disk image whose signature was checked, opened read-only and out of sight at a folder of its own.
///
/// macOS 27 says of `hdiutil attach` that `diskutil image attach` takes its place, and an installed copy cannot learn a new command from an update that it cannot open: where
/// `hdiutil` does not do it, `diskutil` is asked.
struct DiskImage {
    let file: URL
    let mount: URL
    let runner: any ProcessRunner

    /// `false` when neither command opens the image.
    func attach() async -> Bool {
        // The signature covers every byte of the image, so its own checksum is not computed as well.
        if await succeeds("/usr/bin/hdiutil", ["attach", file.path, "-readonly", "-nobrowse", "-noautoopen", "-noverify", "-mountpoint", mount.path]) { return true }
        return await succeeds("/usr/sbin/diskutil", ["image", "attach", "--readOnly", "--nobrowse", "--mountPoint", mount.path, file.path])
    }

    /// A volume that was just read can be busy for a moment.
    func detach() async {
        for force in [false, false, true] {
            if await succeeds("/usr/bin/hdiutil", ["detach", mount.path] + (force ? ["-force"] : [])) { return }
            if await succeeds("/usr/sbin/diskutil", ["eject"] + (force ? ["force"] : []) + [mount.path]) { return }
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    private func succeeds(_ command: String, _ arguments: [String]) async -> Bool {
        (try? await runner.run(ProcessStep(executable: command, arguments: arguments), timeout: .seconds(60)))?.status == 0
    }
}
