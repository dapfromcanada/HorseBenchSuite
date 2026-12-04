"""Tests for the local directory step (tools/set_local_directory.py, tools/local_stack.py).

These need no running stack: they check the plan of writes and the refusals.
Run: python -m unittest discover -s tests/tools
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import check_seed  # noqa: E402
import local_stack  # noqa: E402
import set_local_directory  # noqa: E402

API = "http://127.0.0.1:54321"
ANON = "anon-key-for-test"
CLIENTS = [
    {"id": "d2000000-0000-4000-8000-000000000000", "name": "Other Shop", "status": "active"},
    {"id": "d1000000-0000-4000-8000-000000000000", "name": "Grand River", "status": "suspended"},
]
USERS = [
    {"email": "otto.other@othershop.test", "client_id": CLIENTS[0]["id"]},
    {"email": "dana.whitfield@grandriver.test", "client_id": CLIENTS[1]["id"]},
]


class DirectoryPlanTests(unittest.TestCase):
    def test_default_first_then_clients_then_logins(self):
        plan = local_stack.directory_plan(API, ANON, CLIENTS, USERS)
        self.assertEqual([a for a, _ in plan],
                         ["set_default", "add_client", "add_client", "add_login", "add_login"])
        self.assertEqual(plan[0][1], {"api_url": API, "public_key": ANON})

    def test_every_row_has_the_local_address_and_public_key(self):
        plan = local_stack.directory_plan(API, ANON, CLIENTS, USERS)
        for action, args in plan:
            if action in ("set_default", "add_client"):
                self.assertEqual((args["api_url"], args["public_key"]), (API, ANON))

    def test_status_is_copied_from_the_database(self):
        plan = dict((a["client_id"], a) for act, a in local_stack.directory_plan(API, ANON, CLIENTS, USERS)
                    if act == "add_client")
        self.assertEqual(plan[CLIENTS[1]["id"]]["status"], "suspended")
        self.assertEqual(plan[CLIENTS[0]["id"]]["status"], "active")

    def test_unknown_status_becomes_active(self):
        odd = [{"id": "x", "name": "X", "status": "weird"}]
        (_, args), = [p for p in local_stack.directory_plan(API, ANON, odd, []) if p[0] == "add_client"]
        self.assertEqual(args["status"], "active")

    def test_one_login_per_user_with_its_client(self):
        logins = [a for act, a in local_stack.directory_plan(API, ANON, CLIENTS, USERS) if act == "add_login"]
        self.assertEqual({(a["email"], a["client_id"]) for a in logins},
                         {(u["email"], u["client_id"]) for u in USERS})

    def test_refuses_a_non_local_address(self):
        with self.assertRaises(local_stack.CannotRun):
            local_stack.directory_plan("https://abc.supabase.co", ANON, CLIENTS, USERS)


class WriteTests(unittest.TestCase):
    def test_existing_rows_are_repaired_not_failed(self):
        calls: list[tuple[str, dict]] = []

        def fake_call(method, url, key, body=None, bearer=None):
            if method == "GET":
                return 200, CLIENTS if "/clients" in url else USERS
            calls.append((body["action"], body["args"]))
            first_try = sum(1 for a, _ in calls if a == body["action"]) == 1
            if body["action"] in ("add_client", "add_login") and first_try:
                return 409, {"code": "23505", "message": "already there"}
            return 200, {"ok": True}

        with mock.patch.object(local_stack, "call", fake_call):
            counts = local_stack.write_local_directory(API, ANON, "service-key-for-test")
        self.assertEqual(counts, {"default": 1, "clients": 2, "logins": 2})
        actions = [a for a, _ in calls]
        self.assertIn("set_address", actions)
        self.assertIn("set_status", actions)
        self.assertIn("remove_login", actions)

    def test_other_errors_stop_with_cannot_run(self):
        def fake_call(method, url, key, body=None, bearer=None):
            if method == "GET":
                return 200, CLIENTS if "/clients" in url else USERS
            return 400, {"code": "22023", "message": "public_key must be the public key only"}

        with mock.patch.object(local_stack, "call", fake_call):
            with self.assertRaises(local_stack.CannotRun) as ctx:
                local_stack.write_local_directory(API, ANON, "service-key-for-test")
        self.assertIn("public key", str(ctx.exception))

    def test_cli_refuses_non_local_before_anything_runs(self):
        with mock.patch.object(set_local_directory, "api_url_and_keys") as keys, \
                mock.patch("sys.stdout"):
            code = set_local_directory.main(["--api-url", "https://example.com", "--json"])
        self.assertEqual(code, 3)
        keys.assert_not_called()


class CheckSeedDirectoryTests(unittest.TestCase):
    def test_sql_quotes_emails(self):
        sql = check_seed.directory_sql(["o'neil@x.test"])
        self.assertIn("'o''neil@x.test'", sql)

    def test_missing_rows_fail_the_check(self):
        c = check_seed.Checks()
        with mock.patch.object(check_seed, "local_sql", return_value=[["logins", "0"]]), \
                mock.patch.object(check_seed, "call", return_value=(200, [])):
            check_seed.check_directory(c, API, ANON)
        self.assertTrue(any("default address" in p for p in c.problems))
        self.assertTrue(any("login" in p for p in c.problems))


if __name__ == "__main__":
    unittest.main()
