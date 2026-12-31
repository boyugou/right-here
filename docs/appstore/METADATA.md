# Right Here for Finder

[Mac App Store listing](https://apps.apple.com/app/id6840927510) for the sandboxed macOS edition. See the [edition decision](../decisions/0037-two-macos-editions.md) for its capabilities.

- Name: Right Here for Finder
- Category: Utilities
- Subtitle: Open projects and copy paths
- Support: https://github.com/boyugou/right-here/issues
- Marketing: https://boyugou.github.io/right-here/
- Privacy: https://boyugou.github.io/right-here/privacy.html

## Description

Right-click in Finder and go on in the app you need. Open a folder in your terminal, files in your editor, or ask Claude or Codex about what you selected.

FROM THE FINDER MENU
• Open a folder in Terminal, Ghostty, iTerm, Warp or cmux
• Open files and projects in Visual Studio Code, Cursor, Zed, Xcode, JetBrains apps and others, or in any app you add
• Copy a path in nine forms: full, relative to home or the Git root, file name, parent folder, shell argument, file URL, Markdown link or @ mention
• Make a text, Markdown, Word, Excel or PowerPoint file, or a copy of your own template

ASK AN AGENT ABOUT FILES
Select files, choose Ask an Agent and type what you want. Claude Code, Claude or Codex opens in the right folder with your request and the names of the files filled in. You read it there and send it yourself.

WITH THE KEYBOARD, IN ICLOUD DRIVE TOO
Press Shift-Command-J in Finder to bring the selected items to the window. Finder shows no extension menus in iCloud Drive, and the key works there as well.

LINKS TO YOUR REPOSITORY
Copy the web link of a file at the commit you have checked out, or open its page on GitHub, GitLab and other hosts.

SHORTCUTS
Four actions for the Shortcuts app: Copy Path, Open in Terminal, Ask an Agent and Create New File.

PRIVATE
Right Here needs no account, does not track you and makes no network connections. You choose which folders Right Here may open and can remove them in Settings.

You install agents and editors separately. Their privacy policies apply to the items and drafts you share with them.

## What's New in 1.1

• Fixed: Open With in the Finder menu opened nothing. macOS now asks once which folder Right Here may open, and files and folders in it open from the menu.
• Ask an agent about the selected files, from Finder or the window. Claude Code, Claude or Codex opens with your request filled in.
• Press Shift-Command-J in Finder to bring the selected items to the window, in iCloud Drive too.
• Your default terminal and editor have their own lines in the Finder menu, and many more apps are found. Add any other app in Settings.
• Copy the web link of a file in a git repository, or open its page.
• Copy a path from your home folder, from the git root, or as an @ mention.
• New File makes copies of your own templates.
• Use Right Here in the Shortcuts app.

## Pictures

`script/store_gallery.sh <folder>` makes the four cards (2880 x 1800) from the edition's own views with sample data. In the search results of the store the first ones
are seen small, so each has one headline and one thing to look at. For [Simplified Chinese](METADATA.zh-Hans.md), run `script/store_gallery.sh <folder> zh-Hans` in a separate output folder.

| Card | Shows |
| --- | --- |
| It starts with a right-click | The Finder menu on a folder, with Open With unfolded. Its lines are those the extension makes; Finder around it is drawn. |
| Ask an agent about your files | The window with one file and a request typed |
| The path in the form you need | Three files, and their paths from the git root |
| Only the apps you use | The settings, in the dark appearance |

## Releases

- Version 1.0 (build 6) released on December 21, 2026 for Apple silicon Macs running macOS 26 or later.
- Version 1.0.1 (build 8) is available for macOS 15 or later on Apple silicon. The direct download has its own version number.
- Version 1.1.0 (build 9) is in development. [Decision 0055](../decisions/0055-the-store-edition-does-more.md) describes the intended changes.

## Checks

`script/desktop_store.sh` uses the app in the real Finder on a CI machine with macOS 15 and 26: the menu, the choice of a folder, a terminal and an editor
with and without the app running, Ask an Agent, the key, a repository link before and after the app quit, a new file and the settings. In TestFlight, with the group that the app and its extension share under the real signature:

- Choose another default editor in the settings. The next Finder menu has it.
- Hide an app and add one. Add a template, and make a file from it in the Finder menu.
- Select items in iCloud Drive and press ⇧⌘J. Open them in an editor, and make a workbook beside them.
- Ask Claude Code, Claude and Codex about two files. Each opens in the folder, with the request filled in and not sent.
- Run each of the four actions in the Shortcuts app.
- Choose enough files to fill the window. Scroll to the last path, switch between File Name and Markdown Link, and copy.

## Review notes

The app uses user-selected read/write access for the system's open and save panels. The first time an item is opened from the Finder menu, the app shows the system's open panel, and the person chooses the folder it may open (the selected folder or the parent of the selected file is suggested). App-scoped bookmarks in the app and in its Finder extension keep that choice. The app and the extension share the settings and the list of folders through an app group. Both use Launch Services to open items and links. The app has no command-line tool, no Apple-event entitlement and no network code.

Ask an Agent opens a documented link of an app that is installed (claude-cli, claude or codex). Nothing is sent: the other app shows the text, and the person sends it. Without such an app the field is not shown. Everything else works without other apps.

To try it: turn on the Finder extension with the button at the bottom of the window, then right-click a folder and choose Open in Terminal. Press Choose in the panel. Terminal opens in that folder. Or select files in Finder and press Shift-Command-J.

Help → Privacy policy opens the store edition section of the public policy.
