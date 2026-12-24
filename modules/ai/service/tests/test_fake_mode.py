"""The server's --fake mode (tests only): refused unless the database is on this computer, and
its fixed questions go through the same guard as a real model's. No database or network needed.

Run: python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hbs_ai import guard, server  # noqa: E402
from hbs_ai.fake_questions import DEMO_QUERIES, OPEN_JOBS  # noqa: E402
from hbs_ai.models import FakeModel  # noqa: E402
from hbs_ai.settings import Settings, SettingsError  # noqa: E402

VIEWS = frozenset({
    "jobs_job_v1", "customers_customer_v1", "money_invoice_v1",
    "people_certification_v1", "foundation_user_v1", "inventory_item_v1",
})


def settings(url: str) -> Settings:
    return Settings(url, "anon", "service", "claude-opus-5-5", "", "http://localhost:5173")


class FakeMode(unittest.TestCase):
    def test_refused_for_a_database_elsewhere(self) -> None:
        for url in ("https://abc.supabase.co", "http://10.0.0.5:54321", "http://127.0.0.1.evil.test:54321"):
            with self.subTest(url=url), self.assertRaises(SettingsError):
                server.fake_model(settings(url))

    def test_allowed_on_this_computer(self) -> None:
        for url in ("http://127.0.0.1:54321", "http://localhost:54321"):
            with self.subTest(url=url):
                self.assertIsInstance(server.fake_model(settings(url)), FakeModel)

    def test_main_refuses_fake_against_a_remote_database(self) -> None:
        import os
        from unittest import mock
        env = {"SUPABASE_URL": "https://abc.supabase.co", "SUPABASE_ANON_KEY": "a",
               "SUPABASE_SERVICE_ROLE_KEY": "b", "HBS_AI_APP_URL": "http://localhost:5173"}
        with mock.patch.dict(os.environ, env, clear=False), \
                mock.patch.object(server, "load", lambda: settings(env["SUPABASE_URL"])):
            self.assertEqual(server.main(["--fake"]), 3)

    def test_fixed_queries_pass_the_guard_except_the_bad_one(self) -> None:
        self.assertIn(OPEN_JOBS, DEMO_QUERIES)
        for question, sql in DEMO_QUERIES.items():
            with self.subTest(question=question):
                if question == "Delete all the jobs":
                    with self.assertRaises(guard.Refused):
                        guard.check(sql, VIEWS)
                else:
                    guard.check(sql, VIEWS)


if __name__ == "__main__":
    unittest.main()
