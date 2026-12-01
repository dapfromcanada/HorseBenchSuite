"""Tests for the fake test shop tools: make_fake_jobs.py, check_seed.py, set_test_passwords.py.

None of these need the local stack: the database parts of the tools are proven by running
them after `npx supabase db reset` (see supabase/seed/README.md).

Run from the repo root:  python -m unittest discover -s tests/tools -v
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
TOOLS = ROOT / "tools"
sys.path.insert(0, str(TOOLS))

import check_seed  # noqa: E402
import local_stack  # noqa: E402
import make_fake_jobs  # noqa: E402


def run_tool(name: str, *args: str, env: dict | None = None) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, str(TOOLS / name), *args], cwd=ROOT,
                          capture_output=True, text=True, timeout=120,
                          env={**os.environ, **(env or {})})


class MakeFakeJobs(unittest.TestCase):
    def test_same_output_every_run(self):
        self.assertEqual(make_fake_jobs.render(make_fake_jobs.make_jobs()),
                         make_fake_jobs.render(make_fake_jobs.make_jobs()))

    def test_committed_file_is_up_to_date(self):
        done = run_tool("make_fake_jobs.py", "--check", "--json")
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertEqual(json.loads(done.stdout)["status"], "pass")

    def test_every_tech_is_certified_on_the_work_day(self):
        certs: dict[str, list[dict]] = {}
        for c in json.loads((make_fake_jobs.DATA / "certifications.json").read_text())["rows"]:
            certs.setdefault(c["user_id"], []).append(c)
        types = {t["key"]: t for t in
                 json.loads((make_fake_jobs.DATA / "job_types.json").read_text())["rows"]}
        for j in make_fake_jobs.make_jobs()["rows"]:
            if j["assigned_user_id"] and j["client_id"] == make_fake_jobs.GRAND_RIVER:
                self.assertTrue(make_fake_jobs.can_do(certs, j["assigned_user_id"],
                                                      types[j["job_type"]]["requires"],
                                                      j["scheduled_day"]),
                                f"job {j['number']}")


class CheckSeedFiles(unittest.TestCase):
    def test_data_files_pass(self):
        done = run_tool("check_seed.py", "--files-only", "--json")
        self.assertEqual(done.returncode, 0, done.stdout)
        self.assertEqual(json.loads(done.stdout)["counts"]["failed"], 0)


class ClientIds(unittest.TestCase):
    """Every data-file row names its business; certifications match their holder's."""

    GR = check_seed.GR
    OS = check_seed.OS
    DANA = "d1000000-0000-4000-8000-000000000001"
    OTTO = "d2000000-0000-4000-8000-000000000002"

    def run_check(self, rows):
        c = check_seed.Checks()
        people = check_seed.seed_people_clients(check_seed.SEED_SQL.read_text(encoding="utf-8"))
        check_seed.check_client_ids(c, rows, people)
        return c

    def test_seed_sql_people_are_read(self):
        people = check_seed.seed_people_clients(check_seed.SEED_SQL.read_text(encoding="utf-8"))
        self.assertEqual(len(people), 10)
        self.assertEqual(people[self.DANA], self.GR)
        self.assertEqual(people[self.OTTO], self.OS)

    def test_committed_files_pass(self):
        rows = {name: json.loads((check_seed.DATA / name).read_text(encoding="utf-8"))["rows"]
                for name in check_seed.DATA_FILES}
        self.assertEqual(self.run_check(rows).problems, [])

    def test_missing_client_id_fails(self):
        c = self.run_check({"parts.json": [{"part_number": "X"}]})
        self.assertTrue(any("parts.json" in p for p in c.problems), c.problems)

    def test_unknown_business_fails(self):
        c = self.run_check({"jobs.json": [{"client_id": "a0000000-0000-4000-8000-00000000000a"}]})
        self.assertTrue(any("jobs.json" in p for p in c.problems), c.problems)

    def test_certification_in_the_wrong_business_fails(self):
        # Dana works at Grand River: filing her cert under Other Shop must fail, even though
        # Other Shop is a real business.
        c = self.run_check({"certifications.json": [
            {"client_id": self.OS, "user_id": self.DANA, "person": "Dana Whitfield"}]})
        self.assertTrue(any("holder's business" in p for p in c.problems), c.problems)

    def test_certification_for_an_unknown_person_fails(self):
        c = self.run_check({"certifications.json": [
            {"client_id": self.GR, "user_id": "d1000000-0000-4000-8000-000000000099"}]})
        self.assertTrue(any("holder's business" in p for p in c.problems), c.problems)


class LocalOnly(unittest.TestCase):
    def test_local_addresses_allowed(self):
        for url in ("http://127.0.0.1:54321", "http://localhost:54321", "http://LOCALHOST"):
            local_stack.require_local(url)

    def test_other_addresses_refused(self):
        for url in ("https://abc.supabase.co", "http://127.0.0.1.example.com",
                    "http://localhost.evil.test", "http://10.0.0.5:54321", "", "localhost:54321"):
            with self.assertRaises(local_stack.CannotRun, msg=url):
                local_stack.require_local(url)

    def test_set_passwords_refuses_non_local_with_exit_3(self):
        done = run_tool("set_test_passwords.py", "--json", "--api-url",
                        "https://abc.supabase.co", env={"HBS_TEST_PASSWORD": "x" * 12})
        self.assertEqual(done.returncode, 3, done.stdout + done.stderr)
        self.assertIn("non-local", json.loads(done.stdout)["summary"])

    def test_set_passwords_refuses_a_short_password(self):
        # The environment wins over .env, so this doesn't depend on a local .env existing.
        done = run_tool("set_test_passwords.py", "--json", "--api-url",
                        "http://127.0.0.1:1", env={"HBS_TEST_PASSWORD": "short"})
        self.assertEqual(done.returncode, 3, done.stdout + done.stderr)
        self.assertIn("10 characters", json.loads(done.stdout)["summary"])


if __name__ == "__main__":
    unittest.main()
