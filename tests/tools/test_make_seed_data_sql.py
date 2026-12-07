"""tools/make_seed_data_sql.py: supabase/seed/data.sql is made from the data files (no database).

- The committed data.sql is up to date (--check exits 0), and a changed file is caught (exit 2).
- It holds every certification and every customer, site and machine of the data files, and only
  the columns the tables store.
- Each customer and its sites are loaded in the same block (a customer must have a site when the
  transaction ends).
- Job types with their certifications, and every job with names for its keys, a description, and
  done or cancel details only on done or cancelled jobs.

Run from the repo root:  python -m unittest discover -s tests/tools -v
"""

from __future__ import annotations

import contextlib
import io
import json
import re
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import make_seed_data_sql as gen  # noqa: E402


def embedded(sql: str) -> list[object]:
    """The JSON values in data.sql, in order."""
    return [json.loads(m) for m in re.findall(r"\$json\$(.*?)\$json\$", sql, re.S)]


class MakeSeedDataSqlTests(unittest.TestCase):

    def quiet(self, argv: list[str]) -> int:
        with contextlib.redirect_stdout(io.StringIO()):
            return gen.main(argv)

    def test_committed_file_is_up_to_date(self) -> None:
        self.assertEqual(self.quiet(["--check"]), 0)

    def test_check_catches_a_stale_file(self) -> None:
        with mock.patch.object(gen, "render", return_value="-- something else\n"):
            self.assertEqual(self.quiet(["--check"]), 2)

    def test_holds_every_row_of_the_data_files(self) -> None:
        settings, certs, customers, _types, _jobs, _assign, _field = embedded(gen.render())
        assert isinstance(settings, list) and isinstance(certs, list) and isinstance(customers, list)
        self.assertEqual(sorted((s["client_id"], s["tracks_certifications"]) for s in settings),
                         [("d1000000-0000-4000-8000-000000000000", True), ("d2000000-0000-4000-8000-000000000000", True)])
        self.assertEqual(len(certs), len(gen.load("certifications")))
        self.assertEqual(len(certs), 16)
        tom = [c for c in certs if c["user_id"].endswith("0005") and c["certification"] == "Lockout/tagout"]
        self.assertEqual([c["expires_day"] for c in tom], [7])
        self.assertEqual(len(customers), 6)
        self.assertEqual(sum(len(c["sites"]) for c in customers), 8)
        self.assertEqual(sum(len(s["equipment"]) for c in customers for s in c["sites"]), 17)
        self.assertEqual({c["name"] for c in customers}, {c["name"] for c in gen.load("customers")})

    def test_only_the_stored_columns(self) -> None:
        settings, certs, customers, types, jobs, assign, field = embedded(gen.render())
        assert isinstance(settings, list) and isinstance(certs, list) and isinstance(customers, list)
        assert isinstance(types, list) and isinstance(jobs, list)
        self.assertEqual({k for t in types for k in t}, set(gen.JOB_TYPE_KEYS))
        self.assertEqual({k for j in jobs for k in j}, set(gen.JOB_KEYS))
        self.assertEqual({k for s in settings for k in s}, set(gen.SETTINGS_KEYS))
        self.assertEqual({k for c in certs for k in c}, set(gen.CERT_KEYS))
        self.assertEqual({k for c in customers for k in c}, set(gen.CUSTOMER_KEYS) | {"sites"})
        assert isinstance(assign, list)
        self.assertEqual({k for a in assign for k in a}, set(gen.ASSIGNMENT_KEYS))
        assert isinstance(field, list)
        self.assertEqual({k for r in field for k in r}, set(gen.FIELD_WORK_KEYS))

    def test_field_work_matches_the_jobs(self) -> None:
        # Slice (i): jobs' five field-work tables, both shops (isolation needs rows in each).
        # Applied check-ins on done jobs, recalls on scheduled ones. Slice (j): "out" rows are on a
        # scheduled job (the loader makes it checked_out), at most one per job, no check-in.
        jobs = {(j["client_id"], j["number"]): j for j in json.loads(
            (gen.DATA / "jobs.json").read_text(encoding="utf-8"))["rows"]}
        rows = gen.field_work()
        ids = [r["checkout_id"] for r in rows]
        for r in rows:
            j = jobs[(r["client_id"], r["number"])]
            ci = r["checkin"]
            with self.subTest(job=r["number"]):
                self.assertTrue(r["checkout_id"].startswith(r["client_id"][:8]))
                self.assertEqual(r["user_id"], j["assigned_user_id"])
                self.assertIn(r["state"], ("checked_in", "recalled", "out"))
                if r["state"] == "out":
                    self.assertEqual(j["status"], "scheduled")
                    self.assertIsNone(r["recalled"])
                    self.assertIsNone(ci)
                    self.assertLessEqual(r["out"]["day"], 0)
                    self.assertLessEqual(r["out"]["day"], j["scheduled_day"])
                elif r["state"] == "checked_in":
                    self.assertEqual(j["status"], "done")
                    self.assertIsNone(r["recalled"])
                    self.assertEqual((ci["outcome"], ci["problems"]), ("applied", []))
                    self.assertEqual(ci["done_day"], j["done_day"])
                    self.assertEqual(sum(t["minutes"] for t in ci["time_entries"]), j["labour_minutes"])
                    self.assertLessEqual(r["out"]["day"], ci["done_day"])
                else:
                    self.assertEqual(j["status"], "scheduled")
                    self.assertTrue(r["recalled"]["reason"])
                    self.assertLessEqual(r["out"]["day"], r["recalled"]["day"])
                    if ci is not None:
                        self.assertEqual((ci["outcome"], ci["problems"]), ("needs_review", ["recalled"]))
                if ci is not None:
                    ids.append(ci["id"])
                    for kind in ("time_entries", "notes", "photos"):
                        ids += [x["id"] for x in ci[kind]]
                    self.assertTrue(all(t["minutes"] > 0 for t in ci["time_entries"]))
                    self.assertTrue(all(n["body"].strip() for n in ci["notes"]))
        self.assertEqual(len(ids), len(set(ids)), "ids are unique")
        outs = [(r["client_id"], r["number"]) for r in rows if r["state"] == "out"]
        self.assertEqual(len(outs), len(set(outs)), "at most one out check-out per job")
        for shop in ("d1", "d2"):
            mine = [r for r in rows if r["client_id"].startswith(shop)]
            with self.subTest(shop=shop):
                self.assertTrue(any(r["checkin"] for r in mine))
                self.assertTrue(any(r["state"] == "out" for r in mine), "a job out on a tablet")
                for kind in ("time_entries", "notes", "photos"):
                    self.assertTrue(any(r["checkin"] and r["checkin"][kind] for r in mine), kind)
        self.assertIn("insert into public.job_checkouts", gen.render())

    def test_customer_and_sites_in_one_block(self) -> None:
        sql = gen.render()
        block = sql[sql.index("-- customers.json"):sql.index("-- job_types.json")]
        self.assertEqual(block.count("do $load$"), 1)
        self.assertLess(block.index("insert into public.customers"), block.index("insert into public.customer_sites"))
        self.assertLess(block.index("insert into public.customer_sites"), block.index("end\n$load$;"))

    def test_job_types_and_jobs(self) -> None:
        _s, _c, _cu, types, jobs, _a, _f = embedded(gen.render())
        assert isinstance(types, list) and isinstance(jobs, list)
        self.assertEqual(len(types), 10)
        general = [t for t in types if t["name"] == "General repair"]
        self.assertEqual([t["requires"] for t in general], [["Welding"]])  # Other Shop has a row too
        self.assertEqual(len(jobs), 365)
        by_status = {st: sum(j["status"] == st for j in jobs) for st in ("done", "cancelled", "open", "scheduled")}
        self.assertEqual(by_status, {"done": 333, "cancelled": 10, "open": 9, "scheduled": 13})
        first = next(j for j in jobs if j["client_id"].startswith("d1") and j["number"] == 1001)
        self.assertEqual((first["customer"], first["site"], first["machine"], first["job_type"]),
                         ("Brant Valley Pumps", "Pump shop", "Pump test stand", "Hydraulic pump rebuild"))
        self.assertEqual(first["description"], "Hydraulic pump rebuild: Pump test stand")
        for j in jobs:
            done = j["status"] == "done"
            self.assertEqual(j["done_day"] is not None, done, j["number"])
            self.assertEqual(j["labour_minutes"] is not None, done, j["number"])
            self.assertEqual(j["done_by"] is not None, done, j["number"])
            self.assertEqual(j["cancel_reason"] is not None, j["status"] == "cancelled", j["number"])
        self.assertEqual(max(j["number"] for j in jobs if j["client_id"].startswith("d1")), 1360)

    def test_assignments_one_per_scheduled_or_done_job(self) -> None:
        # Overseer 2026-12-06: done jobs were scheduled first, so they have one too (346 in all).
        rows = gen.assignments()
        jobs = {(j["client_id"], j["number"]): j for j in json.loads(
            (gen.DATA / "jobs.json").read_text(encoding="utf-8"))["rows"]}
        self.assertEqual(len(rows), 346)
        self.assertEqual(sum(jobs[(a["client_id"], a["number"])]["status"] == "scheduled" for a in rows), 13)
        self.assertEqual(len({(a["client_id"], a["number"]) for a in rows}), len(rows))
        for a in rows:
            j = jobs[(a["client_id"], a["number"])]
            self.assertIn(j["status"], ("scheduled", "done"), a["number"])
            self.assertEqual((a["user_id"], a["work_day"]), (j["assigned_user_id"], j["scheduled_day"]))
        self.assertTrue(any(a["client_id"].startswith("d2") for a in rows), "Other Shop needs one")
        self.assertIn("insert into public.assignments (client_id, job_id, user_id, work_on)", gen.render())

    def test_dates_count_from_the_shops_own_day(self) -> None:
        # The screens count days from the shop's date (clients.time_zone). current_date is UTC: from
        # 7 PM to midnight in Toronto it is a day ahead and "Expires in 7 days" read 8 (2026-12-05).
        text = gen.render()
        code = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("--"))
        self.assertNotIn("current_date", code)
        shop_day = "(now() at time zone cl.time_zone)::date"
        for col in ("issued_day", "expires_day", "done_day"):
            self.assertIn(f"{shop_day} + (r ->> '{col}')::int", code, col)
        self.assertEqual(code.count("join public.clients cl on cl.id = (r ->> 'client_id')::uuid"), 3)


if __name__ == "__main__":
    unittest.main()
