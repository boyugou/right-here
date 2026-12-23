# 0047: The real terminals are tried in CI, and their scripts start with `launch`

Date: 2026-12-23. Status: decided.

## The problem

[ADR 0025](0025-terminal-launch-flags-are-the-documented-ones.md) took the flags and the scripts of the built-in terminals from their documentation, and left the trying to
whoever has them. Nobody reported anything. The first try with the real iTerm2, on a CI machine, showed that no agent had ever started in it: from 1.0.0 to 1.5.0 the script set
a variable named `line`, which is a word of AppleScript, and stopped at that line with "Can’t set line to item 1 of argv. Access not allowed. (-10003)". A new tab and
a split use the same script and failed with it. Opening a folder in a new window uses no script and worked.

## Decision

- **`script/desktop_terminals.sh` starts agents in the real iTerm2, Ghostty and Alacritty**, from the Finder menu, on the same machines and under the same rules as
  [`script/desktop_check.sh`](0044-the-real-finder-in-ci.md), which does it with Terminal. It runs when somebody asks for the desktop check, and before each release. A push to
  `next` does not run it, because it downloads three apps and takes two more machines.
- **A test runs what every script does before it speaks to its terminal.** It is what failed here, and it needs no terminal.
- **The scripts for Terminal and iTerm2 begin with `launch`.** AppleScript starts an app for the first command it gets, and the app then opens a window of its own;
  `launch` starts it without one.
- **iTerm2 is told to `select` what it made**, which its scripting documentation gives as "make receiver visible and selected".

## Evidence

Measured on macOS 15.8 and 26.7 with Terminal, iTerm2 3.7.10, Ghostty 1.4.0 and Alacritty 0.16.1, on 2026-12-23:

| Start of an agent in Terminal, which did not run | Windows |
| --- | --- |
| The script until 1.5 | 2, in 4 of 4 tries: the one of the agent and an empty one |
| With `launch` first | 1, in 4 of 4 tries |

- iTerm2 opened an empty window beside the agent's in some of the starts without `launch`.
- After a split in iTerm2 the keyboard stayed in the old half, so that what a person typed for the agent went to the shell beside it. With `select` it goes to the agent.
- At the very first start of iTerm2 on macOS 15 the window of the agent stood behind Finder's, although iTerm2 was the active app.
- Ghostty and Alacritty started agents in the folder, in one window, without a change. Tabs and splits in Ghostty work.
- WezTerm 0.1.0 started the agent in the folder, and kitty 0.51.1 did not start: these machines have no OpenGL ("Failed to find a suitable pixel format"), and neither
  terminal shows a window there. Both still wait for somebody's Mac ([manual checks](../development/MANUAL_CHECKS.md#2-terminals-that-were-never-run)).

## Alternatives

- **Typing into the window that Terminal opens at its start.** It also gave one window. But the script has to find out that nothing else runs in it, since a window that was
  restored or has a command of its own may hold a session on another machine. `launch` never types into a window that it did not make.
- **Closing the empty window afterwards.** The same question, with a worse answer when it is wrong.
