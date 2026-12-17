"""Tests for tools/check_role_lists.py (outside audit C5, 2026-12-12).

foundation's SPEC: every module's row rules and functions use foundation_caller_is_office() /
foundation_caller_is_admin() instead of their own role list. B7 (2026-12-10) switched every
module over; nothing stopped a private list like role in ('owner', 'office') coming back.
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_role_lists as c  # noqa: E402


class FindingsTests(unittest.TestCase):
    def test_private_office_list_in_a_function_is_found(self) -> None:
        rows = [("function", "jobs_can_edit", "select u.role in ('owner', 'office') from public.users u")]
        self.assertEqual(c.findings(rows), [("function", "jobs_can_edit")])

    def test_single_role_compare_is_found(self) -> None:
        for body in ("where u.role = 'owner'", "where role='office'", "and me.role <> 'tech'",
                     "ROLE IN ('OWNER')"):
            with self.subTest(body=body):
                self.assertEqual(c.findings([("function", "money_x", body)]), [("function", "money_x")])

    def test_policy_and_view_are_found(self) -> None:
        rows = [("policy", "jobs_notes.read", "(exists (select 1 from users u where u.role = 'office'))"),
                ("view", "customers_list_v1", "where u.role in ('owner','office')")]
        self.assertEqual(c.findings(rows), [("policy", "jobs_notes.read"), ("view", "customers_list_v1")])

    def test_foundation_functions_are_the_one_place_allowed(self) -> None:
        rows = [("function", "foundation_caller_is_office", "role in ('owner', 'office')")]
        self.assertEqual(c.findings(rows), [])

    def test_allowed_exception_needs_its_name_exactly(self) -> None:
        body = "u.role = 'tech' and u.status = 'active'"
        self.assertEqual(c.findings([("function", "inventory_caller_sees_prices", body)]), [])
        self.assertEqual(c.findings([("function", "inventory_caller_sees_prices2", body)]),
                         [("function", "inventory_caller_sees_prices2")])

    def test_calling_the_shared_check_is_fine(self) -> None:
        rows = [("function", "jobs_can_edit", "select public.foundation_caller_is_office()"),
                ("function", "people_role_label", "case when kind = 'owner_cert' then 1 end"),
                ("policy", "x.read", "client_id = foundation_current_client_id()")]
        self.assertEqual(c.findings(rows), [])

    def test_a_role_word_far_from_a_role_name_is_not_a_list(self) -> None:
        body = "set local role authenticated; select 1; select 'owner'"
        self.assertEqual(c.findings([("function", "jobs_x", body)]), [])


class MainTests(unittest.TestCase):
    def test_cannot_run_exits_3(self) -> None:
        def broken(_sql: str) -> list[list[str]]:
            raise c.CannotRun("no docker")

        self.assertEqual(c.main([], run_sql=broken), 3)

    def test_empty_database_is_not_a_pass(self) -> None:
        self.assertEqual(c.main([], run_sql=lambda _sql: []), 3)
        only_module = lambda _sql: [["function", "jobs_x", "select 1"]]  # noqa: E731
        self.assertEqual(c.main([], run_sql=only_module), 3)

    def test_found_exits_2_and_clean_exits_0(self) -> None:
        office = ["function", "foundation_caller_is_office", "role in ('owner', 'office')"]
        bad = lambda _sql: [office, ["function", "jobs_x", "where u.role = 'office'"]]  # noqa: E731
        good = lambda _sql: [office, ["function", "jobs_x", "select foundation_caller_is_office()"]]  # noqa: E731
        self.assertEqual(c.main([], run_sql=bad), 2)
        self.assertEqual(c.main([], run_sql=good), 0)

    def test_run_all_runs_it(self) -> None:
        text = (ROOT / "tools" / "run_all.ps1").read_text(encoding="utf-8")
        self.assertIn("tools/check_role_lists.py", text)


if __name__ == "__main__":
    unittest.main()
