"""create_client.py when the database drops mid-run (finding #42). Needs no database.

The script's own steps are replaced in-process: a step makes "something" (it fills in what the
run has done), then the database becomes unreachable, so every API call, the undo's included,
raises CannotRun. The script must still exit with a contract code (never Python's 1), print its
one JSON object, and list in `left_behind` everything it couldn't undo.

Run from the repo root:  python -m unittest discover -s modules/backoffice/service/tests -v
"""

from __future__ import annotations

import contextlib
import io
import json
import sys
import unittest
from pathlib import Path
from unittest import mock

SERVICE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVICE))

import create_client as cc  # noqa: E402

ENV = {"HBS_MODE": "hosted", "HBS_APP_URL": "http://127.0.0.1:3000",
       "SUPABASE_URL": "http://127.0.0.1:9", "SUPABASE_SERVICE_ROLE_KEY": "service-key-for-test",
       "SUPABASE_ANON_KEY": "anon-key-for-test"}
ARGS = ["--name", "Drop Test", "--admin-email", "drop@example.test", "--admin-name", "Ada",
        "--plan", "solo", "--json"]
ASK = {"name": "Drop Test", "email": "drop@example.test", "admin_name": "Ada", "plan": "solo",
       "time_zone": "America/Toronto"}


def db_gone(*_args: object, **_kwargs: object) -> tuple[int, object]:
    raise cc.CannotRun("Can't reach the database at http://127.0.0.1:9.")


class DatabaseDropsMidRun(unittest.TestCase):

    def run_main(self, made: dict[str, object], then: Exception,
                 call=db_gone) -> tuple[int, dict, str]:  # noqa: ANN001
        def fake_create(s: dict, ask: dict, done: dict) -> dict:
            done.update(email=ask["email"], **made)
            raise then

        out, err = io.StringIO(), io.StringIO()
        with mock.patch.dict(cc.os.environ, ENV, clear=False), \
                mock.patch.object(cc, "check_input", lambda *a, **k: dict(ASK)), \
                mock.patch.object(cc, "create", fake_create), \
                mock.patch.object(cc, "call", call), \
                contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = cc.main(ARGS)
        lines = [ln for ln in out.getvalue().splitlines() if ln.strip()]
        self.assertEqual(len(lines), 1, f"--json must print one object: {out.getvalue()!r}")
        result = json.loads(lines[0])
        print(f"\n  exit {code}: {result}")
        self.assertNotIn("service-key-for-test", out.getvalue() + err.getvalue())
        return code, result, err.getvalue()

    def test_drop_after_the_sign_in_is_made(self) -> None:
        code, result, _ = self.run_main({"auth_id": "a-1"}, cc.CannotRun("Can't reach the database."))
        self.assertEqual((code, result["status"]), (3, "could_not_run"))
        self.assertEqual(result["left_behind"], ["Auth user"])

    def test_drop_after_the_business_is_made(self) -> None:
        code, result, _ = self.run_main({"auth_id": "a-1", "client_id": "c-1"},
                                        cc.CannotRun("Can't reach the database."))
        self.assertEqual((code, result["status"]), (3, "could_not_run"))
        self.assertEqual(result["left_behind"], ["business and Admin rows", "Auth user"])

    def test_drop_after_the_directory_rows_are_made(self) -> None:
        code, result, _ = self.run_main(
            {"auth_id": "a-1", "client_id": "c-1", "directory_client": True, "login": True},
            cc.CannotRun("Can't reach the database."))
        self.assertEqual(code, 3)
        self.assertEqual(result["left_behind"], ["directory login", "directory client",
                                                 "business and Admin rows", "Auth user"])

    def test_step_fails_then_the_undo_cant_reach_the_database(self) -> None:
        code, result, _ = self.run_main({"auth_id": "a-1", "client_id": "c-1"},
                                        cc.StepFailed("directory", "The business couldn't be added "
                                                      "to the directory.", "raw"))
        self.assertEqual((code, result["status"], result["step"]), (2, "fail", "directory"))
        self.assertEqual(result["left_behind"], ["business and Admin rows", "Auth user"])

    def test_unexpected_error_in_the_undo_is_still_reported(self) -> None:
        def broken(*_a: object, **_k: object) -> tuple[int, object]:
            raise ValueError("boom")

        code, result, _ = self.run_main({"auth_id": "a-1"}, cc.CannotRun("gone"), call=broken)
        self.assertEqual(code, 3)
        self.assertEqual(result["left_behind"], ["Auth user"])

    def test_undo_tries_the_rest_where_safe(self) -> None:
        """The directory login can't be removed, but the business rows and Auth user can't
        depend on it: they are still undone (only the directory client must wait)."""
        calls: list[str] = []

        def partly(s: dict, method: str, path: str, body: object = None) -> tuple[int, object]:
            calls.append(f"{method} {path} {json.dumps(body)[:40] if body else ''}")
            if "remove_login" in json.dumps(body or {}):
                raise cc.CannotRun("timeout")
            return 200, None

        code, result, _ = self.run_main(
            {"auth_id": "a-1", "client_id": "c-1", "directory_client": True, "login": True},
            cc.StepFailed("directory", "x", ""), call=partly)
        self.assertEqual(code, 2)
        self.assertEqual(result["left_behind"], ["directory login", "directory client"])
        self.assertTrue(any("foundation_undo_create_client" in c for c in calls), calls)
        self.assertTrue(any(c.startswith("DELETE /auth/v1/admin/users/a-1") for c in calls), calls)

    def test_bad_input_still_exits_1(self) -> None:
        out = io.StringIO()
        with mock.patch.dict(cc.os.environ, ENV, clear=False), \
                mock.patch.object(cc, "check_input", mock.Mock(side_effect=cc.BadInput("Enter x."))), \
                contextlib.redirect_stdout(out):
            self.assertEqual(cc.main(ARGS), 1)
        self.assertNotIn("left_behind", json.loads(out.getvalue()))


if __name__ == "__main__":
    unittest.main()
