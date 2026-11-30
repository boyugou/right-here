# Right Here for Finder

Draft listing for the sandboxed macOS edition. See the [edition decision](../decisions/0037-two-macos-editions.md) for its capabilities.

- Name: Right Here for Finder
- Category: Utilities
- Subtitle: Open projects and copy paths
- Support: https://github.com/boyugou/right-here/issues
- Marketing: https://boyugou.github.io/right-here/
- Privacy: https://boyugou.github.io/right-here/privacy.html

## Description

Drop files or a folder into Right Here for Finder, or choose them with the system picker. Open the selection in an installed editor, send a project folder to Terminal or a supported agent app, or copy paths as text, file names, shell arguments or file URLs. See the exact text before copying it.

Create a text, Markdown, Word, Excel or PowerPoint document from the window and choose where to save it. Enable the Finder extension to access the open and copy actions from Finder.

## Internal testing

Check the window with one folder and multiple files. Verify the copied text in each format. Try a project name with spaces, turn on the Finder extension, and compare a local folder with one in iCloud Drive. Check that a terminal receives a folder and each editor or agent opens the intended project. A CLI agent's URL handler and its desktop application can offer different behaviors.

## Review notes

The host uses user-selected read/write access for system open and save panels. The extension requests the App Sandbox. Both use Launch Services to open items and links. The store edition includes no CLI installer or Apple-event automation entitlement.
