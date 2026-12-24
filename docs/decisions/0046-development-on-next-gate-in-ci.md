# 0046: Development on `next`, the gate in CI, and few releases

Date: 2026-12-22. Status: accepted.

## Decision

- **`main` is what people have.** Development goes to `next`, which comes to `main` with a release.
- **CI runs the whole gate**, on each push to `next`. A Mac runs the static checks and the tests of what changes.
- **One heavy command at a time on a Mac**, with a low priority and four processes (`script/heavy.sh`).
- **A regular version at most every three weeks**, and a patch only for a serious fault.

[WORKFLOW.md](../development/WORKFLOW.md) has the rules.

## Reason

- **The Mac is shared.** Sessions of several projects build on it at the same time. The gate before each push takes the whole Mac for many minutes.
- **The releases came too fast.** Each one asks everybody to update, and a day is too short to find a fault.
- **The checks came too late.** The panel was finished, described and translated into 30 languages before one action had been started from it in the real Finder.

## Evidence

- On 2026-12-22 a build of the app alone was stopped after 15 minutes on this Mac, unfinished. An hour later the load average over 15 minutes was 23, with 14 processors, and 2.8 GB were swapped out.
- The same day a test suite with its build took 49 seconds with a low priority and four processes, while another project was building.
- CI needed 20 minutes for the gate and the check in Finder, one after the other: 6 minutes of tests and 10 of building the app. They run beside each other now.
- Twelve versions appeared between 2026-11-12 and 2026-12-22, six of them on 2026-11-29.
- The check in the real Finder needs 85 seconds once the app is built.
- 1.6.0 came out on 2026-12-24, two days after 1.5.0 and not after three weeks, because the owner asked for it. It had passed the same checks as any version.

## Alternatives

- **The gate on the Mac before each push**, as before. It is the same work as in CI, done twice, and it slows down everybody else on the Mac.
- **Development on `main`.** The README and the guides on `main` are what people read on GitHub. They would describe functions that no download has.
- **A lock for each project.** Two projects would still build at the same time. The name of the lock says nothing of Right Here, so other projects can use the same one.
- **A CI machine of our own.** The hosted ones are free for a public repository, and they are thrown away after a job, which the check in Finder needs.
- **A release for each finished function.** It brings a function to people sooner. It also brought six versions in one day.
