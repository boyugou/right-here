# 0044: The real Finder is looked at on a CI machine

Date: 2026-12-22. Status: decided.

## Decision

`script/desktop_check.sh` installs the built or published app on a machine that GitHub hosts, runs `rh setup`, right-clicks in the real
Finder, uses the action panel and opens the window. It keeps screenshots and the doctor's report. It fails when the doctor finds a
fault with the extension or the panel, when the panel makes no file or copies no path, and when the panel does not end. The `desktop` job of `ci.yml` runs it on macOS 15 and
macOS 26, on each push to `next` and when somebody asks for it with the `desktop` input.

It is the one place where the project moves a pointer. The script and its tool stop at once unless `GITHUB_ACTIONS` is `true` and
`RUNNER_ENVIRONMENT` is `github-hosted`. It sends no Apple events: `open` shows the folder, and the place to click comes from the list
of windows.

## Reason

The tests cover the planning, the config and the window's model. No test shows the menu that Finder draws, because that needs an
installed app, a switched-on extension and a click. Until now only a person at a Mac could look, and the rule against driving a
desktop protects that Mac. A hosted machine has no owner whose windows could be disturbed, and it is deleted after the job.

## Evidence

The first run (2026-12-22, macOS 15 and macOS 26) showed the menu on the background of a folder, the menu on a file and the window. It also
found a fault that no test and no used Mac had shown. On a new Mac the window opened with "Some checks need your attention",
because macOS lists the extension twice at its one location once the app has been opened.

## Alternatives

- **On a developer's Mac.** It would take over the desktop in use and replace the installed app.
- **A virtual machine on a developer's Mac.** It is as safe, and needs an image of about 30 GB per macOS version that somebody keeps up
  to date.
- **Only on demand**, as at first. The panel was then finished and translated before one action had been started from it in Finder, and what the check asserts
  needs no person. Pull requests and `main` still go without it: a click on a desktop can fail for reasons that have nothing to do with the change.
