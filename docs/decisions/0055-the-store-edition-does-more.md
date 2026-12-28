# 0055. The App Store edition does what its sandbox allows

Date: 2026-12-27. Status: accepted. Extends [0037](0037-two-macos-editions.md), whose table left several of these open.

## Decision

Right Here for Finder 1.1 takes over from the direct edition what the App Sandbox does not forbid. The rule for what stays out: macOS refuses it, or it would need a
program outside the app.

| Now in the App Store edition | How |
| --- | --- |
| A line for the default terminal and one for the default editor in the Finder menu, and every known app under Open With | Launch Services opens the folder or the files. A terminal is handed a folder that was checked again, and never a file. |
| Apps the person adds, and apps they leave out | Kept in the settings. An added app that says it runs shell scripts is treated as a terminal. |
| Ask an Agent, in the window and in the Finder menu | The link of Claude Code, Claude or Codex opens the agent with the request and the names of the items filled in. The person sends it there. |
| The selection in the window by a key (⇧⌘J), in iCloud Drive too | A service of the app. macOS hands the selected items over with the permission to read them. |
| The link of a file on GitHub, GitLab and others, and its page | The app reads the files of the repository itself. The person chooses the repository's folder once. |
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
  macOS's own panel and keeps a security-scoped bookmark that only allows reading. The settings list the folders, and a button forgets one.
- **Links only fill a request in.** Claude documents its two links that way, and Codex its one. A request is refused, and never cut, when it is longer than the link
  takes, has a character that cannot be seen, or names an item that the agent would read as another one.
- **The app and its extension share a folder** (an App Group whose name starts with the team's identifier, which macOS allows without a question to the person). The
  extension only reads it. The identifier is in no file of the repository: `script/archive_mas.sh` takes it from the provisioning profile when it signs, and the
  programs read the name of their group from their own signature. The settings are a JSON file and not shared preferences, because macOS drops those of a group
  silently in some cases ([DESIGN, section 5](../DESIGN.md)). When the folder is missing, the menu shows what is installed.
- **What Finder hands over goes to the app as files**, with the permission on them, followed by a link that says what to do. A link of the app can come from any web
  page, so it can show a panel or put the cursor in a field, and never acts by itself.

## Evidence

What the sandbox allows was measured on the machines of CI with macOS 15 and 26 (2026-12-27), with two small sandboxed apps signed without a team. Both systems gave
the same answers, for a project in the home folder and for one in Documents:

| Asked | Answer |
| --- | --- |
| Whether `.git`, `HEAD` or a file is there, whether it is a folder, and its real path | Answered, without a permission |
| The contents of `HEAD` or of a file, and the names in a folder | Refused (`EPERM`) |
| The shared folder of a group whose name starts with a team's identifier | Made on the first use. The second app read there what the first had written. No question was on the screen. |

`script/desktop_store.sh` uses the edition itself in the real Finder on the same machines. It signs the app and the extension with a made-up team, so that they share
their settings as the released ones do.

## Alternatives

- **Exceptions for Apple events** (`com.apple.security.temporary-exception.apple-events`) for each terminal, to type commands. App Review grants them rarely, and what
  the direct edition does would still not fit: it starts terminals through their own commands too.
- **A script that the person installs in `~/Library/Application Scripts`** would run outside the sandbox. It asks a person to copy a file into a hidden folder to get
  what the direct download does by itself.
- **Reading the repository in the Finder extension.** It has the permission of the selected items only, and it can show no panel.
