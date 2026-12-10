"""Tests for tools/check_test_changes.py (changing an existing test needs [test-change: reason]).

Outside audit B4 (2026-12-10): 69 of 251 commits changed or deleted tests with nothing flagging
them against CLAUDE.md's rule 6.
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_test_changes as c  # noqa: E402

MSG = "Fix\n\nWhy: x\nTested: y\n"


class TestChangeTests(unittest.TestCase):
    def test_changed_test_needs_tag(self) -> None:
        for path in (
            "modules/jobs/db/tests/checkin.sql",
            "modules/inventory/tests/import.test.ts",
            "modules/backoffice/service/tests/test_directory.py",
            "apps/web/tests/screens.spec.ts",
            "apps/web/tests/screens.spec.ts-snapshots/home-light-screens-desktop-win32.png",
            "tests/tools/test_module_guard.py",
            "tests/known_answer/expected.json",
            "tests/overseer/probe_slice_k.sql",
        ):
            for status in ("M", "D", "R"):
                with self.subTest(path=path, status=status):
                    self.assertEqual(c.problems(MSG, [(status, path)]), [path])

    def test_tag_lets_it_through(self) -> None:
        msg = MSG + "[test-change: Derek approved the 14 images]\n"
        self.assertEqual(c.problems(msg, [("M", "apps/web/tests/screens.spec.ts")]), [])

    def test_empty_tag_does_not_count(self) -> None:
        msg = MSG + "[test-change: ]\n"
        self.assertEqual(c.problems(msg, [("M", "tests/tools/x.py")]), ["tests/tools/x.py"])

    def test_new_test_needs_nothing(self) -> None:
        self.assertEqual(c.problems(MSG, [("A", "modules/jobs/db/tests/new.sql")]), [])

    def test_non_test_files_need_nothing(self) -> None:
        changes = [("M", "modules/jobs/db/migrations/x.sql"), ("M", "apps/web/src/App.tsx"),
                   ("M", "tools/run_all.ps1"), ("M", "supabase/tests/jobs_checkin.sql")]
        self.assertEqual(c.problems(MSG, changes), [])

    def test_merge_is_skipped(self) -> None:
        self.assertEqual(c.problems("Merge slice (m)\n", [("M", "tests/tools/x.py")]), [])

    def test_hook_runs_the_check(self) -> None:
        hook = (ROOT / ".githooks" / "commit-msg").read_text(encoding="utf-8")
        self.assertIn("tools/check_test_changes.py", hook)


if __name__ == "__main__":
    unittest.main()
