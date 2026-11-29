# 0035. Preview the Finder selection

Date 2026-11-29. Status decided.

A folder background, a selected file and a pair of selected files can produce three different menus with the same config.
The previous setup window showed only the folder background. For example, a preset limited to one file could be enabled and
never appear in the preview. The editor also described it as missing on this Mac.

The Finder Menu page opens on the folder background. A native picker changes the sample in both preview and edit mode.
An empty sample keeps its picker. On the first visit to a file sample, the preview opens the branches that contain preset
actions, including Agent Presets inside More Agent Options. Each sample remembers its disclosures for the life of the window.
A refresh updates all three examples from the same config read. The editor keeps every configured row, including an entry
hidden for the current sample, so moving or removing a row always refers to its place in the config.

A real file chooser would ask the person to locate files just to see the effect of selection count. A single fixed sample
could show either a file preset or a folder background, but could never explain a limit of one file. The three examples use
the Finder menu builder, the configured apps and the installed app facts. The example files exist only within the menu builder's inputs.

At the minimum window width, 24 of the 30 shipping languages fit the segmented control in 512 points of content.
Spanish, Italian, Marathi, Malay, Romanian and Tamil used a pop-up. In a native control fixture, the Tamil pop-up
changed from the folder background to two files and back, and the checked menu item followed. The English segmented
control exposed one accessibility group label and three named radio buttons.
The window's menu data matched `rh menu` for the default layout and a one-file preset limit across three selections
and four languages. The tests compare every example with the Finder builder and cover editor rows, separators, refresh and undo.

After editing, Done returns to the preview. It keeps the last change to the menu and the same digest-checked Undo above
the sample selector. Opening Finder’s menu again requests the current config. With separate windows editing the file,
Undo can change it only while it still matches the saved edit. In a minimum-size window the former editing banner fell
below the first screen and Done discarded it. An offscreen native preview placed Undo 106 points from the top.
