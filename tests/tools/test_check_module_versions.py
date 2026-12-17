"""Tests for tools/check_module_versions.py (outside audit C9, 2026-12-12).

docs/CONTRACTS.md section 2: each module's version in module_versions is bumped by its
migrations. The audit found inventory, customers, money, people and scheduling had added
migrations without moving their version. From now on, a commit that adds a module's migration
must also set its version in one of the migrations it adds, or say why with
"[no-version: reason]".
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_module_versions as c  # noqa: E402

MSG = "Fix\n\nWhy: x\nTested: y\n"
BUMP = "update public.module_versions set version = '0.2.0' where module = 'jobs';"
NO_BUMP = "create table public.jobs_x (id int);"


def reader(files: dict[str, str]):
    return lambda path: files[path]


class ProblemsTests(unittest.TestCase):
    def test_added_migration_without_version_is_found(self) -> None:
        path = "modules/jobs/db/migrations/20261217120000_jobs_x.sql"
        self.assertEqual(c.problems(MSG, [("A", path)], reader({path: NO_BUMP})), ["jobs"])

    def test_added_migration_with_version_passes(self) -> None:
        path = "modules/jobs/db/migrations/20261217120000_jobs_x.sql"
        self.assertEqual(c.problems(MSG, [("A", path)], reader({path: BUMP})), [])

    def test_insert_on_conflict_counts_as_setting_it(self) -> None:
        path = "modules/customers/db/migrations/20261217100000_customers_x.sql"
        sql = "insert into public.module_versions (module, version) values ('customers', '0.2.0')\non conflict (module) do update set version = excluded.version;"
        self.assertEqual(c.problems(MSG, [("A", path)], reader({path: sql})), [])

    def test_one_bump_covers_the_module_in_that_commit(self) -> None:
        a = "modules/jobs/db/migrations/20261217120000_jobs_a.sql"
        b = "modules/jobs/db/migrations/20261217120100_jobs_b.sql"
        self.assertEqual(c.problems(MSG, [("A", a), ("A", b)], reader({a: NO_BUMP, b: BUMP})), [])

    def test_each_module_is_counted_on_its_own(self) -> None:
        a = "modules/jobs/db/migrations/20261217120000_jobs_a.sql"
        b = "modules/money/db/migrations/20261217120100_money_b.sql"
        self.assertEqual(c.problems(MSG, [("A", a), ("A", b)], reader({a: BUMP, b: NO_BUMP})), ["money"])

    def test_renamed_or_changed_migration_needs_nothing(self) -> None:
        path = "modules/ai/db/migrations/20261212170100_ai_phase4.sql"
        self.assertEqual(c.problems(MSG, [("R", path), ("M", path)], reader({path: NO_BUMP})), [])

    def test_generated_copies_and_tests_need_nothing(self) -> None:
        changes = [("A", "supabase/migrations/20261217120000_jobs_jobs_x.sql"),
                   ("A", "modules/jobs/db/tests/x.sql")]
        self.assertEqual(c.problems(MSG, changes, reader({})), [])

    def test_backoffice_has_no_version_row(self) -> None:
        path = "modules/backoffice/db/migrations/20261217120000_directory_x.sql"
        self.assertEqual(c.problems(MSG, [("A", path)], reader({path: NO_BUMP})), [])

    def test_tag_with_a_reason_lets_it_through(self) -> None:
        path = "modules/jobs/db/migrations/20261217120000_jobs_x.sql"
        files = reader({path: NO_BUMP})
        self.assertEqual(c.problems(MSG + "[no-version: comment-only fix]\n", [("A", path)], files), [])
        self.assertEqual(c.problems(MSG + "[no-version: .]\n", [("A", path)], files), ["jobs"])

    def test_real_merge_is_skipped_fake_one_is_not(self) -> None:
        path = "modules/jobs/db/migrations/20261217120000_jobs_x.sql"
        files = reader({path: NO_BUMP})
        self.assertEqual(c.problems("Merge branch 'x'\n", [("A", path)], files, git_ops={"MERGE_HEAD"}), [])
        self.assertEqual(c.problems("Merge the jobs fix\n", [("A", path)], files, git_ops=set()), ["jobs"])


class HookTests(unittest.TestCase):
    def test_hook_runs_it(self) -> None:
        hook = (ROOT / ".githooks" / "commit-msg").read_text(encoding="utf-8")
        self.assertIn("tools/check_module_versions.py", hook)


if __name__ == "__main__":
    unittest.main()
