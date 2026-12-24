# 0054: One question to Finder for the whole selection

Date: 2026-12-24. Status: accepted, built on `next`, not released yet.

## Decision

`FinderQuery` asks Finder for "the selection, as file URLs" in one Apple event. The panel, `rh finder selection` and the assistant's tool use it.

When something without a path is selected, the answer is an error and not an empty selection: `rh` and the tool say so, and the panel lists no actions. The
folder of the window is taken only when nothing is selected.

The assistant's tool lists at most 200 items, which is what the other tools take at once, and says how many are selected. Before, a selection of more than
some hundred files never arrived, so nothing had limited it. `rh finder selection` is for scripts and gives all.

## Reason

Finder was asked for its selection and then for the address of each item. Each of these questions is an Apple event, so the time grew with the number of
files. `rh finder` and the tool wait 15 seconds, and the panel lets an action wait for the answer.

One item that could not say its address also emptied the whole selection. The action was then for the folder of the window, which nobody had chosen.

## Evidence

Measured in the real Finder on CI machines (2026-12-24). The question for each file, and the one question:

| Selected files | macOS 15 | macOS 26 |
| --- | --- | --- |
| 100 | 0.75 s, 0.09 s | 2.4 s, 0.17 s |
| 1000 | 7.1 s, 0.56 s | 22 s, 1.0 s |
| 3000 | 20 s, 1.6 s | 64 s, 3.3 s |

- Both give the same paths for names with a line break, `%`, `#`, `?`, a colon and an emoji, for a link to nothing, an alias file and an app.
- With the network selected, in the window of the computer, Finder answers the one question with error -1708 or -1700. The question for each item failed
  with -1728.
- For a file that is gone, Finder gives an address without a path until it has noticed.
- macOS asks for `rh` in the name of the app that started it: "Terminal" wants access to control "Finder". Under Automation it lists Terminal, and no line
  of Right Here. The refusal said to allow Right Here there; it now names the app that started `rh`.
- An address on a server, such as `afp://server/share`, became the path `/share`. Only file addresses are taken now.

## Alternatives

- **"The selection as an alias list"**, which AppleScript has words for: half as fast, and one file that is gone makes it fail as a whole.
- **"URL of the selection"**: Finder refuses it (-1728). It also refuses the address of "the place for a new folder" in one question, so the folder of the
  window takes two.
- **Sending the event from Swift.** `rh` has no entitlement to control other apps, and macOS refuses a hardened program without one. `osascript` is allowed
  to ask, in the name of the app that started it. So the script puts the event together with Foundation's classes.
- **Leaving out what has no path.** The action would be for fewer items than the person sees selected, without a word.

The first version asked for the folder in one question and the tests with made-up classes passed, since these answered it. The comparison of both scripts
in the real Finder showed that the folder was always missing. The made-up classes refuse it now.

One trap: a script that receives the error of the call in `Ref()` ends `osascript` with a segmentation fault. `$()` works.
