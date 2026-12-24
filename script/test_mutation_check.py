#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# ///
"""Tests of what script/mutation_check.py makes of a test report."""
import pathlib
import tempfile
import unittest
from unittest import mock

import mutation_check

REPORT = """
✔ Test fine() passed after 0.001 seconds.
✘ Test broken() failed after 0.001 seconds with 1 issue.
✘ Test cases(name:) recorded an issue with 1 argument name → "a" at A.swift:1:1: Expectation failed
✘ Test "A name in words" failed after 0.001 seconds with 1 issue.
"""


class MutationCheckTests(unittest.TestCase):
    def test_reads_the_tests_that_failed(self):
        self.assertEqual(mutation_check.failed_tests(REPORT), {"broken", "cases", "A name in words"})

    def test_says_what_went_wrong_in_a_test_that_passes_alone(self):
        self.assertEqual(mutation_check.first_issue(REPORT, "cases"), "Expectation failed")
        self.assertEqual(mutation_check.first_issue(REPORT, "broken"), "without an issue: ✘ Test broken() failed after 0.001 seconds with 1 issue.")
        self.assertEqual(mutation_check.first_issue(REPORT, "fine"), "it did not say why")

    def test_names_the_tests_that_did_not_end(self):
        report = """
◇ Test ends() started.
◇ Test "waits for ever" started.
◇ Test cases(name:) started.
◇ Test case passing 1 argument name → "a" to cases(name:) started.
✔ Test ends() passed after 0.001 seconds.
✘ Test cases(name:) with 1 test case failed after 0.001 seconds with 1 issue.
"""
        self.assertEqual(mutation_check.unfinished_tests(report), ['"waits for ever"'])
        self.assertEqual(mutation_check.unfinished_tests(""), [])

    def test_remembers_three_tests_of_the_mutants_there_are(self):
        first, second = mutation_check.MUTANTS[0][0], mutation_check.MUTANTS[1][0]
        with tempfile.TemporaryDirectory() as folder, mock.patch.object(mutation_check, "KILLERS", pathlib.Path(folder) / "killers.json"):
            self.assertEqual(mutation_check.remembered_killers(), {})
            mutation_check.remember_killers({first: ["d", "c", "b", "a"], "a mutant that is gone": ["a"]})
            mutation_check.remember_killers({second: ["e"], first: []})
            self.assertEqual(mutation_check.remembered_killers(), {first: ["a", "b", "c"], second: ["e"]})

    def test_a_test_that_fails_anyway_proves_nothing(self):
        killers = {1: ["broken"], 2: ["broken", "real"], 3: ["real"]}
        self.assertEqual(mutation_check.unproven(killers, {"broken"}), [1])
        self.assertEqual(mutation_check.unproven(killers, set()), [])

    def test_the_killers_are_run_on_the_code_as_it_is(self):
        with tempfile.TemporaryDirectory() as folder:
            tests = pathlib.Path(folder) / "Tests"
            tests.mkdir()
            (tests / "A.swift").write_text('@Test("A name in words") func words() {}\n@Test func broken() {}\n', encoding="utf-8")
            with mock.patch.object(mutation_check, "run_tests", return_value=(REPORT, False)) as run:
                failing = mutation_check.failing_as_it_is({1: ["broken", "real"], 2: ["A name in words"], 3: ["No such name here"]}, pathlib.Path(folder))
            self.assertEqual(run.call_args.args[1], ["--filter", r"/broken\(|/real\(|/words\("])
        self.assertEqual(failing, {"broken", "A name in words"})


if __name__ == "__main__":
    unittest.main()
