"""Tests for tools/check_test_changes.py in merges (outside audit D10, 2026-12-24).

The audit found test changes made inside merge commits skipped the [test-change: reason] check:
the probe edits in 9f05d5a were made in the merge itself. A merge now passes only the test
changes that match a merged-in branch (checked when that branch committed them).
"""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_test_changes as c  # noqa: E402

MERGE = "Merge branch 'x'\n"
CHANGED = [("M", "tests/tools/x.py"), ("M", "modules/jobs/db/tests/a.sql")]


class MergeRuleTests(unittest.TestCase):
    def test_change_from_the_branch_passes(self) -> None:
        self.assertEqual(c.problems(MERGE, CHANGED, {"MERGE_HEAD"}, set(p for _, p in CHANGED)), [])

    def test_change_made_in_the_merge_is_blocked(self) -> None:
        self.assertEqual(c.problems(MERGE, CHANGED, {"MERGE_HEAD"}, {"tests/tools/x.py"}),
                         ["modules/jobs/db/tests/a.sql"])

    def test_tag_lets_a_merge_edit_through(self) -> None:
        msg = MERGE + "\n[test-change: conflict fix keeps both version lines]\n"
        self.assertEqual(c.problems(msg, CHANGED, {"MERGE_HEAD"}, set()), [])

    def test_unknown_parents_keeps_old_rule(self) -> None:
        self.assertEqual(c.problems(MERGE, CHANGED, {"MERGE_HEAD"}, None), [])

    def test_revert_still_skipped(self) -> None:
        self.assertEqual(c.problems("Revert \"x\"\n", CHANGED, {"REVERT_HEAD"}, set()), [])

    def test_subject_alone_is_not_a_merge(self) -> None:
        self.assertEqual(c.problems(MERGE, CHANGED, set(), set()), sorted(p for _, p in CHANGED))


def git(cwd: str, *args: str) -> str:
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t",
               GIT_COMMITTER_EMAIL="t@t")
    return subprocess.run(["git", *args], cwd=cwd, env=env, capture_output=True, text=True,
                          check=True).stdout


class RealMergeTests(unittest.TestCase):
    """Runs the real check inside a throwaway repo, part way through a real merge."""

    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        d = self.d = self.tmp.name
        git(d, "init", "-q", "-b", "main")
        git(d, "config", "core.hooksPath", "/dev/null")
        os.makedirs(os.path.join(d, "tests", "tools"))
        self.write("tests/tools/x.py", "one\n")
        self.write("app.txt", "a\n")
        git(d, "add", "-A")
        git(d, "commit", "-q", "-m", "start")
        git(d, "checkout", "-q", "-b", "side")
        self.write("tests/tools/x.py", "two\n")
        git(d, "commit", "-q", "-am", "side changes the test")
        git(d, "checkout", "-q", "main")
        self.write("app.txt", "b\n")
        git(d, "commit", "-q", "-am", "main moves on")
        git(d, "merge", "--no-ff", "--no-commit", "-q", "side")
        self.msg = os.path.join(d, "msg.txt")
        Path(self.msg).write_text(MERGE, encoding="utf-8")

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def write(self, rel: str, text: str) -> None:
        Path(self.d, rel).write_text(text, encoding="utf-8")

    def run_check(self) -> int:
        return subprocess.run([sys.executable, str(ROOT / "tools" / "check_test_changes.py"), self.msg],
                              cwd=self.d, capture_output=True, text=True).returncode

    def test_clean_merge_passes(self) -> None:
        self.assertEqual(self.run_check(), 0)

    def test_edit_in_the_merge_is_blocked(self) -> None:
        self.write("tests/tools/x.py", "three\n")
        git(self.d, "add", "tests/tools/x.py")
        self.assertEqual(self.run_check(), 2)

    def test_edit_in_the_merge_with_tag_passes(self) -> None:
        self.write("tests/tools/x.py", "three\n")
        git(self.d, "add", "tests/tools/x.py")
        Path(self.msg).write_text(MERGE + "\n[test-change: overseer fixed the probe]\n", encoding="utf-8")
        self.assertEqual(self.run_check(), 0)


if __name__ == "__main__":
    unittest.main()
