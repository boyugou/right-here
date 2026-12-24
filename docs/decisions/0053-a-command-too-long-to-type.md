# 0053: A command that is too long to type goes through a file

Date: 2026-12-23. Status: decided, on `next`.

## The problem

Ghostty, Terminal and iTerm2 type the agent's line into a new session while its shell is still starting. macOS keeps 1024 bytes of such a line and drops the rest,
Return included (`CanonicalLineLimitTests`), so a longer line was refused. The folder, the command, the request and every name share these bytes:

- 22 screenshots (`@"Screenshot 2026-12-23 at 16.45.30.png"`) fill them, although a request or a preset can name 50 items;
- so does a request of about 300 Chinese characters.

[Asking an agent](0051-ask-an-agent-from-the-panel.md) about many files is what somebody does who has just selected many files, and it was refused in the three terminals that most people use.

## Decision

**A line that does not fit is written to a file, and `source <file>` is typed.** The shell of the session runs the line itself, so the person's aliases, functions and `PATH` apply
as before, the agent has the terminal, and the shell stays in the folder afterwards. A line that fits is typed as it was: it can be read in the window and called again with the up arrow.

- The file is `~/Library/Caches/right-here/command-<n>`, which no backup keeps, in a folder that only the person can open (0700), with a mode that only they can read (0600). It is
  made with `O_EXCL`, so two launches at once never share one: the second one is planned again with the next name.
- **It does not stay.** Its first line deletes it (`/bin/rm -f`, by its path, since `rm` can be an alias that asks). `rh` deletes it when the terminal could not be asked. One whose
  window was closed before the shell read it goes with the next long command after a day.
- The line in it is the one that would have been typed, with the same quoting and after the same checks. Nothing else can be put in the file: the plan names it, and `rh run --dry-run` shows
  it with its contents.
- What a person writes, a request or the prompt of a preset, may still have 4000 bytes, and a request 50 items. The names no longer count towards these 4000 bytes: 20 long names
  used them up. With them a prompt may have 64,000 bytes, which 50 of the longest paths of macOS (1024 bytes) do not reach.

WezTerm, kitty and Alacritty are handed the line as an argument and need no file.

## What was measured

On macOS 27.2, on a pseudo-terminal, with an empty home whose startup file makes the agent an alias and `rm` an alias for `rm -i`: a request of more than 6000 bytes arrived whole in zsh, bash, tcsh, fish 4.10 and nushell
0.118. The agent had the terminal on all three streams, and the file was gone. nushell keeps the backslash of `\!`, as it does in a typed line.

In the real terminals, on the machines of CI with macOS 15 and 26 (2026-12-24, `script/desktop_terminals.sh`): `rh` was given 50 screenshots with a request, 2063 bytes in all. In iTerm2, Ghostty,
Terminal and Alacritty the agent got every byte of it, and no file was left. The window shows one short line, `source /Users/…/Library/Caches/right-here/command-1`.

elvish, PowerShell and dash have no `source`. A terminal that runs one of them says so and starts nothing, as with the `&&` of a typed line.

## Alternatives

- **Wait until the shell is ready, then type.** Nothing says when it is: a startup file can take seconds, and the terminals do not tell.
- **Only the request in a file** (`claude "$(cat …)"`). Each shell writes that differently.
- **The files as a list that the agent reads.** The mentions are what an agent opens by itself, and a list would stay on the disk for as long as the agent works.
- **A program of ours that starts the agent.** It would not know the person's aliases, which is why the line is typed at all.
