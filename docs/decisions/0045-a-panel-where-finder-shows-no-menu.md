# 0045: A panel for the places where Finder shows no menu

Date: 2026-12-22. Status: accepted, built on `next`, not released yet.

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
  action runs through `rh run`, as a click in the menu does. How the search orders it is in [0050](0050-the-panel-finds-what-a-person-means.md).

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

## What the check in the real Finder found

[The check on a CI machine](0044-the-real-finder-in-ci.md) starts the panel with its key, answers macOS's question, types and presses Return.

| Found | Cause | Now |
| --- | --- | --- |
| After macOS's question no key did anything in the panel, on macOS 15 and 26. | The check itself. It sent Shift-Command-L and never let go of Shift and Command, so each later key was a Shift-Command key. | Each event of `script/desktop/pointer.swift` says which modifier keys are down. |
| On macOS 26 no letter arrived in the search field, and Return ran the first action. | The panel gets the keyboard a moment after it is in front. SwiftUI's focus was asked for before that and was lost. | The panel makes the field its first responder when it becomes the key window (`ActionPanel.becomeKey`). |
| On macOS 15 a panel could lose the keyboard 17 ms after it took it back. | The answer can arrive while macOS's question is still the frontmost app. | The panel waits until the question is gone, 2 seconds at most (`PermissionQuestion`). |
| The key did not put an open panel away, on macOS 15 and 26. | While the panel has the keyboard, its key comes to the panel and not to Finder, and macOS calls no service for it. | The panel knows the key that is set and closes for it (`PanelKeyEquivalent`). |
| On macOS 26 the panel closed by itself once macOS's question was answered, allowed or refused (2026-12-23, in `next` for some hours). | Most likely the comparison with the app that was in front when the panel came, made so that the panel does not take the keyboard from an app somebody went to meanwhile. The log did not say why the panel closed. | The comparison is with Finder, the only app the panel can be called from, and the log names the reason each time the panel closes. |
| "text" ran Open With TextEdit and not New File: Text Document. | The start of a title counted the same for a whole word and for a part of one. | A word that is typed to its end is closer (`ActionSearch`). |

The first row stood here for some hours as a serious fault of the panel. The pictures had the answer from the start: the search field had the focus and
stayed empty while six keys arrived, and Finder had gone to its Computer window, which is Shift-Command-C.

## Alternatives

- **A process that stays and listens for a global key.** It needs a login item and either a permission for the keyboard or a hot key that
  takes the combination from every app. A tool that runs all day for a key that is pressed a few times is against 0002.
- **A generated workflow, like the Quick Actions.** It needs no registration, and takes three to five times as long.
- **The main app as the service.** It would show the window and a Dock icon, and start slower.
- **Reading Finder's window through Accessibility.** That permission allows the control of every app, which is far more than this needs.
