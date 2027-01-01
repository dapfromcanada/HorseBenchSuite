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


# data.sql's JSON values, in the order the file loads them (slice (k) added parts, the out jobs'
# allocations and money settings; parts must load before the field work's packets). Slice 5.4 added
# vendors after customers and the planning rows last (after the Suggest techs presses). Slice 5.5
# added the quotes after the planning rows. Slice 5.6 added the outside billing after the quotes;
# slice 5.7 the to-buy lines after the billing; slices 5.8 to 5.10 Truck 2's moves, the overlapping
# work orders and the plan overages, last, in that order. Slice 6.3 added the manufacturing rows
# (Pump cart PC-1) after the overages; slice 6.1 the manuals and then their pages (the same sample
# file, twice), last.
SECTIONS = ("settings", "certs", "customers", "vendors", "types", "jobs", "assign", "parts", "allocations",
            "field", "money", "invoices", "planning", "quotes", "billing", "to_buy", "shelf", "overlap",
            "overages", "manufacturing", "manuals", "manual_pages", "stations")


def sections(sql: str) -> dict[str, object]:
    values = embedded(sql)
    assert len(values) == len(SECTIONS), f"data.sql has {len(values)} JSON values, {len(SECTIONS)} expected"
    return dict(zip(SECTIONS, values))


def first_seven(sql: str) -> list[object]:
    """The seven values the slice (i) tests read, in their old order."""
    v = sections(sql)
    return [v[k] for k in ("settings", "certs", "customers", "types", "jobs", "assign", "field")]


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
        settings, certs, customers, _types, _jobs, _assign, _field = first_seven(gen.render())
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

    def test_manufacturing_rows_as_in_the_file(self) -> None:
        # Slice 6.3: Grand River's Pump cart PC-1, loaded last, exactly as manufacturing.json has it.
        self.assertEqual(sections(gen.render())["manufacturing"], gen.load("manufacturing"))

    def test_manuals_from_manuals_sample_file(self) -> None:
        # Slice 6.1: one manual per fake shop, from manuals' own sample file, for the rows and the pages.
        v = sections(gen.render())
        self.assertEqual(v["manuals"], gen.manuals())
        self.assertEqual(v["manual_pages"], gen.manuals())
        self.assertEqual(sorted((m["client_id"], len(m["pages"])) for m in gen.manuals()),
                         [("d1000000-0000-4000-8000-000000000000", 3), ("d2000000-0000-4000-8000-000000000000", 1)])
        self.assertIn("35 ft-lb", gen.manuals()[0]["pages"][1])  # the known answer's page 2

    def test_stations_rows_as_in_the_file_test_keys_only(self) -> None:
        # Slice 6.2: both shops' stations, keys, badges and scans, loaded last, exactly as
        # stations.json has them; each key a made-up test key, hashed as it loads (never stored).
        sql = gen.render()
        rows = sections(sql)["stations"]
        self.assertEqual(rows, gen.load("stations"))
        assert isinstance(rows, list)
        self.assertEqual({r["client_id"] for r in rows}, {"d1000000-0000-4000-8000-000000000000", "d2000000-0000-4000-8000-000000000000"})
        self.assertTrue(all(s["key"].startswith("hbs_st_test_") for r in rows for s in r["stations"]))
        self.assertIn("public.stations_key_hash(x ->> 'key')", sql)

    def test_only_the_stored_columns(self) -> None:
        settings, certs, customers, types, jobs, assign, field = first_seven(gen.render())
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

    def test_quotes_both_shops_names_not_keys(self) -> None:
        # Slice 5.5 (money's note 2026-12-21): Grand River a draft, an approved, a declined and an
        # accepted quote; Other Shop 1 accepted. Keys become names; no quote names a job (every seed
        # job keeps a blank quote); each accepted quote has a document and CO-1 on an open job.
        quotes = sections(gen.render())["quotes"]
        assert isinstance(quotes, list)
        self.assertEqual([(q["client_id"][:2], q["status"]) for q in quotes],
                         [("d1", "draft"), ("d1", "approved"), ("d1", "declined"), ("d1", "accepted"), ("d2", "accepted")])
        self.assertEqual([q["position"] for q in quotes], list(range(len(quotes))))
        names = {c["name"] for c in gen.load("customers")}
        self.assertTrue(all(q["customer"] in names for q in quotes))
        self.assertTrue(all("job_number" not in q for q in quotes))
        jobs = {(j["client_id"], j["number"]): j["status"] for j in gen.load("jobs")}
        for q in quotes:
            accepted = q["status"] == "accepted"
            self.assertEqual(bool(q["document"]), accepted)
            self.assertEqual(bool(q["change_order"]), accepted)
            if accepted:
                self.assertEqual(jobs[(q["client_id"], q["change_order"]["job_number"])], "open")
        vendors = {(v["client_id"], v["name"]) for v in gen.vendors()}
        for q in quotes:
            for item in q["planned"] + q["lines"]:
                if item["vendor"]:
                    self.assertIn((q["client_id"], item["vendor"]), vendors)

    def test_outside_billing_on_each_shops_planning_outside_work_order(self) -> None:
        # Slice 5.6 (money's note 2026-12-22): one row per business, on the planning job's outside
        # work order 3; Grand River markup 10%, Other Shop at cost; each with an actual cost.
        rows = sections(gen.render())["billing"]
        assert isinstance(rows, list)
        plan = {(p["client_id"], p["job_number"]) for p in gen.planning()}
        self.assertEqual([(r["client_id"][:2], r["how"], r["markup_percent"]) for r in rows],
                         [("d1", "markup", 10), ("d2", "at_cost", None)])
        for r in rows:
            self.assertIn((r["client_id"], r["job_number"]), plan)
            self.assertEqual(r["work_order"], 3)
            self.assertGreater(r["actual_cost_cents"], 0)

    def test_to_buy_lines_on_open_work_orders_not_job_1050(self) -> None:
        # Slice 5.7 (inventory's note 2026-12-23): Grand River a part ordered from its supplier and
        # a plain-words line requested; Other Shop one line; each on an open job; never job 1050.
        rows = sections(gen.render())["to_buy"]
        assert isinstance(rows, list)
        jobs = {(j["client_id"], j["number"]): j for j in gen.jobs()}
        vendors = {(v["client_id"], v["name"]): v for v in gen.vendors()}
        parts = {(p["client_id"], p["part_number"]) for p in gen.parts()}
        self.assertEqual(sorted((r["client_id"][:2], r["status"], r["part_number"] is not None) for r in rows),
                         [("d1", "ordered", True), ("d1", "requested", False), ("d2", "requested", False)])
        for r in rows:
            self.assertIn(jobs[(r["client_id"], r["job_number"])]["status"], ("open", "scheduled"))
            self.assertNotEqual(r["job_number"], 1050)
            self.assertGreater(r["qty"], 0)
            if r["part_number"]:
                self.assertIn((r["client_id"], r["part_number"]), parts)
            else:
                self.assertTrue((r["description"] or "").strip())
            if r["vendor"]:
                self.assertEqual(vendors[(r["client_id"], r["vendor"])]["kind"], "supplier")

    def test_shelf_truck_moves_one_past_the_shelf(self) -> None:
        # Slice 5.8 (inventory's note 2026-12-23): Grand River's Truck 2, moves of parts it has,
        # and exactly one move of more than the part's stock (Shop left below zero, flagged).
        rows = sections(gen.render())["shelf"]
        assert isinstance(rows, list)
        self.assertEqual([(r["client_id"][:2], r["location"]) for r in rows], [("d1", "Truck 2")])
        stock = {(p["client_id"], p["part_number"]): p["stock"] for p in gen.parts()}
        moves = rows[0]["moves"]
        self.assertTrue(all((rows[0]["client_id"], m["part_number"]) in stock and m["qty"] > 0 for m in moves))
        past = [m["part_number"] for m in moves if m["qty"] > stock[(rows[0]["client_id"], m["part_number"])]]
        self.assertEqual(past, ["HYD-QC-08"])

    def test_overlap_two_work_orders_same_person_times_overlap(self) -> None:
        # Slice 5.9: Sofia's scheduled job 1352, WO 1 at 9:00 for 120 min, WO 2 at 10:00 for 60.
        rows = sections(gen.render())["overlap"]
        assert isinstance(rows, list)
        jobs = {(j["client_id"], j["number"]): j for j in gen.load("jobs")}
        self.assertEqual(len(rows), 1)
        r = rows[0]
        job = jobs[(r["client_id"], r["job_number"])]
        self.assertEqual((job["status"], job["assigned_user_id"]), ("scheduled", r["user_id"]))

        def minutes(t: str) -> int:
            h, m = t.split(":")
            return int(h) * 60 + int(m)

        a, b = r["work_order_1"], r["work_order_2"]
        self.assertLess(minutes(a["start_time"]), minutes(b["start_time"]) + b["expected_minutes"])
        self.assertLess(minutes(b["start_time"]), minutes(a["start_time"]) + a["expected_minutes"])

    def test_overages_one_per_shop_already_emailed(self) -> None:
        # Slice 5.10 (the spec's Clarified section): one past, emailed row per shop, over the plan.
        rows = sections(gen.render())["overages"]
        assert isinstance(rows, list)
        self.assertEqual(sorted(r["client_id"][:2] for r in rows), ["d1", "d2"])
        for r in rows:
            self.assertGreater(r["people_count"], r["plan_max_people"])
            self.assertLess(r["at_day"], 0)
            self.assertIsNotNone(r["emailed_day"])
            self.assertEqual(r["by_user_id"][:2], r["client_id"][:2])

    def test_vendors_both_shops_stored_columns_only(self) -> None:        # Slice 5.4 (customers' note 2026-12-21): Grand River's 3 spec vendors and 1 at Other Shop.
        vendors = sections(gen.render())["vendors"]
        assert isinstance(vendors, list)
        self.assertEqual({k for v in vendors for k in v}, set(gen.VENDOR_KEYS))
        self.assertEqual(sorted((v["client_id"][:2], v["name"], v["kind"]) for v in vendors),
                         [("d1", "Bayview Concrete", "contractor"), ("d1", "Lift-Rite Cranes", "rental"),
                          ("d1", "Northline Engineering", "engineer"),
                          # Slice 5.7 (overseer approved 2026-12-23): the to-buy seed's supplier.
                          ("d1", "Wellington Industrial Supply", "supplier"), ("d2", "Harbour Rentals", "rental")])
        self.assertTrue(any(v["account_number"] and v["payment_terms"] for v in vendors if v["client_id"][:2] == "d1"))

    def test_planning_on_open_unassigned_jobs_loaded_last(self) -> None:
        # Slice 5.4 (jobs' note 2026-12-21): one row per shop, on an open job with no assignment,
        # a fixed document id in that shop's id range; loaded after everything else.
        sql = gen.render()
        plan = sections(sql)["planning"]
        assert isinstance(plan, list)
        jobs = {(j["client_id"], j["number"]): j for j in gen.jobs()}
        assigned = {(a["client_id"], a["number"]) for a in gen.assignments()}
        self.assertEqual(sorted(p["client_id"][:2] for p in plan), ["d1", "d2"])
        for p in plan:
            with self.subTest(shop=p["client_id"][:2]):
                key = (p["client_id"], p["job_number"])
                self.assertEqual(jobs[key]["status"], "open")
                self.assertNotIn(key, assigned)
                self.assertEqual(p["permit"]["status"], "approved")
                self.assertLess(p["permit"]["valid_from_day"], 0)
                self.assertGreater(p["permit"]["valid_to_day"], 0)
                self.assertTrue(p["document"]["id"].startswith(p["client_id"][:8]))
                self.assertRegex(p["document"]["file_name"], r"\.pdf$")
        self.assertGreater(sql.rindex("work_order_documents"), sql.rindex("seed_suggestions"))

    def test_outside_work_order_names_its_shops_vendor(self) -> None:
        # Slice 5.4 part 2 (jobs' note 2026-12-21): per shop, an outside work order 3 whose vendor is
        # in vendors.json for that shop, a quote good in the future and a cost of 0 or more.
        plan = sections(gen.render())["planning"]
        assert isinstance(plan, list)
        vendors = {(v["client_id"], v["name"]) for v in gen.vendors()}
        for p in plan:
            with self.subTest(shop=p["client_id"][:2]):
                o = p["outside"]
                self.assertIn((p["client_id"], o["vendor"]), vendors)
                self.assertGreater(o["good_until_day"], 0)
                self.assertGreaterEqual(o["cost_cents"], 0)
                self.assertTrue(o["title"])

    def test_planning_cert_warning_is_true_to_the_certifications(self) -> None:
        # Audit D1/D5 (jobs' note 2026-12-24): per shop, one named warning in job_cert_warnings, by a
        # person of that shop, with the app's wording, and true to certifications.json. Kept at
        # check-out, which the job page never shows, so no screen changes.
        plan = sections(gen.render())["planning"]
        assert isinstance(plan, list)
        cert_file = json.loads((gen.DATA / "certifications.json").read_text(encoding="utf-8"))
        certs = cert_file["rows"]
        for p in plan:
            with self.subTest(shop=p["client_id"][:2]):
                w = p["cert_warning"]
                self.assertEqual(w["source"], "check_out")
                self.assertTrue(w["user_id"].startswith(p["client_id"][:8]))
                held = [r for r in certs if r["user_id"] == w["user_id"]]
                self.assertTrue(held, "the person named holds certifications in the seed")
                name = held[0]["person"]
                m = re.fullmatch(re.escape(name) + r" can't do this job on \{on_day\}: (.+)\.", w["message"])
                assert m, w["message"]
                expired = re.fullmatch(r"(.+) expired on \{day:(-?\d+)\}", m.group(1))
                missing = re.fullmatch(r"missing (.+)", m.group(1))
                if expired:
                    self.assertIn((expired.group(1), int(expired.group(2))),
                                  [(r["certification"], r["expires_day"]) for r in held])
                    self.assertLess(int(expired.group(2)), w["on_day"])
                else:
                    assert missing, m.group(1)
                    self.assertIn(missing.group(1), cert_file["certifications"])
                    self.assertNotIn(missing.group(1), [r["certification"] for r in held])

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
        _s, _c, _cu, types, jobs, _a, _f = first_seven(gen.render())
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

    # ---- Phase 3 slice (k): parts and money settings (agreed with inventory and money 2026-12-09)

    def test_parts_only_for_businesses_with_inventory_on(self) -> None:
        v = sections(gen.render())
        parts = v["parts"]
        assert isinstance(parts, list)
        self.assertEqual(gen.clients_with("inventory"), {"d1000000-0000-4000-8000-000000000000"})
        self.assertEqual(len(parts), 40)
        self.assertEqual({p["client_id"] for p in parts}, {"d1000000-0000-4000-8000-000000000000"})
        self.assertEqual({k for p in parts for k in p}, set(gen.PART_KEYS))
        self.assertEqual(sum(p["stock"] == 0 for p in parts), 3)
        self.assertEqual(sum(0 < p["stock"] < p["reorder_level"] for p in parts), 5)
        sk = [p for p in parts if p["part_number"] in ("SK-220", "HYD-OIL-46")]
        self.assertEqual(sorted((p["part_number"], p["price_cents"], p["unit"]) for p in sk),
                         [("HYD-OIL-46", 925, "L"), ("SK-220", 6450, "each")])

    def test_out_jobs_parts_are_allocated_before_they_went_out(self) -> None:
        v = sections(gen.render())
        held = v["allocations"]
        assert isinstance(held, list)
        parts = {(p["client_id"], p["part_number"]): p for p in gen.parts()}
        out = {(r["client_id"], r["number"]): r for r in gen.load("field_work") if r["state"] == "out"}
        self.assertEqual(sorted((a["number"], a["part_number"], a["qty"]) for a in held),
                         [(1350, "FST-ANCH-12", 1), (1351, "FST-ANCH-12", 2)])
        for a in held:
            r = out[(a["client_id"], a["number"])]  # only jobs out on a tablet now
            self.assertIn((a["client_id"], a["part_number"]), parts, "a loaded part of that business")
            self.assertLess((a["at"]["day"], a["at"]["time"]), (r["out"]["day"], r["out"]["time"]))
            # Not the known-answer parts (step 5p allocates them to a new job).
            self.assertNotIn(a["part_number"], ("SK-220", "HYD-OIL-46"))
        self.assertFalse([r for r in gen.load("field_work") if r.get("parts") and r["state"] != "out"])
        self.assertFalse([a for a in held if a["client_id"] not in gen.clients_with("inventory")])

    def test_inventory_sql_keeps_on_hand_as_listed_and_loads_before_the_packets(self) -> None:
        text = gen.render()
        self.assertLess(text.index("insert into public.inventory_moves"), text.index("insert into public.job_checkouts"))
        self.assertIn("(r ->> 'stock')::numeric + coalesce(h.qty, 0)", text)  # receive = stock + held
        self.assertIn("public.inventory_packet_parts(job)", text)
        self.assertIn("jsonb_build_object('parts', pp.parts)", text)
        self.assertIn("md5(format('seed receive %s %s'", text)

    def test_money_settings_from_clients(self) -> None:
        v = sections(gen.render())
        rows = v["money"]
        assert isinstance(rows, list)
        self.assertEqual(sorted((r["client_id"][:2], r["labour_rate_cents_per_h"], r["currency"], r["tax_name"],
                                 r["tax_rate_percent"]) for r in rows),
                         [("d1", 11000, "CAD", "HST", 13), ("d2", 9500, "CAD", "GST", 5)])
        clients = {c["client_id"]: c for c in gen.load("clients")}
        for r in rows:
            c = clients[r["client_id"]]
            self.assertEqual((r["payment_terms_days"], r["next_invoice_number"]),
                             (c.get("payment_terms_days"), c.get("first_invoice_number")))
        # Derek, 2026-12-09: 30 days, numbers from 2001 in both shops.
        self.assertEqual({(c["payment_terms_days"], c["first_invoice_number"]) for c in clients.values()}, {(30, 2001)})

    def test_one_invoice_per_invoiced_job_numbered_in_invoice_day_order(self) -> None:
        v = sections(gen.render())
        invs = v["invoices"]
        assert isinstance(invs, list)
        jobs = {(j["client_id"], j["number"]): j for j in gen.load("jobs")}
        self.assertEqual({(i["client_id"], i["job_number"]) for i in invs},
                         {k for k, j in jobs.items() if j["invoiced"]})
        for client, count in (("d1000000-0000-4000-8000-000000000000", 325), ("d2000000-0000-4000-8000-000000000000", 3)):
            mine = [i for i in invs if i["client_id"] == client]
            self.assertEqual([i["number"] for i in mine], list(range(2001, 2001 + count)))
            order = [(i["invoice_day"], i["job_number"]) for i in mine]
            self.assertEqual(order, sorted(order))
        parts = {(p["client_id"], p["part_number"]): p for p in gen.load("parts")}
        for i in invs:
            used = jobs[(i["client_id"], i["job_number"])]["parts_used"]
            self.assertEqual(sorted((p["part_number"], p["qty"]) for p in i["parts"]),
                             sorted((u["part_number"], u["qty"]) for u in used))
            for p in i["parts"]:
                self.assertEqual(p["price_cents"], parts[(i["client_id"], p["part_number"])]["price_cents"])
        text = gen.render()
        self.assertIn("'Labour, ' || trim_scale(round(job.labour_minutes / 60.0, 2)) || ' h'", text)
        self.assertIn("issued + 14, 'e-transfer'", text)
        self.assertLess(text.index("insert into public.money_settings"), text.index("insert into public.money_invoices"))


if __name__ == "__main__":
    unittest.main()
