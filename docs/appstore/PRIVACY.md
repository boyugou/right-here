# Right Here privacy policy

Effective date: 2026-12-30

Right Here sends the folder you picked in Finder to a terminal, an editor or an AI agent on your Mac. It works
on your Mac. The store edition makes no network connections. The direct edition connects to GitHub to look for updates, and
only if you allow it.

## Right Here for Finder

The store edition works with files and folders you choose, drop or select in Finder. It looks up installed apps
locally, hands the selected items or a project link to the destination you choose and copies a path only when you
ask. The window holds its selection until you replace it or close the window. New documents are saved at the
location you choose. When you ask an agent, its app opens with your request and the names of the selected items filled
in. The receiving app’s privacy policy applies to that draft. You decide whether to send it there.

To open items from Finder, choose a folder in the macOS panel. The suggested folder is the selected project or the
parent of the selected file. Access includes its contents and allows an editor to save changes. The app and extension
keep local bookmarks until you remove the folder in Settings → Folder Access. When you copy a repository link, the
app reads the repository's `.git` folder on your Mac. The settings, the copies of your own templates and the list of
folders stay in the app's own folders on your Mac.

The sections below on shell setup, TOML configuration, command history, MCP and terminal automation describe the direct edition. TestFlight is operated by Apple and has its own beta feedback and
diagnostic reporting.

## What Right Here collects

Nothing. Right Here has no accounts, no analytics, no advertising, no crash reporting and no tracking. The developer
receives no data from the app. The store edition makes no network connections, and it does not contain any code that
could.

## Updates of the direct edition

The direct edition asks whether it may look for updates. Until you say yes, it makes no connection. If you say yes, it asks
GitHub for the newest version at most once a day. It also asks when you choose Check for Updates or run `rh update`, and it
downloads the new version from GitHub when you install it. A request carries no account, no identifier, not the version you
have and nothing about your files. GitHub sees your IP address, as it does when you visit its website, and handles it under
its own privacy statement. The switch on the Overview page stops the check. Right Here keeps the newest version number, the
date of the next check and the version you skipped in a small file `update.json` next to the settings file.

## What Right Here reads on your Mac

- The paths of the files and folders you select or right-click in Finder: when you choose a menu item, to hand them to
  the app you chose (for example a terminal or an editor), and when you or an AI assistant you connected ask what is
  selected (`rh finder`, the `right_here_finder_selection` tool).
- The same paths when you open the action panel in the direct edition (⇧⌘L in Finder). It asks Finder what is selected, once macOS has asked you
  whether Right Here may control Finder. The panel runs only while you see it and until the action it started is done.
- Its own settings file, a plain-text configuration that you can read and edit.
- Which of the supported apps are installed, and which agent commands your login shell finds (Right Here starts that
  shell the way a new terminal window does), to show only the menu items that can work. `rh doctor` also looks in the
  folder of crash reports for those of Right Here's own Finder extension.

The store edition reads local Git metadata for repository links and copies files you add as templates. It passes file names to agents without reading the selected documents into the draft.

## What Right Here stores

- The settings file, and an optional per-machine overlay file beside it, on your Mac.
- If you turn on `rh config sync`, a copy of the settings file in the folder you choose (iCloud Drive by default), a
  small state file that records the last synced copy, and backup copies of a settings file that a sync replaced.
  Right Here itself sends nothing over the network: whatever syncs that folder (iCloud Drive, Dropbox and so on)
  handles the copy under its own privacy practices. Sync is off until you enable it.
- The folders you pinned with `rh pin`, and the folders of the actions you started most recently (up to 20, from Finder, the command
  line or Shortcuts), in a small file `state.toml` next to the settings file. Only your user account can read it. The Folders section
  of the setup window lists them. An AI assistant that you connect to Right Here over MCP can read them with the
  `right_here_bookmarks` tool, and what that assistant reads is handled under its own privacy practices. `rh unpin <folder>`
  removes a pin, and `rh recents --clear` empties the recent list (the Folders section does both). Config sync does not copy
  this file.
- What you chose in the action panel of the direct edition when it was not the first row: the letters you typed and the name of the action, up to 50
  of them, in a small file `panel.json` next to the settings file. It puts that row first the next time. Only your user account can read
  the file, config sync does not copy it, and you can delete it at any time. What you ask an AI agent in the panel is not stored: Right Here
  hands it to the agent in your terminal, whose shell may keep it in its history like any other command.
- A small local log of recent actions and failures at `~/Library/Logs/right-here/rh.log`. It stays on your Mac, is
  never sent anywhere, and you can delete it at any time. Its size is limited and old entries are rotated out.

## Apple events

To open a window in your terminal or to start a command you chose, Right Here sends Apple events to that terminal,
and to Finder when you open the action panel, or when you or an AI assistant ask what is selected. macOS asks for your
permission the first time, and you can withdraw it in System Settings, Privacy & Security, Automation.

## Other apps you choose

When Right Here opens a folder in another app or starts an AI agent, that app or agent has its own privacy
practices. Right Here does not control them.

## Children

Right Here collects no personal information from anyone, including children.

## Open source

The source code is under the Apache License 2.0, so these statements can be checked in it:
https://github.com/boyugou/right-here

## Changes and contact

If this policy changes, the new version and its date appear on this page. Questions: open an issue at
https://github.com/boyugou/right-here/issues.
