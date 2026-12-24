# 0051: Ask an agent from the panel, in your own words

Date: 2026-12-23. Status: decided, on `next`.

## The problem

Right Here starts an agent in a folder, and the person then types what they want and names the files again. A [preset](0012-agent-presets.md) carries the
files, but only with a sentence that was written before. "Put these three notes on one page" fits neither, and it is what somebody has in mind who has just
selected three notes.

A Finder menu cannot take text. [The action panel](0045-a-panel-where-finder-shows-no-menu.md) has a text field, knows what is selected and works in every folder.

## Decision

**What is typed in the panel and is no action can be sent to an agent.** When no action fits, the rows are "Ask Claude Code", "Ask Codex" and so on: the
enabled agents that take a first prompt, in the order of `general.agents`. Return starts the agent in the folder with the text and a mention of each selected
item.

- **One field, no mode.** The placeholder names it: "Search actions or ask Claude Code". An action that fits comes first, so nothing changes for whoever looks for one.
- **One word is not sent by one Return.** It is most likely a mistyped action. The agents are listed and none is selected. The first Return, or an arrow, selects an agent and the
  next Return asks it. Return that is held down counts once.
  Two words are a request, and so are four characters of a script that is written without spaces.
- **What cannot be sent stays in the panel, with the reason.** The panel makes the plan before it closes. An alert after it closed would have lost the text.
- **The field grows with the text,** up to four lines, so that a request is read before it is sent. The list gives the room and the panel keeps its size.
- **The same on the command line:** `rh run agent.claude --prompt "Compare these" a.md b.md`. The panel uses exactly this.
- **And in Shortcuts:** Start AI Agent has an optional Prompt. It is hidden until the action is expanded, and a prompt without a word starts the agent plain.

### What the agent gets

`claude 'Compare these @a.md @"b b.md"'`: the person's words, then every selected item, relative to the folder the agent starts in.

- Folders are named too. A preset leaves them out, since its sentence is about files; here the person said what it is about. The one folder that the agent starts in is not named.
- A name that an agent would take for another item as a mention (`@docs/C#.md`) is written as a path in quotes. The agent opens the file itself: Claude Code 2.1.357
  read `"docs/C#.md"` and not the `docs/C` beside it.
- More than 50 items are refused, and none is left out in silence.
- Braces are text. `{files}` is a placeholder of a preset only.

### What protects the person

A request goes the way a preset goes (`Planner.start`), with the same checks: it is typed as one quoted word, and refused with a control character, a hidden character, a backslash,
a leading dash or more than 4000 bytes. The panel turns line breaks of a pasted text into spaces.

**The agent keeps its permission prompts**, also when the config switches them off for plain starts, and `--bypass-permissions` with `--prompt` is an error. The person wrote the
sentence, but not the names of the files, which are part of the text the agent reads.

Right Here keeps no request: not in `panel.json`, not in the log. Like every command that is typed into a terminal, it is in the history of the shell. One that is too long
to type is in a file that only the person can read until the shell has read it, and the history then holds the name of that file ([0053](0053-a-command-too-long-to-type.md)).

A command of the agent that types the flag itself, or that Right Here cannot read, is refused. The flag of an alias in the login shell cannot be taken out, as with a
preset, and applies to every start: the doctor and the Agents page name such an alias. Start AI Agent in Shortcuts still asks before it starts such an agent in a folder that is not pinned ([0030](0030-saved-folders-for-shortcuts.md)).

An assistant that is connected over MCP cannot start an agent with a text of its own. The runner script of the Finder extension does not pass `--prompt` on either.

## Alternatives

- **A row "Ask…" that opens a second field.** One more step each time, and a second state to learn.
- **The agents always below the actions that fit.** Two more rows for everybody who types "ter".
- **One word sent like a sentence.** "terminla" and Return would start an agent, which costs money and time.
- **The text left in the agent's own field, not sent.** Only one agent has a link that can do it ([0012](0012-agent-presets.md)), and the person has just read what they typed.
- **The last requests to choose from.** They can hold anything, and Right Here would have to keep them.
