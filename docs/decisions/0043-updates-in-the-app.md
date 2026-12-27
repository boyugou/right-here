# 0043: The direct edition updates itself, and asks before it looks

Date: 2026-12-22. Status: decided. Replaces [0036](0036-find-a-published-update.md).

## Decision

**It asks first.** Right Here makes no network connection until the person answers a question on the Overview, which appears once
everything is set up. The answer is `updates.check` in the config. No answer is the same as no. The switch then stands among the
settings of the Overview. **Check for Updates…** in the app menu and `rh update` ask GitHub at once, because the person said so.

**A click carries the check.** Nothing of Right Here stays running, and that stays so. With `updates.check = true`, `rh` asks GitHub
after the action of a click in Finder is done, at most once in 24 hours. Without an answer it asks again after four hours. The window
asks when it opens and a check is due.

**The Finder menu says so.** The result is a version number in `update.json`. The Finder extension, which has no network access,
reads it with the config and adds one last line, "Update to Right Here 1.5.1…", which opens the window. **Skip This Version** takes the
line away.

**The signature decides.** An installation downloads the disk image, and installs it only when all of this holds:

1. The image has the size that GitHub named, is signed with a Developer ID of the team that signed the running copy, and is notarized.
2. The app copied out of it passes the same test with the bundle identifier of Right Here, down to every nested program.
3. It has the version that was offered, which is newer than the running one, and it runs on this macOS.

The copy takes the place of the app in one step (`renamex_np` with `RENAME_SWAP`). What is in place is checked again, and the old app
comes back when that fails. The addresses are made from the version number and never taken from GitHub's answer.

**The answer is a file of the release.** `script/publish_release.sh` attaches `release.json` to each release, and `rh` and the window read it from
`releases/latest/download/`. 1.5.0 and 1.5.1 asked GitHub's API. The API answers one network address 60 times an hour, and an office, a proxy or a VPN
shares one, so the check can fail there. It did on a CI machine on 2026-12-23, whose address other machines of GitHub share. A download has no such limit. It is a request to the same place, and it is
trusted as little.

**Long notes are given by name.** The card of an update shows what changed and has its button below. With the 4,900 characters of 1.6.0 the button was
below the edge of the window, on macOS 15 and 26, in the check of the update from 1.5.1 on 2026-12-25. The notes of 1.6.0 on GitHub, which 1.5 reads, were
changed on the same day: the names of the first eight changes, then the comment that ends what 1.5 shows, then all changes. `script/publish_release.sh` makes
both this text and `release.json` that way when the notes are longer than 900 characters. With the short notes the button was in sight on both systems, and a
click on it updated 1.5.1 to 1.6.0 (2026-12-27): the window opened again and said so, the menu had its new line, and a Quick Action started an agent.

**One module has the network code.** `RightHereUpdates` is linked by the app and `rh`. The Finder extension, the MCP server and the App
Store edition do not link it, and `script/verify_package_contract.py` fails when one does or when network code appears elsewhere.

**An assistant cannot allow it, and neither can the sync folder.** `updates.check` is on the list of settings that an AI assistant proposes
and a person applies. A pull from the sync folder that would switch it on waits for a yes, as one that starts a new command does.

## Why 0036 did not hold

0036 kept network access out and sent people to the website. A copy in daily use still was 1.3.0, with nine later releases
published. Those releases fix faults of the Finder menu. A person who has to compare two numbers by hand does not get the fixes.

## Alternatives

- **GitHub's API with an account's token.** It allows more questions. The app would then hold a credential, or ask people for one.
- **A file on the website.** It has no limit either. It would be a second place that a release has to change, and could name a version that is not there.
- **Sparkle.** It is the usual framework, and it solves more than this app needs: feeds, deltas, installers with administrator rights,
  and helper programs inside the bundle. It brings a second signing key to keep, and an appcast to publish beside the GitHub release.
  Apple's signature and notarization already say who made the file. The code here is about 400 lines with tests for each refusal.
- **A background agent or a login item.** It would find updates without a click. It would also be the first thing of Right Here that
  stays running, for a tool that somebody who never clicks does not need new.
- **Installing without asking.** The app has permission to control terminals. A person should see that it changes.
- **Homebrew only.** `brew upgrade` works for people who installed it that way. The cask now says `auto_updates true`, so Homebrew leaves
  the app alone unless its name is given.

## Evidence

Measured on macOS 27.2 with a build of this branch that called itself 1.4.5, signed with the developer's certificate, in a temporary
folder with a temporary `RH_HOME`:

- `rh update --check` answered in 0.6 seconds. `rh update` replaced the app with the published 1.4.6 in 3.6 seconds. Gatekeeper then
  accepted it as "Notarized Developer ID". No volume stayed mounted, and nothing was left beside the app.
- The published image passes the test for the team and the notarization. The same image with one byte changed is refused. So are an app of
  Apple, the App Store edition and an unsigned bundle.
- The exchange keeps an open file readable: a process that reads the old bundle goes on reading it.
- A process of the same developer exchanged two notarized copies, and the log shows no request for the App Management permission.
- `hdiutil attach` and `detach` print that `diskutil` takes their place. The installer asks `diskutil` when `hdiutil` fails, since an installed copy
  could not open the update that would teach it the new command.

Not measured: the same exchange in `/Applications`, started from the window. [Manual checks](../development/MANUAL_CHECKS.md), section
14, has the steps. When macOS refuses the exchange, the installed app stays as it was, and the window links to the download.
