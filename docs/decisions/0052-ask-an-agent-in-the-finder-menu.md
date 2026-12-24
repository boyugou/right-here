# 0052: "Ask an Agent…" in the Finder menu

Date: 2026-12-23. Status: decided, on `next`.

## The problem

[An agent can be asked from the action panel](0051-ask-an-agent-from-the-panel.md), which opens with ⇧⌘L. Nobody presses a key that they have not heard of. The key is on two
pages of the setup window, which most people open once, and neither page said that an agent can be asked. The Finder menu is what everybody who uses Right Here sees.

## Decision

**The Finder menu has a line "Ask an Agent…" below the agents.** It opens the panel for what was clicked, ready to type a request.

- **An action like the others,** with the id `ask`: in the default menu, in the editor of the menu, and as a Quick Action, which also works in iCloud Drive. A menu that
  somebody arranged in the config stays as it is, and the line is offered under Not in the Menu.
- **It is there when it can do something:** an enabled agent takes a request in a terminal, macOS knows the panel, and at most 50 items are selected.
  When it is missing from the default menu, `rh menu --explain` is silent about it: the agents and the doctor's check of the panel have their own explanations.
- **The panel only asks when it was opened this way.** The rows are the agents from the start, the first one selected, and no action is searched. One word is enough: the person has said that
  it is a request. This is a mode, which 0051 avoided; here the person chose it by the name of the line, and nothing has to be switched.
- **Not in the panel itself,** whose field already takes a request.

### How the panel learns what was clicked

`rh run ask` plans one step: `/usr/bin/open -n -b com.boyugou.righthere.Panel --args --ask <JSON>`, with the items and the folder in the JSON (`PanelCall`).

- **Finder is not asked.** The menu knows the selection, so the first request does not begin with the question whether Right Here may control Finder.
- **One JSON value, not paths.** AppKit takes a path among the arguments of an app for a document to open.
- **A new instance** (`-n`). An earlier panel can still be waiting for its `rh`, without a window, and `open` would only bring that one to the front.

The paths are data all the way: arguments of a process, never part of a command line. What is typed goes the way of 0051, with the same checks and with the permission prompts on.
Another program can start the panel with a selection of its own. It gets a panel that waits for a person to type, and it could have started the agent by itself.

### What was tried

CI chose the line for a file in the real Finder of macOS 15 and 26, typed one word and pressed Return
([run 51479795992](https://github.com/boyugou/right-here/actions/runs/51479795992)). The panel had the keyboard about 0.6 seconds after its start on macOS 26, and the
stand-in for the agent got the word and the file. macOS asked nothing: the menu had the permission for Terminal by then, and the panel was not asked about separately. The question about Finder
came only when the panel was opened with its key afterwards.

## What a review found (2026-12-24)

Somebody who had not seen the code read all that changed since 1.5.1. In the panel, these were corrected before the release:

- The reason for a refusal stood below the agents inside the list. A request of two lines or more left the list so little room that it was out of sight, and Return seemed to do nothing. It has
  a place of its own now, and the list gives way.
- The panel closed at once when the app in front was not Finder, as it does after Finder's answer. "Ask an Agent…" can come from the Right Here menu in an Open dialog or from `rh run ask`.
- The key that opens the panel closed it again when it was held down.
- Copy Path copied the first 500 paths of a large selection, since `rh` is handed no more. The panel copies them itself, as the Finder extension does.

## Alternatives

- **A submenu "Ask" with a line for each agent.** One more step for everybody with one agent, and the panel lists them anyway.
- **The line "Search Actions…" that opens the whole panel.** Someone who has the menu open is looking at the actions already.
- **An alert with a text field from `rh`.** A second place to type in, without the reasons for a refusal, the agents and the growing field.
- **The service of the panel called by `rh`.** It asks Finder what is selected, which can have changed, and macOS asks for the permission.
