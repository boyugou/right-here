# How we work

The reasons and the measurements are in [ADR 0046](../decisions/0046-development-on-next-gate-in-ci.md).

## Branches

| Branch | What it holds |
| --- | --- |
| `main` | What people have: the newest release, its README and its guides. It changes with a release, or with an urgent fix. |
| `next` | Finished work for the next version. Development starts here and comes back here. |
| `topic/<name>` | One piece of work that takes more than a day, or that a second session does beside the first. |
| `experiment/<name>` | A question to macOS or to CI. It is never merged. Write down the answer in a decision record, then delete the branch on GitHub. |

- Each session works in a checkout of its own: `git worktree add ../right-here-<name> -b topic/<name> origin/next`. A checkout has its own build folder of
  about 3 GB, so remove it when the work is on `next`.
- Bring a topic to `next` when its feature works from end to end, with its tests, its texts and its guides. Rebase it first. Do not merge half of a feature.
- Fetch before you push. If another session was faster, rebase and look at what it changed.

## What runs where

| When | What | Where | Time |
| --- | --- | --- | --- |
| Before each commit | `script/verify_static.sh` | This Mac | 10 seconds |
| While you work | The tests of what you change: `script/heavy.sh swift test --filter <suite>` | This Mac | 15 to 60 seconds |
| After a change to a screen | `script/preview_setup.sh` | This Mac | 1 minute |
| Each push to `next` | The whole gate: all tests on macOS 15 and 26, both editions of the app, the check in the real Finder | CI | 15 minutes |
| After a change to a protection | `gh workflow run ci.yml --ref <branch> -f mutations=<the commit of the last check that passed>` | CI | an hour or more |
| Before a release | `script/verify_all.sh` and the signed build | This Mac | 20 minutes or more |

- **Push in batches.** One push for one finished piece of work. A new push stops the run of the one before it.
- **Go on while CI runs.** Do not wait for it. When it fails, fix that before anything else.
- **CI is shared too.** The account has five macOS machines at a time for all its projects, and one push to `next` uses up to three. So the mutation check uses two, and a
  check in Finder of an app that is built already (`-f desktop=<number of its run>`) is better than a new build.
- **Keep what the mutation check learned.** `script/mutations/killers.json` has the tests that noticed each mutant. The next check runs these first, and a mutant takes the time
  of a build and not of the whole suite, which is three minutes on a machine of CI. Get the files of a run with `gh run download <run> -p 'mutation-killers-*'`, take them over
  with `script/mutation_check.py --learn */killers.json`, and commit the result. The 442 mutants of 1.6 took 3 hours and 20 minutes of machine time with them. Without them, 412 did not end in 22 hours.
- **Do not repeat on this Mac what CI does.** The whole gate on this Mac is for a release and for a time without CI.

## Several sessions on one Mac

Other projects are built on this Mac at the same time.

- **Start heavy work through `script/heavy.sh`.** One such command runs at a time. It has a low priority and uses four processes. The scripts that build the app do this
  themselves. A command that has to wait says for what.
- **Never stop a process that you did not start.** Do not empty shared caches.
- **A test must not fail because the machine is busy.** Prove a result and not a time: what a step left behind, or that it says it was stopped. Where only a time tells the
  fault, let the fault take a minute and put the limit just below that. Measure what a computation costs in processor time (`processorSeconds`). The mutation check lists the
  tests that failed beside the whole suite and passed alone. A task that a test starts can begin minutes later when the whole suite runs on a machine of CI (131 to 186
  seconds were seen), so give a check of an age the time it is to be judged at.
- **Look at the load before a long build** (`uptime`). When it is more than twice the number of processors, do work that needs no build, or let CI build.

## When a version is released

A person who gets an update should notice something. So releases are few, and each one is finished.

**A regular version** needs all of these:

1. It has something new that is worth a sentence to a person, and that works from end to end.
2. Three weeks have passed since the last regular version.
3. The newest feature has been on `next` for a week, and only fixes came after it.
4. The gate, the check in the real Finder and the mutants of all files that changed since `main` (`-f mutations=origin/main`) pass on the commit.
5. No known fault would meet a person in the first five minutes.

The owner can ask for a version sooner. Then points 2 and 3 do not count, and the other three still do.

**A patch** goes out at once, from `main`, and only for one of these in the released version:

- data is lost, or something runs that must not run;
- a main function fails for many people, or on a version of macOS that we support;
- the update itself fails.

Everything else waits for the regular version. [RELEASING.md](RELEASING.md) has the steps.

## When a check fails

Find out first whether the product or the check is at fault. Look at what the check did, not only at its result: its pictures, its log and the events it sent. A decision record once named a
fault of the action panel that was a fault of our own tool, and it hid two real ones ([ADR 0045](../decisions/0045-a-panel-where-finder-shows-no-menu.md)).
