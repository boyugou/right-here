# 0042: The Finder menu is one list, and its submenus are pages

Date: 2026-12-22. Status: decided. Replaces the preview and editing modes of
[0035](0035-finder-menu-selection-preview.md) and the per-editor notes of
[0026](0026-one-config-two-editors.md).

## Decision

**One list.** The Finder Menu page always shows the lines of the menu, and every line can be dragged, unchecked or put back.
There is no preview mode, no Edit Menu mode and no Done button. The sample picker stays: a line that a sample does not have
says so in place.

**Submenus are pages.** Open With, New File and Copy Path end in a chevron and open a page of their own, as the submenu opens
in Finder. Lines that start an agent lead to the Agents page. Quick Actions are a page behind a row under the list. A template's
page goes back to New File, and an app's page goes back to Open With. A click on the section that is open returns to its list.

**Open With can be arranged.** Its page lists every installed terminal and editor with a check. An unchecked app is written to
`open_with.hidden`, the same shape as `new_file.hidden`: the submenu leaves it out and it stays an action of its own. An app with
its own line in the menu says so. The apps that the config adds are in the same list, so the Your Apps panel left the Overview.

**One bar for the last change.** What a change did, its Undo button and a refusal stand at the foot of the window, wherever the
page is scrolled to. Each change also goes on the window's undo stack, so Undo in the Edit menu (⌘Z) takes back several, the
newest first. An undo is still held to the text that the change left, and is refused when something else changed the file.

**Actions stand where they apply.** Test Terminal Launch and Install or Repair are in the header of Checks, and Open in Text
Editor in the header of Config. Overview offers the repair when a check asks for it. The app menu has Open Config (⌘,) and
Install or Repair. The foot of the sidebar is empty while nothing is wrong.

## Evidence

Captures of the previous window, drawn by `script/preview_setup.sh`, showed these faults:

- The Finder Menu page was 1,684 points tall in a window of 580. Four unrelated editors stood below the menu.
- Changing one line took a mode switch, and the editor looked different from the preview it replaced.
- Install or Repair and an unlabelled document icon stood on all eight sections. They act on two of them.
- "Everything is set up." was said twice on the Overview.
- A separator's line was drawn at the top of its row, 17 points above the row's grip.
- Open With showed the apps it had and offered no way to leave one out, short of turning the app off on that Mac.

The page is now 793 points tall with the same functions one click away.

## Alternatives

- **Submenus that open in place in the list.** The rows of a submenu have settings of their own (a template's contents, a role).
  A row that opens to a form inside a list that is dragged makes both harder to hit, and the page grows again.
- **A picture of the menu beside the list.** It needs a wider window and says the same thing twice.
- **An `apps` list for Open With, in order.** It would freeze the submenu: an editor installed later would be missing until the
  person found the setting. A list of what is left out keeps new apps appearing by themselves.
- **Redo.** An undo restores the text before the change and does not keep the change. A second stack would need its own check
  against outside edits, for a step that is one click to repeat.
