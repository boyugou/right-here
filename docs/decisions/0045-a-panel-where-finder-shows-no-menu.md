# 0045: A panel for the places where Finder shows no menu

Date: 2026-12-22. Status: accepted, built on `next/1.6`, not released: see the open fault.

## Decision

A key combination in Finder opens a small panel with the actions of the Finder menu for what is selected, or for the folder of the
frontmost window when nothing is. The person types a few letters, presses Return, and the panel is gone.

- **A helper app inside Right Here.app shows it**, with no Dock icon and no menu bar. macOS starts it for the key and it ends with the
  panel. Nothing of Right Here stays running, as before.
- **The key belongs to a service of the helper** (`NSServices` in its Info.plist, only in Finder, without input). macOS keeps the keys of
  services and lets the person change one in System Settings › Keyboard › Keyboard Shortcuts › Services.
- **Finder says what is selected**, by an Apple event (`FinderQuery`, which the assistant's tool uses too). macOS asks once whether Right Here may control
  Finder. The list is shown at once and can be typed in; an action chosen before Finder has answered waits for the answer.
- **The list is the Finder menu**, made by the same `MenuBuilder` and flattened by `ActionSearch`. There is no second list to keep. An
  action runs through `rh run`, as a click in the menu does.

## Reason

Finder asks its extensions for no menu in iCloud Drive, and a synced Desktop and Documents are part of it. For many people those are the
folders they use most. Quick Actions work there on a selected item, and only there: the empty background of a folder has none (seen on
macOS 15 and 26, [0044](0044-the-real-finder-in-ci.md)). So nothing of Right Here could act on "the folder I am looking at" in iCloud Drive.
The panel also gives the whole menu to the keyboard everywhere else.

## Evidence

Measured on CI machines with macOS 15 and macOS 26, with a small app that does only this (2026-12-22):

| Question | Answer |
| --- | --- |
| Does the key of a service without input work when nothing is selected? | Yes, on both. |
| From the key to the panel in front, first time | 0.22 to 0.58 s |
| The same, later times | 0.13 to 0.38 s |
| A workflow in `~/Library/Services` instead: from the key to its command alone | 0.5 to 1.8 s |
| Does macOS find the service of an app inside another app? | Only when that inner app is registered with Launch Services itself. |
| Who asks for the permission? | The outer app: its name and its sentence are in the question. Without a sentence in the outer app macOS refuses and asks nothing. |
| Finder's answer once it is allowed | 0.06 to 0.14 s |
| Letters typed before the panel is there | They go to Finder. |

Not measured: the panel in a real iCloud Drive, for which a CI machine has no account. A service of Finder does not depend on the folder.

## Open fault: no key reaches the panel after macOS's question

The first time, macOS asks whether Right Here may control Finder. After the answer the panel is in front and shows the right thing, and no key reaches
it, on macOS 15 and macOS 26, after "Allow" as after "Don't Allow". Escape does not close it and no action can be run. Every person meets this at the first use, so
1.6 must not be released with it. No run has yet shown an action started from the panel in the real Finder.

What is known (CI runs 51233692243, 51237726277 and 51239596876, 2026-12-22):

- The process does not hang. A sample taken in that state shows its main thread waiting for events.
- A click on the search field does not help. In a small app with the same kind of panel it does, so the difference is in the panel's own code. The cause is not known.
- There is a race as well, seen in the small app on macOS 15. An answer can arrive while macOS's question is still the frontmost app. A panel that asks for the keyboard
  at that moment has it for 17 ms and then loses it. Asking half a second later worked in each of the four cases tried. Waiting until Finder is the frontmost app again fits
  the logs and has not been tried by itself.

`script/desktop_check.sh` fails while the fault is there. The small app is on the local branch `experiment/keyboard`.

## Alternatives

- **A process that stays and listens for a global key.** It needs a login item and either a permission for the keyboard or a hot key that
  takes the combination from every app. A tool that runs all day for a key that is pressed a few times is against 0002.
- **A generated workflow, like the Quick Actions.** It needs no registration, and takes three to five times as long.
- **The main app as the service.** It would show the window and a Dock icon, and start slower.
- **Reading Finder's window through Accessibility.** That permission allows the control of every app, which is far more than this needs.
