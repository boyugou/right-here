#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# ///
"""Check that the tests notice when a protection is taken away.

Each mutant below removes or weakens one protection the security notes (docs/DESIGN.md, section 9) rely on:
quoting that escapes a quote, the refusal of a path that does not exist, the MCP budget, the probe request's
atomic claim and expiry, and so on. The script applies the change to a throwaway clone of HEAD, runs the whole
test suite, and expects a test to fail. A mutant the tests do not notice is a hole in the tests; a mutant whose
pattern no longer matches the code, or that does not compile, needs its entry updated (the code moved).

The test that fails is named in the output. A test whose result depends on how busy the machine is (LOAD_SENSITIVE)
fails on a loaded one whatever the code says, so a mutant that only it notices is run once more and, if that
fails the same way, reported as inconclusive instead of killed.

Slow the first time (the clone builds from scratch); then a mutant takes as long as the whole suite, a minute or more. The tests that
killed a mutant are remembered in `.build/mutation-killers.json` (not tracked): the next run of that mutant runs only them first, in a
few seconds, and runs the whole suite only when they pass. Run it after touching quoting, planning, the MCP server, the process runner
or the Finder probe.

    ./script/mutation_check.py              all mutants
    ./script/mutation_check.py --list       what they are
    ./script/mutation_check.py --check      whether every pattern still matches exactly once in the tree (seconds; the gate runs it)
    ./script/mutation_check.py 3 7          only these
    ./script/mutation_check.py --changed origin/main              only those of files that differ from that commit
    ./script/mutation_check.py --changed origin/main --shard 2/4  the second of four parts of them: CI runs the parts beside each other

From day to day CI runs it (docs/development/WORKFLOW.md). On a Mac that somebody works on it has a low priority.
"""
import argparse
import json
import os
import pathlib
import pwd
import re
import signal
import subprocess
import sys
import tempfile
import time

from mutations import MUTANTS

ROOT = pathlib.Path(__file__).resolve().parent.parent



# Tests whose result depends on how busy the machine is (they leave a margin of a second or two for a process to be
# stopped), so on a loaded one they fail whatever the code does. Both of these hold the window busy with slow answers and
# then wait on it: with every suite running at once they were the only "killers" of three sync mutants (2026-11-04), which on
# an idle machine the tests written for them killed in seconds while these two passed.
LOAD_SENSITIVE: set[str] = {
    "aBlockThatRestsWhileTheWindowIsBusyIsWrittenWhenThePageIsLeftAsWell",
    "aChangeThatIsCalledOffWhileItWaitsIsNotSaidToBeBusyAndDoesNotSpinForTheRest",
    # Times a real `rh` against a two-second limit.
    "aShortcutStoppedAtItsLimitLeavesNothingOfItsActionRunning",
    # Time a read of a config against three seconds of processor time; each bound also has a test that does not time anything (`ConfigBoundsTests`).
    "aLongTableHeaderIsReadInTimeThatGrowsWithTheText",
    "aLongUnknownKeyIsReadInTimeThatGrowsWithTheText",
    "aLongIdNextToALongReferenceIsReadInTimeThatGrowsWithTheText",
    "theMenuForFilesFromALongMenuListIsBuiltQuickly",
    "theConfigReadThatTheFinderMenuWaitsForStaysFastForALongTableHeader",
    "manyAgentsOfTheConfigsOwnAreReadInTimeThatGrowsWithTheText",
    "aCopyThatDefinesManyAgentsIsLookedAtQuickly",
}


def failed_tests(output: str) -> set[str]:
    """The tests a run reports as failed. Swift Testing prints `✘ Test name() failed`, `✘ Test name(argument:) recorded an issue ...`
    (a parameterized test), `✘ Test "display name" ... failed` and, for one case of a parameterized test, `✘ Test case ... to "display name" failed`."""
    names: set[str] = set()
    for match in re.finditer(r'✘ Test (?:case .*? to "([^"]+)"|(\w+)\([^)]*\)|"([^"]+)")', output):
        names.add(next(group for group in match.groups() if group))
    return names


def tests_for(file: str) -> list[str]:
    """What to hand `swift test` for a mutant of `file`. The files of `Apps/` are compiled into the package only as the `AppModel` target, which no other test target links, so
    the tests of that target are the ones that can notice a change in them. The updates have tests of their own, and the window and `rh update` are what else links them.
    Every other file is looked at by the whole suite."""
    if file.startswith("Apps/"):
        return ["--filter", "AppModelTests"]
    if file.startswith(("Sources/RightHereUpdates/", "Sources/RightHereCore/Updates/")):
        return ["--filter", "RightHereUpdatesTests|AppReleaseTests|SetupModelUpdateTests|UpdateCLITests"]
    return []


def run_tests(clone: pathlib.Path, only: list[str] = []) -> tuple[str, bool]:
    """`swift test` in the clone: what it printed, and whether it had to be killed for hanging."""
    # Its own session, so that on a hang the test host and every rh it started are stopped together.
    # A run that is killed can be cut inside a multi-byte character (the checkmarks of the test report are three bytes), so what cannot
    # be decoded is replaced and not an error: strict decoding crashed this script on the very hang it is there to report.
    # The tests make their folders in TMPDIR: one of this run's own, so that what a test started and left behind can be found by it afterwards.
    # A mutant that takes away a time limit left a git hanging on a named pipe in such a folder; the test that started it ended, and the git was
    # found twelve hours later, in a process group and session of its own, which the kills below do not reach.
    scratch = clone.parent / "tmp"
    scratch.mkdir(exist_ok=True)
    environment = dict(os.environ, TMPDIR=str(scratch) + "/")
    jobs = ["-j", os.environ["JOBS"]] if os.environ.get("JOBS") else []
    process = subprocess.Popen(["swift", "test", *jobs, *only], cwd=clone, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, errors="replace", start_new_session=True, env=environment)
    try:
        output, _ = process.communicate(timeout=900)
        return output, False
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        # The test helper that SwiftPM starts is in a process group of its own, so the group above does not reach it: it was found four hours later, orphaned, still holding the
        # clone. Its command names a test bundle inside the clone. (macOS's pkill cannot choose by session.)
        subprocess.run(["pkill", "-KILL", "-f", str(clone)], check=False)
        output, _ = process.communicate()
        return output, True
    finally:
        subprocess.run(["pkill", "-KILL", "-f", str(scratch)], check=False)


KILLERS = ROOT / ".build" / "mutation-killers.json"


def remembered_killers() -> dict[str, list[str]]:
    try:
        return json.loads(KILLERS.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def remember_killers(name: str, killers: list[str]) -> None:
    """Keeps the tests that killed `name`, for the next run. Only names that `--filter` can find (a function's name, not a display name)."""
    usable = [k for k in killers if re.fullmatch(r"\w+", k)][:8]
    if not usable:
        return
    known = remembered_killers()
    known[name] = usable
    KILLERS.parent.mkdir(parents=True, exist_ok=True)
    KILLERS.write_text(json.dumps(known, indent=1, sort_keys=True), encoding="utf-8")


def real_home_fingerprint() -> dict[str, object]:
    """What a setup that reached the real home would change: the runner script, the command link and the Quick Actions of this account.

    A mutant removes the protection a test is for and runs the test, so a test that expects `rh setup` to be refused can, under a mutant, be the one that
    sets up the real home (once it replaced the real runner script with one that pointed into the throwaway clone). The tests give `rh` a trial home and
    `rh` refuses the real home from a test (`RealHomeGuard`); this notices it if that is not enough.
    """
    home = pathlib.Path(pwd.getpwuid(os.getuid()).pw_dir)
    # Not the folder of the Services itself: its date changes when anything else is installed there, and the run would stop for it.
    watched = [home / "Library/Application Scripts/com.boyugou.righthere.FinderExtension/rh-run", home / ".local/bin/rh"]
    watched += sorted((home / "Library/Services").glob("Right Here*")) if (home / "Library/Services").is_dir() else []
    state: dict[str, object] = {}
    for path in watched:
        try:
            info = path.lstat()
            state[str(path)] = (info.st_mtime_ns, os.readlink(path) if path.is_symlink() else None)
        except OSError:
            state[str(path)] = None
    return state


def choose(numbers: list[int], changed: set[str] | None, shard: str | None) -> list[int]:
    """The mutants to try: the numbers that are named, or all; of these the ones in a changed file; of these every n-th."""
    chosen = sorted(set(numbers)) if numbers else list(range(len(MUTANTS)))
    if changed is not None:
        chosen = [index for index in chosen if MUTANTS[index][1] in changed]
    if shard:
        part, parts = (int(number) for number in shard.split("/"))
        if not 1 <= part <= parts:
            sys.exit(f"error: there is no part {shard}")
        chosen = chosen[part - 1::parts]
    return chosen


def main() -> int:
    parser = argparse.ArgumentParser(description="Check that the tests notice when a protection is taken away.")
    parser.add_argument("numbers", nargs="*", type=int, help="only these mutants")
    parser.add_argument("--list", action="store_true", help="what the mutants are")
    parser.add_argument("--check", action="store_true", help="only whether every pattern matches the tree exactly once")
    parser.add_argument("--changed", metavar="COMMIT", help="only the mutants of files that differ from this commit")
    parser.add_argument("--shard", metavar="PART/PARTS", help="only one part of them")
    options = parser.parse_args()
    if options.list:
        for index, (name, file, _old, _new) in enumerate(MUTANTS):
            print(f"{index:2}  {name}  ({file})")
        return 0
    if options.check:
        # A line that was changed leaves its entry matching nothing, and a run of two hours skips it: found by a review, a hundred minutes into a run.
        problems = []
        for index, (name, file, old, new) in enumerate(MUTANTS):
            path = ROOT / file
            if not path.exists():
                problems.append(f"[{index}] {file} is not there: {name}")
                continue
            occurrences = path.read_text(encoding="utf-8").count(old)
            if occurrences != 1:
                problems.append(f"[{index}] the pattern for \"{name}\" is in {file} {occurrences} times, not once")
            if old == new:
                problems.append(f"[{index}] the pattern for \"{name}\" is the same as its replacement")
        if problems:
            print("\n".join(problems), file=sys.stderr)
            return 1
        print(f"ok: all {len(MUTANTS)} mutation entries match the tree exactly once")
        return 0
    changed = None
    if options.changed:
        differ = subprocess.run(["git", "diff", "--name-only", f"{options.changed}...HEAD"], cwd=ROOT, check=True, capture_output=True, text=True)
        changed = set(differ.stdout.splitlines())
    chosen = choose(options.numbers, changed, options.shard)
    if not chosen:
        print("ok: no mutant is in what was chosen")
        return 0
    if os.environ.get("CI") != "true":
        os.nice(10)
        os.environ.setdefault("JOBS", "4")
    print(f"{len(chosen)} of {len(MUTANTS)} mutants", flush=True)

    problems: list[str] = []
    home_before = real_home_fingerprint()
    with tempfile.TemporaryDirectory(prefix="rh-mutation-") as folder:
        clone = pathlib.Path(folder) / "clone"
        subprocess.run(["git", "clone", "--quiet", "--local", str(ROOT), str(clone)], check=True)
        for index, (name, file, old, new) in enumerate(MUTANTS):
            if index not in chosen:
                continue
            path = clone / file
            original = path.read_text(encoding="utf-8")
            occurrences = original.count(old)
            if occurrences != 1:
                problems.append(f"[{index}] the pattern for \"{name}\" is in {file} {occurrences} times, not once; make it match exactly once")
                print(f"[{index}] SKIPPED: {name}", flush=True)
                continue
            path.write_text(original.replace(old, new, 1), encoding="utf-8")
            started = time.time()
            remembered = remembered_killers().get(name, [])
            try:
                output, hung = "", False
                # The tests that killed this mutant last time first: a few seconds instead of the whole suite. Only a failure of one of them counts.
                if remembered:
                    output, hung = run_tests(clone, ["--filter", "|".join(remembered)])
                    if hung or not (failed_tests(output) & set(remembered)) - LOAD_SENSITIVE:
                        output, hung = "", False
                if not output:
                    # A run in which only a load-sensitive test failed says nothing, so it is tried once more.
                    for _ in range(2):
                        output, hung = run_tests(clone, tests_for(file))
                        if hung or failed_tests(output) - LOAD_SENSITIVE or "\u2718 Test" not in output:
                            break
            finally:
                path.write_text(original, encoding="utf-8")
            home_after = real_home_fingerprint()
            changed = sorted(name_ for name_ in home_before.keys() | home_after.keys() if home_before.get(name_) != home_after.get(name_))
            if changed:
                print(f"[{index}] STOPPED: this mutant (\"{name}\") changed the real home: {', '.join(changed)}.\n"
                      "Repair it with `Right Here.app/Contents/Helpers/rh setup` from the installed app, and make the test that did it give `rh` a trial home (RH_HOME).", file=sys.stderr)
                return 2
            killers = sorted(failed_tests(output) - LOAD_SENSITIVE)
            if hung:
                status = "HUNG"
                problems.append(f"[{index}] the tests hung instead of failing for: {name} ({file})")
            elif killers:
                status = f"killed by {killers[0]}" + (f" and {len(killers) - 1} more" if len(killers) > 1 else "")
                remember_killers(name, killers)
            elif "unexpected signal code" in output:
                # A test host that dies by a signal (SIGPIPE, SIGBUS) is as good as a failed test.
                status = "killed (the test host died)"
            elif "\u2718 Test" in output:
                status = "INCONCLUSIVE"
                problems.append(f"[{index}] only a load-sensitive test failed for: {name} ({file}); run it again when the machine is quieter")
            elif re.search(r"^error: |\.swift:\d+:\d+: error:", output, re.M):
                # A passing test run prints "error:" too (in the names of cases about error messages), so only a
                # compiler diagnostic or SwiftPM's own "error: " line counts.
                status = "DOES NOT COMPILE"
                problems.append(f"[{index}] \"{name}\" does not compile; fix the entry")
            else:
                status = "SURVIVED"
                problems.append(f"[{index}] no test noticed that: {name} ({file})")
            print(f"[{index}] {status} in {time.time() - started:.0f}s: {name}", flush=True)

    if problems:
        print("\n" + "\n".join(problems), file=sys.stderr)
        return 1
    print(f"ok: every one of {len(chosen)} removed protections made a test fail")
    return 0


if __name__ == "__main__":
    sys.exit(main())
