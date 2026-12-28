# 0044: The real Finder is looked at on a CI machine

Date: 2026-12-22. Status: decided.

## Decision

`script/desktop_check.sh` installs the built or published app on a machine that GitHub hosts and does what a new person does: it presses Set Up in the
window, chooses Open in Terminal, New File, Claude Code Here, an agent preset and a Quick Action from the menus of the real Finder, answers macOS's questions,
and uses the action panel.
It keeps screenshots and the doctor's report. It fails when one of these does not do its work, when an empty window of Terminal stands beside the agent, and
when the doctor finds a fault with the extension or the panel. The `desktop` job of `ci.yml` runs it on macOS 15 and
macOS 26, on each push to `next` and when somebody asks for it with the `desktop` input.

`script/desktop_terminals.sh` ([0047](0047-terminals-tried-in-ci.md)) and `script/desktop_store.sh` ([0055](0055-the-store-edition-does-more.md)) do the same with other
terminals and with the App Store edition, under the same rules.

These are the only places where the project moves a pointer. The scripts and their tool stop at once unless `GITHUB_ACTIONS` is `true` and
`RUNNER_ENVIRONMENT` is `github-hosted`. They send no Apple events: `open` shows the folder, and the place to click comes from the list
of windows.

## Reason

The tests cover the planning, the config and the window's model. No test shows the menu that Finder draws, because that needs an
installed app, a switched-on extension and a click. Until now only a person at a Mac could look, and the rule against driving a
desktop protects that Mac. A hosted machine has no owner whose windows could be disturbed, and it is deleted after the job.

## Evidence

The first run (2026-12-22, macOS 15 and macOS 26) showed the menu on the background of a folder, the menu on a file and the window. It also
found a fault that no test and no used Mac had shown. On a new Mac the window opened with "Some checks need your attention",
because macOS lists the extension twice at its one location once the app has been opened.

At first the script ran `rh setup` and only looked at the menu. When it began to press Set Up and to choose from the menu (2026-12-23), it found that the first
page showed the names of the terminal and the editor as "Ter…" and "Tex…" on macOS 15, and an empty window of Terminal beside each first agent
([0047](0047-terminals-tried-in-ci.md)). The first question of macOS about controlling the terminal, which no Mac of ours could show again, is answered in each run.

## Alternatives

- **On a developer's Mac.** It would take over the desktop in use and replace the installed app.
- **A virtual machine on a developer's Mac.** It is as safe, and needs an image of about 30 GB per macOS version that somebody keeps up
  to date.
- **Only on demand**, as at first. The panel was then finished and translated before one action had been started from it in Finder, and what the check asserts
  needs no person. Pull requests and `main` still go without it: a click on a desktop can fail for reasons that have nothing to do with the change.
