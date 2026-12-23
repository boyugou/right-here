# 0049: The window starts a Finder extension that macOS stopped

Date: 2026-12-23. Status: decided, on `next`.

## The problem

On a new Mac with macOS 15, Finder showed no Right Here menu after `rh setup` and the first opening of the app. Nothing said why: `pluginkit` listed the extension as
switched on, and so did the doctor. The extension had no process.

`rh setup` registers the extension with `pluginkit`. When the app is opened, Launch Services registers it too, and often twice: it drops the first record some hundredths
of a second later and writes another. macOS then ends the process of the dropped record. When Finder is just starting the extension at that moment, its start fails
(`Unable to acquire process assertion`, `killing plugin`), and Finder does not try again. An update registers the extension in the same way.

## Decision

- **The window looks for the process, not only at the registration.** Two seconds after it opened, and every half minute from then on, it asks whether the extension runs.
- **It registers the extension again** when that is switched on, Finder runs, and the process has been gone for two seconds. It does so once for each opening of the window.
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

It is a matter of timing, and of the machine. A second machine with macOS 15 did the same without a pause 10 times and kept the extension each time, although the log shows the two
records there too. It also kept the extension after each of 15 updates: a copy in the place of the old app, an update from the window and `rh update`. That is no proof that an
update is safe, since the fault did not show on that machine at all.

Not measured yet: `pluginkit -a` without the call that asks macOS to use the extension, and updates on a machine that has the fault.

## Alternatives

- **`rh setup` waits before it returns.** It would have to wait for an opening of the app that may come at any time, or never.
- **Restarting Finder.** It closes the person's windows.
- **Only a warning of the doctor.** The person would have to look for it, for a fault that the app can repair.
