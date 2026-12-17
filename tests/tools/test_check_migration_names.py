"""Tests for tools/check_migration_names.py.

Go-live plan (docs/PLAN.md, Derek 2026-12-10, outside audit B6): a commit check refuses a
migration timestamp that isn't a real YYYYMMDDHHMMSS time, or one older than the newest. And
since 2026-12-12 two modules' migrations shared a timestamp three times (ai and money at
20261212180000, ai and customers at 20261212170000, ...), found only by hand. Supabase runs
migrations in timestamp order and keys them by it, so a shared timestamp is a real fault.
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_migration_names as c  # noqa: E402

M = "modules/{}/db/migrations/{}_{}.sql"


class ClashTests(unittest.TestCase):
    def test_two_modules_sharing_a_timestamp_is_found(self) -> None:
        tree = [M.format("ai", "20261212170000", "ai_phase4"),
                M.format("customers", "20261212170000", "customers_name_length_phone"),
                M.format("jobs", "20261212170100", "jobs_x")]
        self.assertEqual(c.clashes(tree), ["20261212170000: ai/20261212170000_ai_phase4.sql, "
                                           "customers/20261212170000_customers_name_length_phone.sql"])

    def test_unique_timestamps_pass(self) -> None:
        tree = [M.format("ai", "20261212170100", "a"), M.format("customers", "20261212170000", "b")]
        self.assertEqual(c.clashes(tree), [])

    def test_only_module_migrations_count(self) -> None:
        tree = [M.format("ai", "20261212170000", "a"), "supabase/migrations/20261212170000_ai_a.sql",
                "modules/ai/db/tests/20261212170000.sql"]
        self.assertEqual(c.clashes(tree), [])


class NewFileTests(unittest.TestCase):
    TREE = [M.format("jobs", "20261216120300", "jobs_x"), M.format("money", "20261209300000", "old_odd")]

    def test_real_time_newer_than_all_passes(self) -> None:
        added = [M.format("jobs", "20261217093000", "jobs_y")]
        self.assertEqual(c.new_problems(added, self.TREE + added), [])

    def test_impossible_times_are_refused(self) -> None:
        for stamp in ("20261217300000", "20261217126000", "20261217120060", "20261332120000",
                      "20261231240000", "20260230120000"):
            with self.subTest(stamp=stamp):
                added = [M.format("jobs", stamp, "jobs_y")]
                self.assertEqual(c.new_problems(added, self.TREE + added),
                                 [f"jobs/{stamp}_jobs_y.sql: {stamp} is not a real date and time"])

    def test_not_14_digits_is_refused(self) -> None:
        added = [M.format("jobs", "2026121712000", "jobs_y")]
        self.assertEqual(c.new_problems(added, self.TREE + added),
                         ["jobs/2026121712000_jobs_y.sql: the name must start with 14 digits and _"])

    def test_older_than_the_newest_is_refused(self) -> None:
        added = [M.format("jobs", "20261216120200", "jobs_y")]
        self.assertEqual(c.new_problems(added, self.TREE + added),
                         ["jobs/20261216120200_jobs_y.sql: older than the newest migration "
                          "(20261216120300, jobs/20261216120300_jobs_x.sql); use a later time"])

    def test_old_impossible_times_already_in_the_tree_are_not_judged(self) -> None:
        tree = self.TREE + [M.format("inventory", "20261209500000", "inventory_phase3")]
        added = [M.format("jobs", "20261217093000", "jobs_y")]
        self.assertEqual(c.new_problems(added, tree + added), [])


class ProblemsTests(unittest.TestCase):
    def test_merge_still_checks_clashes_but_not_age(self) -> None:
        tree = [M.format("ai", "20261212170000", "a"), M.format("customers", "20261212170000", "b")]
        found = c.problems("Merge branch 'x'\n", [("A", tree[0])], tree, git_ops={"MERGE_HEAD"})
        self.assertEqual(len(found), 1)
        self.assertIn("20261212170000:", found[0])

    def test_rename_needs_no_age_check(self) -> None:
        tree = [M.format("jobs", "20261216120300", "x"), M.format("ai", "20261212170100", "ai_phase4")]
        self.assertEqual(c.problems("Fix\n", [("R", tree[1])], tree, git_ops=set()), [])


class WiringTests(unittest.TestCase):
    def test_hook_and_run_all_run_it(self) -> None:
        self.assertIn("tools/check_migration_names.py", (ROOT / ".githooks" / "commit-msg").read_text(encoding="utf-8"))
        self.assertIn("tools/check_migration_names.py", (ROOT / "tools" / "run_all.ps1").read_text(encoding="utf-8"))

    def test_repo_has_no_clash_now(self) -> None:
        self.assertEqual(c.main(["x", "--tree"]), 0)


if __name__ == "__main__":
    unittest.main()
