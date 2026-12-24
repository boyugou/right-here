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

The test that fails is named in the output. A test whose result depends on how busy the machine is fails beside two thousand others whatever
the code says, so a test that failed is run again without the rest of the suite and counts only when it fails again. What passed then is
listed at the end: such a test needs a limit that a busy machine cannot reach.

A test that fails without any mutant fails with each of them too, and then every protection looks tested. So the tests that killed a mutant are run once
more at the end on the code as it is, and one that fails there counts for nothing.

Slow the first time (the clone builds from scratch); then a mutant that needs the whole suite takes a minute or more, and three on a machine of
CI. The tests that killed a mutant are remembered in `script/mutations/killers.json`: the next run of that mutant, on any machine, runs only them
first, in a few seconds, and runs the whole suite only when they pass. Commit that file with the change it belongs to. A run of CI cannot, so each
part of it leaves its file as an artifact for `--learn`. Run the check after touching quoting, planning, the MCP server, the process runner or the
Finder probe.

    ./script/mutation_check.py              all mutants
    ./script/mutation_check.py --list       what they are
    ./script/mutation_check.py --check      whether every pattern still matches exactly once in the tree (seconds; the gate runs it)
    ./script/mutation_check.py 3 7          only these
    ./script/mutation_check.py --changed origin/main              only those of files that differ from that commit
    ./script/mutation_check.py --changed origin/main --shard 2/4  the second of four parts of them: CI runs the parts beside each other
    ./script/mutation_check.py --learn */killers.json             take over what other machines remembered

From day to day CI runs it (docs/development/WORKFLOW.md). On a Mac that somebody works on it has a low priority.
"""
import argparse
import collections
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


def failed_tests(output: str) -> set[str]:
    """The tests a run reports as failed. Swift Testing prints `✘ Test name() failed`, `✘ Test name(argument:) recorded an issue ...`
    (a parameterized test), `✘ Test "display name" ... failed` and, for one case of a parameterized test, `✘ Test case ... to "display name" failed`."""
    names: set[str] = set()
    for match in re.finditer(r'✘ Test (?:case .*? to "([^"]+)"|(\w+)\([^)]*\)|"([^"]+)")', output):
        names.add(next(group for group in match.groups() if group))
    return names


def functions_of(tests: set[str], clone: pathlib.Path) -> dict[str, str]:
    """The function of each test, which is what `--filter` finds. A test with a display name is reported by that name, so its function is looked up in the source."""
    functions: dict[str, str] = {}
    for source in (clone / "Tests").rglob("*.swift"):
        text = source.read_text(encoding="utf-8")
        for name in tests - functions.keys():
            # In the source a quote inside the name is escaped.
            at = text.find('@Test("' + name.replace("\\", "\\\\").replace('"', '\\"') + '"')
            if at >= 0 and (function := re.search(r"\bfunc (\w+)", text[at:])):
                functions[name] = function.group(1)
    # The rest are names of functions already (a display name can be one word too).
    functions.update({name: name for name in tests - functions.keys() if re.fullmatch(r"\w+", name)})
    return functions


def fail_again(tests: set[str], clone: pathlib.Path) -> set[str]:
    """Which of `tests` fail again when they are run without the rest of the suite. A test that cannot be found by its name is believed."""
    functions = functions_of(tests, clone)
    output, hung = run_tests(clone, ["--filter", "|".join(rf"/{function}\(" for function in sorted(set(functions.values())))]) if functions else ("", False)
    # A test that hangs without its protection, or takes the whole process down, did not pass.
    if hung or "unexpected signal code" in output:
        return tests
    return {name for name in tests if name not in functions} | (failed_tests(output) & tests)


def unproven(killers: dict[int, list[str]], failing: set[str]) -> list[int]:
    """The mutants that only tests of `failing` noticed: the ones that fail without a mutant too."""
    return sorted(index for index, tests in killers.items() if set(tests) <= failing)


def failing_as_it_is(killers: dict[int, list[str]], clone: pathlib.Path) -> set[str]:
    """Which of the tests that killed a mutant fail in the clone without one. A test that cannot be found by its name is believed."""
    return fail_again(set(functions_of({test for tests in killers.values() for test in tests}, clone)), clone)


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


def first_issue(output: str, test: str) -> str:
    """What a run says went wrong first in `test`, on one line."""
    match = re.search(rf'✘ Test (?:case .*? to )?(?:"{re.escape(test)}"|{re.escape(test)}\([^)]*\)).*? recorded an issue.*?: (.+)', output)
    if match:
        return match.group(1)[:200]
    # No issue of its own: the line that counted as a failure, so that somebody can go on from it.
    line = next((line for line in output.splitlines() if "✘ Test" in line and test in line), "")
    return f"without an issue: {line[:300]}" if line else "it did not say why"


def unfinished_tests(output: str) -> list[str]:
    """The tests that a run began and did not end: when it hung, one of them did."""
    names = r'"[^"]+"|\w+\([^)]*\)'
    begun = set(re.findall(rf"^◇ Test ({names}) started\.", output, re.M))
    return sorted(begun - set(re.findall(rf"^[✔✘] Test ({names}) .*?(?:passed|failed) after", output, re.M)))


KILLERS = ROOT / "script" / "mutations" / "killers.json"


def remembered_killers() -> dict[str, list[str]]:
    try:
        return json.loads(KILLERS.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def remember_killers(found: dict[str, list[str]]) -> None:
    """Keeps the functions of the tests that killed each mutant, for the next run. Three are enough: one that is renamed leaves two. A mutant that is gone is forgotten."""
    known = remembered_killers() | {name: sorted(functions)[:3] for name, functions in found.items() if functions}
    names = {name for name, *_ in MUTANTS}
    lines = [f"{json.dumps(name, ensure_ascii=False)}: {json.dumps(known[name], ensure_ascii=False)}" for name in sorted(known.keys() & names)]
    KILLERS.write_text("{\n" + ",\n".join(lines) + "\n}\n", encoding="utf-8")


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
    parser.add_argument("--learn", metavar="FILE", nargs="+", type=pathlib.Path, help="take over the tests that runs on other machines remembered")
    options = parser.parse_args()
    if options.learn:
        for file in options.learn:
            remember_killers(json.loads(file.read_text(encoding="utf-8")))
        print(f"ok: the tests of {len(remembered_killers())} of {len(MUTANTS)} mutants are known")
        return 0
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
    passed_alone: collections.Counter[str] = collections.Counter()
    said: dict[str, str] = {}
    killed_by: dict[int, list[str]] = {}
    died: list[int] = []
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
                output, hung, killers = "", False, []
                # The tests that killed this mutant last time first: a few seconds instead of the whole suite. Only a failure of one of them counts.
                if remembered:
                    output, hung = run_tests(clone, ["--filter", "|".join(remembered)])
                    failed = failed_tests(output)
                    killers = [] if hung else sorted(name_ for name_, function in functions_of(failed, clone).items() if function in remembered)
                if not killers:
                    output, hung = run_tests(clone, tests_for(file))
                    failed = failed_tests(output)
                    killers = sorted(fail_again(failed, clone)) if failed and not hung else []
                    for test in failed - set(killers) if not hung else ():
                        passed_alone[test] += 1
                        said.setdefault(test, f"{first_issue(output, test)} (first beside [{index}])")
            finally:
                path.write_text(original, encoding="utf-8")
            home_after = real_home_fingerprint()
            changed = sorted(name_ for name_ in home_before.keys() | home_after.keys() if home_before.get(name_) != home_after.get(name_))
            if changed:
                print(f"[{index}] STOPPED: this mutant (\"{name}\") changed the real home: {', '.join(changed)}.\n"
                      "Repair it with `Right Here.app/Contents/Helpers/rh setup` from the installed app, and make the test that did it give `rh` a trial home (RH_HOME).", file=sys.stderr)
                return 2
            if hung:
                status = "HUNG"
                problems.append(f"[{index}] the tests hung instead of failing for: {name} ({file}); not ended: {', '.join(unfinished_tests(output)[:10]) or 'none'}")
            elif killers:
                status = f"killed by {killers[0]}" + (f" and {len(killers) - 1} more" if len(killers) > 1 else "")
                if not remembered or not set(remembered) & set(functions_of(set(killers), clone).values()):
                    remember_killers({name: list(functions_of(set(killers), clone).values())})
                killed_by[index] = killers
            elif "unexpected signal code" in output:
                # A test host that dies by a signal (SIGPIPE, SIGBUS) is as good as a failed test.
                status = "killed (the test host died)"
                died.append(index)
            elif "\u2718 Test" in output:
                status = "INCONCLUSIVE"
                problems.append(f"[{index}] what failed beside the whole suite passed alone, so no test noticed that: {name} ({file})")
            elif re.search(r"^error: |\.swift:\d+:\d+: error:", output, re.M):
                # A passing test run prints "error:" too (in the names of cases about error messages), so only a
                # compiler diagnostic or SwiftPM's own "error: " line counts.
                status = "DOES NOT COMPILE"
                problems.append(f"[{index}] \"{name}\" does not compile; fix the entry")
            else:
                status = "SURVIVED"
                problems.append(f"[{index}] no test noticed that: {name} ({file})")
            print(f"[{index}] {status} in {time.time() - started:.0f}s: {name}", flush=True)

        # Every file is as it was again.
        failing = failing_as_it_is(killed_by, clone) if killed_by else set()
        if failing:
            problems.append(f"these tests fail without any mutant, so they count for nothing: {', '.join(sorted(failing))}")
            problems += [f"[{index}] only a test that fails anyway noticed that: {MUTANTS[index][0]} ({MUTANTS[index][1]})" for index in unproven(killed_by, failing)]
        if died and "unexpected signal code" in run_tests(clone)[0]:
            problems.append(f"the test host dies without any mutant, so nothing is known about: {', '.join(map(str, died))}")

    if passed_alone:
        print("These failed beside the whole suite and passed alone; a busy machine must not be able to fail them:")
        for name, times in passed_alone.most_common():
            print(f"  {name} ({times} times): {said[name]}")
    if problems:
        print("\n" + "\n".join(problems), file=sys.stderr)
        return 1
    print(f"ok: every one of {len(chosen)} removed protections made a test fail")
    return 0


if __name__ == "__main__":
    sys.exit(main())
