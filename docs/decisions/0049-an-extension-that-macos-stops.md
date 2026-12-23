# 0049: The window starts a Finder extension that macOS stopped

Date: 2026-12-23. Status: decided, on `next`.

## The problem

On a new Mac with macOS 15, Finder showed no Right Here menu after `rh setup` and the first opening of the app. Nothing said why: `pluginkit` listed the extension as
switched on, and so did the doctor. The extension had no process.

`rh setup` registers the extension with `pluginkit`. When the app is opened, Launch Services registers it too, and often twice: it drops the first record some hundredths
of a second later and writes another. macOS then ends the process of the dropped record. When Finder is just starting the extension at that moment, its start fails
(`Unable to acquire process assertion`, `killing plugin`), and Finder does not try again. An update registers the extension in the same way.

## Decision

- **The window looks for the process, not only at the registration.** It asks whether the extension runs every two seconds for the first five looks after it opened, and every half
  minute from then on.
- **It registers the extension again** when that is switched on, Finder runs, and the process has been gone for two seconds. It does so three times at most for each opening of
  the window.
- **The doctor says it.** `rh doctor` warns when the extension is switched on and Finder does not run it, and names the window as the repair.
- **The person's choice stays.** The window calls `pluginkit -a` and nothing else, and does not switch on an extension that is switched off.

Opening the app is what stops the extension, so the window is there when it happens. Somebody who closes the window within four seconds gets the menu back the next time it
is opened, or when Finder starts again.

[The check in the real Finder](0044-the-real-finder-in-ci.md) ends with `rh setup` and an opening right after it, and looks for the process.

## Evidence

Measured on CI machines with version 1.5.1, on 2026-12-23. Each round removed Right Here, copied the app, ran `rh setup`, waited and opened the app. These are the numbers of
one machine for each system.

| Seconds between the setup and the opening | macOS 15: rounds without the extension | macOS 26 |
| --- | --- | --- |
| 0 | 3 of 3 | 0 of 3 |
| 0.5 | 3 of 3 | 0 of 3 |
| 1 | 3 of 3 | 0 of 3 |
| 1.5 | 2 of 3 | 0 of 3 |
| 2 to 3.5 | 0 of 12 | 0 of 12 |

What brought it back in those 11 rounds:

| What was tried | Result |
| --- | --- |
| Waiting 20 seconds | never |
| Opening the app again | never, in 3 rounds |
| Restarting Finder | at once, in 3 rounds |
| Registering it again and asking macOS to use it | at once, in 4 rounds |
| Switching it off and on | at once, in 4 rounds |

Finder keeps the process for as long as it runs itself. On a Mac that had been on for 16 days, the extension was as old as Finder.

These rounds restarted Finder after each removal. Four other machines did the same without a pause, 29 rounds in all, and kept the extension each time, and in 17 more rounds in
which `lsregister` had registered the app before the setup.

**With a Finder that goes on running, the fault is common.** Three machines with macOS 15 removed Right Here and installed it again six times each, with `rh setup` and an opening
right after it:

| Version | Rounds without the extension after 20 seconds |
| --- | --- |
| 1.5.1 | 11 of 18 |
| `next`, with the first form of this repair | 0 of 18 |

The process of the extension ended 0.2 to 0.9 seconds after the opening, in every round and with both versions. Where it came back by itself, it did so within half a second. In one
round of `next` it did not, and the window brought it back after 5.4 seconds. `pluginkit -a` alone brought it back at once in all 8 rounds in which it was tried.

The first form of the repair looked once in the first half minute. The check in the real Finder found the extension gone 17 seconds after an opening, so one look is too few: it can
come before the process ends, and it is given up when the window reads the Mac again at that moment.

With the looks at two-second intervals, the same check met the fault again on macOS 15: the extension was gone when `rh setup` and the opening had ended, and ran 6 seconds later. No
extension of the experiments came back by itself after more than half a second, so the window did it.

**Updates.** An update registers the extension in the same way. Four machines kept it after each of 39 updates, with a Finder that went on running: a copy in the place of the old
app, an update from the window and `rh update`. No update that lost the extension has been seen, so 1.5.1 got no patch for it.

## Alternatives

- **`rh setup` waits before it returns.** It would have to wait for an opening of the app that may come at any time, or never.
- **Restarting Finder.** It closes the person's windows.
- **Only a warning of the doctor.** The person would have to look for it, for a fault that the app can repair.
