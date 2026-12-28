# 0037. Two macOS editions share action logic and have independent app identities

Date: 2026-11-30. Status: accepted. Supersedes the proposal in [0007](0007-app-store-edition.md). What the store edition does
was widened on 2026-12-27 by [0055](0055-the-store-edition-does-more.md), which also measured that Finder grants its extension nothing: the row about opening items
below held only for folders that the sender could open itself.

Right Here (direct download) keeps its terminal and shell integrations. Right Here for Finder (store distribution)
has separate app and Finder extension targets, bundle identifiers and version numbers. Both can be installed.
The store app uses the system item picker, drag and drop and a save panel. Its extension uses the current Finder
selection. Both call the same store destinations, URL templates, quoting and document generators. Neither installs
an executable in the user's home. The signed store package contains no command-line helper or generated Services.

## What the evidence supports

| Action | Evidence and first store build |
| --- | --- |
| Copy paths | The Finder extension can write selected paths to the pasteboard itself. Both the window and Finder offer absolute paths, names, parent folders, shell-quoted paths, file URLs and Markdown links. The Markdown destination is a local file URL so a note can live outside the project. The shell format uses the same quoting and control-character refusal as the direct edition. |
| Open in an editor or Terminal | A sandboxed sender delivered a folder it could access to an explicitly named sandboxed receiver through NSWorkspace. The receiver read a marker inside it. We use the document-open API with installed editors and send Terminal only a revalidated ordinary folder. This experiment does not establish that every editor accepts every kind of document, or that every Finder location conveys the same grant. The main window also accepts items selected in the system panel. |
| Start an agent | The same sandbox-to-sandbox experiment delivered an application URL with escaped spaces and an ampersand intact. The actual machine had registered handlers for the Claude Code CLI link, Claude Desktop and Codex Desktop. The store builds reuse the direct edition's directory URL templates and explicitly target the corresponding handler. Individual app versions still determine the behavior after delivery. These routes do not select a CLI binary, pass arbitrary flags or select a terminal. |
| Run the full shell workflow | On this Mac the direct process could open the existing Finder runner for writing. With the store sandbox entitlements the same open returned EPERM. No bytes were changed. Apple documents this directory as read-only for a sandboxed application. Using a built-in script there as an unrestricted shell is incompatible with this model. A user-supplied script attachment is a different workflow. Specific vendor integrations and prompt-prefill APIs remain candidates. |
| Create documents | The window and Finder use the direct edition's five built-in templates. From a Finder click, the extension opens its own containing app with a template ID and suggested folder. The person confirms the destination through NSSavePanel. Only the panel result reaches exclusive file creation. |
| Repository links, worktrees and templates | A user-selected project folder can convey recursive access. A Git worktree may also need its shared Git directory and a destination outside the selection. Reads of Git metadata, Git operations and user-selected template folders need scoped implementations and separate real-world tests. No blanket sandbox prohibition has been established. |
| Configuration, Services, Shortcuts, CLI and MCP | Container preferences, an App Group, declared Services, App Intents and sandboxed helpers are possible designs. They have different storage and installation contracts from the direct edition's shared TOML, generated workflows, shell PATH and external MCP clients. They are outside the first store build. |

The routing experiment used two disposable, separately sandboxed apps and a synthetic project. A receiver hidden
inside an inaccessible private build directory produced a Launch Services permission error. We registered the
readable fixture and checked what it actually received, separately for a folder and for a vendor-style URL.
Finder right-clicks on iCloud Drive, Desktop and Documents, individual editor behavior and actual vendor UI
after link delivery belong in internal testing. A successful upload or opening request does not verify them.

On macOS 27.2.1, invoking `/usr/bin/git init` with NSTask inside a signed store sandbox failed at the
Xcode command-line shim: `xcrun: error: cannot be used within an App Sandbox.` In a separate test, Foundation
read HEAD and the loose branch ref from an accessible synthetic repository and recovered the exact commit that
Git reported outside the sandbox. This gives repository links a viable native starting point. Packed refs,
linked worktrees, remote resolution and access to repositories selected in Finder require additional coverage.

A second folder handoff on macOS 27.2.1 tested writing as well as reading. A disposable sender signed with
the store Finder extension's entitlements created a fixture folder inside its own container and opened it
in a separate receiver with NSWorkspace. The receiver, signed with the store app's entitlements, read the
marker and created a new file in the transferred folder. The two files matched byte for byte. This gives
a Finder-initiated New File action a candidate implementation. It still needs a test with a folder selected
by Finder itself, on a local volume and in iCloud Drive, since that folder's grant originates in Finder.

For build 3, two disposable apps signed with the production entitlements tested the Save dialog route on
macOS 27.2.1 without displaying a window. A minimal sender opened the receiver with the custom URL. For all
five templates the receiver's actual StoreDocument panel reported the expected filename, content type and
starting folder, including spaces, Unicode, an ampersand and a number sign. No file appeared in that folder.

Further runs used the production SwiftUI scene, workspace and Save panel code in a disposable
sandboxed host on the same Mac. Launch Services started the host with a Markdown request. A second
request arrived while its panel was open. The edited Markdown name survived the Excel request, and
cancelling the first panel opened the Excel panel in a different requested folder. The probe then
closed the workspace window. A PowerPoint request reached the same running process and presented
its panel for the original folder. All three cancellations left both folders empty.
The sender kept the host hidden. Visible window focus, real Finder context menus and iCloud provider
behavior still need a desktop check (see [Manual checks](../development/MANUAL_CHECKS.md#13-the-app-store-edition)).

On macOS 27.2.1 with TestFlight build 4, a Finder click on a Markdown test file cold-launched
the app. The standalone Save panel showed the enclosing folder, but the workspace window covered
its lower half. Build 5 holds a request until its own SwiftUI window is available and presents all
file panels as sheets on that window. In a signed disposable host with the same window code, AppKit
reported a visible attached sheet after a cold launch, after cancelling a draft with another request
waiting, and after closing the workspace and requesting another template. Cancelling all three
left both fixture folders empty.

On the same Mac, the installed TestFlight build 5 opened the attached Save sheet from a real
Finder click with the app quit. Saving wrote the named Markdown document in the selected file's
parent folder. The extension actions did not appear when right-clicking a file in iCloud Drive.
Choosing the iCloud directory in the app opened the Save sheet at that location and wrote a valid
Excel workbook there. Cancelling another template left the folder unchanged.

## Sources

- [Accessing files from the macOS App Sandbox](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)
- [NSUserUnixTask](https://developer.apple.com/documentation/foundation/nsuserunixtask)
- [Apple DTS on user-attached scripts and Terminal exceptions](https://developer.apple.com/forums/thread/794326)
- [Finder Sync extension guide](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html)
- [Agent launch contracts in Right Here](0003-agent-launch.md)
