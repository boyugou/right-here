# 0055. The App Store edition does what its sandbox allows

Date: 2026-12-27. Status: accepted. Extends [0037](0037-two-macos-editions.md), whose table left several of these open.

## Decision

Right Here for Finder 1.1 takes over from the direct edition what the App Sandbox does not forbid. The rule for what stays out: macOS refuses it, or it would need a
program outside the app.

It also repairs what the edition was made for. **Open With in the Finder menu of 1.0 and 1.0.1 opened nothing**: macOS answered that the app has no permission to open the
item. [0007](0007-app-store-edition.md) had left open whether an item that Finder shows its extension comes with a permission, [0037](0037-two-macos-editions.md) had asked
for a test with the real Finder, and the edition was released without one. The first run of `script/desktop_store.sh` found it, with a build of 1.1 whose extension opened
items as that of 1.0.1 does and has the same rights to files. Copying paths, New File and the window were not affected.

| Now in the App Store edition | How |
| --- | --- |
| Items open from the Finder menu | The person chooses once, in macOS's panel, which folder the edition may open. The panel starts at the selected folder or the parent of the file. |
| A line for the default terminal and one for the default editor in the Finder menu, and every known app under Open With | Launch Services opens the folder or the files. A terminal is handed a folder that was checked again, and never a file. |
| Apps the person adds, and apps they leave out | Kept in the settings. An added app that says it runs shell scripts is treated as a terminal. |
| Ask an Agent, in the window and in the Finder menu | The link of Claude Code, Claude or Codex opens the agent with the request and the names of the items filled in. The person sends it there. |
| The selection in the window by a key (⇧⌘J), in iCloud Drive too | A service of the app. macOS hands the selected items over with the permission to read them. |
| The link of a file on GitHub, GitLab and others, and its page | The app reads the files of the repository itself. One outside the chosen folders is asked for once. |
| Paths from home, from the git root, and as an @ mention | As in the direct edition. |
| New File from the person's own files | A copy of the file is kept by the app. |
| Four actions for Shortcuts | App Intents of the app. |
| The icons of apps and files in the Finder menu | The component of the direct edition. |
| Settings | A window of the app. The Finder extension reads them from a folder that the two share. |

These stay in the direct edition:

| Not in the App Store edition | Why |
| --- | --- |
| Commands and flags typed into a terminal, agent presets that send themselves, tabs and splits | They need Apple events to the terminal or a program that is started. A sandboxed app may do neither without an exception for each terminal. |
| WezTerm, kitty and Alacritty | They take the folder as an argument of their own command. |
| Git worktrees | git refuses to run in the sandbox (`xcrun: error: cannot be used within an App Sandbox`), and making a worktree without git would repeat much of git. |
| `rh`, the assistants' tools and the shared config file | They are programs that others start, and a file outside the container. |
| The action panel (⇧⌘L) when nothing is selected | It asks Finder which folder is open, by an Apple event. |
| Updates in the app | The App Store has its own. |

## How

- **The repository is read without git.** `RepositoryFiles` reads `HEAD`, the refs, `config`, and the commits and trees from loose objects and packs (`GitObjects`).
  The same tests compare it with what git says of the same repository: packed and loose, SHA-1 and SHA-256, linked worktrees, submodules, a fork, a branch that is not
  pushed. It writes nothing and runs nothing, so the programs that a repository's config can name do not matter here. Every size and offset is checked, and 300
  damaged copies of a repository end with an answer or a refusal. A repository with the newer `reftable` format is refused with a sentence that says so.
- **Finding the git root needs no permission**, since the sandbox lets an app ask whether a path exists. Reading in it does: the app then asks for the folder in
  macOS's own panel, unless it is in one that was chosen before.
- **One list of folders for everything** (`StoreFolders`). Another app is handed only what the sender may open itself, and Finder gives its extension names without a
  permission. An extension cannot show macOS's panel, so the app does: at the first action that needs it, or before that with the button at the bottom of the window. The
  permission includes writing, because an editor from the App Store could otherwise not save the file it is handed. The app itself writes only where a Save panel says.
- **The extension opens items without the app.** A bookmark that keeps a permission works only in the program that made it. The app therefore leaves a plain bookmark of each
  folder in the shared folder, which works until the Mac starts again, and the extension makes one of its own from it. It drops the folders that the person removed. When
  it has none for an item, it hands the item to the app, which asks.
- **What the extension hands to the app is a file in the shared folder**, with the items, what to do with them and a random number. The link that opens the app has only the
  number, and the app takes the file once. A link can come from any web page, so it can show a panel or the window, and names no item.
- **Links only fill a request in.** Claude documents its two links that way, and Codex its one. A request is refused, and never cut, when it is longer than the link
  takes, has a character that cannot be seen, or names an item that the agent would read as another one.
- **The app and its extension share a folder** (an App Group whose name starts with the team's identifier, which macOS allows without a question to the person). The
  extension reads it, and writes only what it hands to the app. The identifier is in no file of the repository: `script/archive_mas.sh` takes it from the provisioning
  profile when it signs, and the programs read the name of their group from their own signature. The settings are a JSON file and not shared preferences, because macOS drops those of a group
  silently in some cases ([DESIGN, section 5](../DESIGN.md)). When the folder is missing, the menu shows what is installed.

## Evidence

What the sandbox allows was measured on the machines of CI with macOS 15 and 26 (2026-12-27), with two small sandboxed apps signed without a team. Both systems gave
the same answers, for a project in the home folder and for one in Documents:

| Asked | Answer |
| --- | --- |
| Whether `.git`, `HEAD` or a file is there, whether it is a folder, and its real path | Answered, without a permission |
| The contents of `HEAD` or of a file, and the names in a folder | Refused (`EPERM`) |
| The shared folder of a group whose name starts with a team's identifier | Made on the first use. The second app read there what the first had written. No question was on the screen. |

A second experiment put a test extension into the real Finder of both systems (2026-12-28), with 3 sets of entitlements. The answers were the same line for line:

| Asked by the extension | Answer |
| --- | --- |
| Open the folder of the window, a selected file or a selected folder | `EPERM`. `startAccessingSecurityScopedResource` is false. The entitlement for files that a person selects changes nothing. |
| Hand it to Terminal or TextEdit | -54, no permission |
| Hand it to its own app | -10820: an app without document types takes no documents |
| Open a plain bookmark that the app made of the home folder, and hand over items in it | Opened, in Documents too, and nothing was asked on the screen |
| Make a bookmark of its own from that | Works with the entitlement for app-scoped bookmarks alone |
| Open its own bookmark after both programs were ended | Opened |

`script/desktop_store.sh` uses the edition itself in the real Finder on the same machines. It signs the app and the extension with a made-up team, so that they share
their settings as the released ones do.

## Alternatives

- **Exceptions for Apple events** (`com.apple.security.temporary-exception.apple-events`) for each terminal, to type commands. App Review grants them rarely, and what
  the direct edition does would still not fit: it starts terminals through their own commands too.
- **A script that the person installs in `~/Library/Application Scripts`** would run outside the sandbox. It asks a person to copy a file into a hidden folder to get
  what the direct download does by itself.
- **Reading the repository in the Finder extension.** It can show no panel for a repository outside the chosen folders, and the app has a window to say what is wrong.
- **An exception for all files** (`com.apple.security.temporary-exception.files.absolute-path.read-only`). Nothing would have to be chosen. App Review seldom grants
  it, and a person could not say which folders are meant.
- **Opening everything through the app.** Its window would come forward at each click in the Finder menu.
- **Links of the apps** (`vscode://file/…`). They need no permission, but Terminal and most editors have none.

## First access and revocation

The first run of the desktop check (52218184622, picture 02b on both systems) offered the entire home directory to open one project.
Starting at that project limits the default grant and still lets the person move up to a parent. The separate setup button starts at home when no item is selected.
Each process serializes changes to its own bookmarks. The app publishes a complete list atomically before accepting an edit, so a failed write cannot report a
successful removal. The extension discards its local list if the shared list is absent or corrupt. For a valid list, it can still reuse its own bookmark after a
restart, when an ordinary bookmark can no longer transfer access. StoreLibraryTests exercise these cases with separate defaults and a shared directory.

## Sending a selection once

The Finder menu writes one request for the app. Deleting it after reading is not a claim on APFS (see `ProbeMarker`). The reader now claims the request by
renaming it. An exclusive lock on a separate file keeps another Finder process from replacing the request between checking its identifier and claiming it.
Locking the request itself would leave a replacement inode unlocked. Only a click or an incoming request takes this lock. The menu reads the settings once.
The test races 16 readers for one request and requires one success.
