# Right Here for Finder

[Mac App Store listing](https://apps.apple.com/app/id6840927510) for the sandboxed macOS edition. See the [edition decision](../decisions/0037-two-macos-editions.md) for its capabilities.

- Name: Right Here for Finder
- Category: Utilities
- Subtitle: Open projects and copy paths
- Support: https://github.com/boyugou/right-here/issues
- Marketing: https://boyugou.github.io/right-here/
- Privacy: https://boyugou.github.io/right-here/privacy.html

## Description

Drop files or a folder into Right Here for Finder, or choose them with the system picker. Open the selection in an installed editor, send a project folder to Terminal or a supported agent app, or copy paths in six formats, including Markdown links. See the exact text before copying it.

Create a text, Markdown, Word, Excel or PowerPoint document from the window. Enable the Finder extension to work with items in local folders. Right-click a folder or one file, choose a template under New File, and confirm the name and location in the system Save sheet. For iCloud Drive, choose the folder in the app and use New File from the toolbar.

## Releases

- Version 1.0 (build 6) released on December 21, 2026 for Apple silicon Macs running macOS 26 or later.
- Version 1.0.1 (build 8) is available for macOS 15 or later on Apple silicon. The direct download has its own version number.

## TestFlight checks

Choose enough files to fill the window. Scroll to the last path, switch between File Name and Markdown Link, and copy. Paste into a text document and check the first and last items. Choose another file from the toolbar without scrolling back.

Check the window with one folder and multiple files. Verify the copied text in each format. Try a project name with spaces. Check that a terminal receives a folder and each editor or agent opens the intended project. A CLI agent's URL handler and its desktop application can offer different behaviors.

Try New File from a folder background and from one selected file, both with the app quit and with its window open. Confirm the suggested location, type a name, and save. Repeat and cancel. When one file is selected, the suggested location should be its enclosing folder.

Choose a test folder in iCloud Drive from the app window. Make an Excel workbook there and verify it opens. Cancel a second Save sheet and confirm that the folder contains only the original files and the workbook.

## Review notes

The host uses user-selected read/write access for system open and save panels. The extension requests the App Sandbox. Both use Launch Services to open items and links. The store edition includes no CLI installer or Apple-event automation entitlement.

Help → Privacy policy opens the store edition section of the public policy.
