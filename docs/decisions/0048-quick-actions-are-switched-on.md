# 0048: Setup switches the Quick Actions on in Finder

Date: 2026-12-23. Status: decided. In 1.5.1.

## The problem

Setup writes six or more Quick Actions, and the doctor said that they were installed. In Finder the Quick Actions submenu of a new Mac held only "Customize…". macOS does
not show a new Quick Action: it waits in a list in System Settings with its switch off. Nothing in Right Here said so, and the window, the README and the
troubleshooting page told people in iCloud Drive to use them. It was so in every version from 1.0.0 to 1.5.0.

The check in CI missed it at first. It clicked the words "Claude Code Here" in a picture of the screen, and the menu beside the submenu has a line of that name.

## Decision

- **Setup switches each Quick Action on, once.** Whoever sets Right Here up asked for them, as they asked for the Finder extension, which setup also asks macOS to use.
- **What a person switches off stays off.** macOS removes the entry of a Quick Action that is switched off, which then looks like one that was never on. So
  `switched-on-services.json`, beside the runner script, has the title that each action was switched on with. An action that is in it is never switched on again.
- **A new title takes the switch and the keyboard shortcut along.** The entry belongs to the title, which changes with the language and with the terminal.
- **The entries go with the Quick Actions**, when the config drops one and at `rh uninstall`.
- **An update does it for older versions**, at its end, or at the first look of the window when the app was replaced by hand.
- **A test names the settings it writes.** `SetupRunner` leaves the switches alone when it is not given any, and the real ones refuse a process that a test started.
- **The check in CI looks for an entry of a submenu only beside its parent.**

## Evidence

Measured with the real Finder of macOS 15 and 26 on CI machines, on 2026-12-23. Both gave the same answers unless it says otherwise.

| What was tried | In the submenu |
| --- | --- |
| After setup; a minute later; after Finder, `pbs` and its cache were restarted | no |
| Switched on by hand under Customize… | yes, at once |
| The same entry written with the text "1", then everything restarted | no |
| Written with the number 1 | after Finder is restarted |
| Written with the number 1, and `pbs -flush` with `pbs -update` after it | yes, without a restart |
| Written before the files of the Quick Actions, then `pbs -update` | yes, without a restart |
| Only `FinderPreview` of the modes, after Finder is restarted | yes |
| Only `ContextMenu`, or only `enabled_context_menu`, after Finder is restarted | no |

- System Settings writes `presentation_modes` with `ContextMenu`, `FinderPreview` and `ServicesMenu` 1 and `TouchBar` 0 into `NSServicesStatus` of the `pbs` preferences, under
  `(null) - <title> - runWorkflowAsService`. Switching off removes the entry.
- An agent that a Quick Action starts opens in the folder. macOS asks whether "WorkflowServiceRunner.xpc" may control the terminal, so one answer counts for every Quick Action
  of the Mac, whoever made it.

## Alternatives

- **Telling people to switch them on.** It asks for a click on each of them in System Settings, for something they already asked for. The troubleshooting page says where the
  list is, for one that was switched off.
- **Restarting Finder.** It closes the windows of a person who only changed a setting.
- **Switching them on at every setup.** It would undo the person's choice, and setup runs after every update.
