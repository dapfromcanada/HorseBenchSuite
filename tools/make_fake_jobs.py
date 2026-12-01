"""Make the fake test shop's year of jobs: supabase/seed/data/jobs.json.

Grand River gets 360 jobs created over the 365 days before the seed day; Other Shop gets 5.
A fixed random seed means every run writes the same file, byte for byte, so the known answers
never drift. Dates are day offsets from the seed day (-1 = the day before the seed loads).

Grand River's 360 jobs (modules/foundation/SPEC.md, "The fake test shop"):
  - the 20 newest are still ahead: 8 `open` (not scheduled) and 12 `scheduled` for days 1..21
  - 10 of the rest are `cancelled`
  - the other 330 are `done`; all but the 5 most recently finished are invoiced
  - job numbers 1001..1360 in the order the jobs were created, unique per client
  - each job's tech holds every certification its job type needs, valid on the work day
    (certifications.json), so later scheduling tests start from clean history

Reads customers.json, job_types.json, parts.json and certifications.json from the same folder.

    python tools/make_fake_jobs.py           write jobs.json
    python tools/make_fake_jobs.py --check   fail (exit 2) if jobs.json isn't what this makes
    python tools/make_fake_jobs.py --json    print a JSON summary (CONTRACTS.md §6)

Exit codes (CONTRACTS.md §6): 0 pass, 2 fail, 3 could not run.
"""

from __future__ import annotations

import argparse
import json
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "supabase" / "seed" / "data"
OUT = DATA / "jobs.json"

RANDOM_SEED = 20261201
GRAND_RIVER = "d1000000-0000-4000-8000-000000000000"
OTHER_SHOP = "d2000000-0000-4000-8000-000000000000"
GR_TECHS = [  # people who do the work (the owner runs CNC jobs too)
    "d1000000-0000-4000-8000-000000000001",  # Dana Whitfield
    "d1000000-0000-4000-8000-000000000003",  # Marcus Bell
    "d1000000-0000-4000-8000-000000000004",  # Sofia Duarte
    "d1000000-0000-4000-8000-000000000005",  # Tom Kowalczyk
    "d1000000-0000-4000-8000-000000000006",  # Aaron Little
    "d1000000-0000-4000-8000-000000000007",  # Mei Chen
    "d1000000-0000-4000-8000-000000000008",  # Jordan Price
]
OTTO = "d2000000-0000-4000-8000-000000000002"

GR_JOBS, GR_OPEN, GR_SCHEDULED, GR_CANCELLED, GR_DONE_NOT_INVOICED = 360, 8, 12, 10, 5
FIRST_NUMBER = 1001

# Parts that make sense for each job type (part numbers from parts.json).
PARTS_FOR = {
    "hydraulic-pump-rebuild": ["SK-220", "SK-310", "HYD-OIL-46", "HYD-FIT-0606", "HYD-FLT-10", "SEAL-ORK"],
    "cnc-turned-part": ["INS-CNMG432", "INS-DNMG432", "INS-VCMT331"],
    "cnc-milled-part": ["INS-APKT1604"],
    "manual-machining": ["INS-TNMG332", "FST-SHCS-M8"],
    "weld-repair": ["WW-ER70S6-09", "WW-E7018-32", "WW-E71T1-12"],
    "conveyor-belt-replace": ["BELT-CONV-24", "BELT-LACE-24", "BRG-UCP205", "FST-HHCS-M12"],
    "bearing-replace": ["BRG-6204", "BRG-6205", "BRG-6305", "BRG-30206", "SEAL-35X52", "SEAL-45X62"],
    "equipment-move": ["FST-ANCH-12"],
    "inspection": [],
}
LITRE_OR_METRE = {"HYD-OIL-46": (2, 12), "BELT-CONV-24": (3, 15)}
NOTES = {
    "done": "Work finished and tested.",
    "cancelled": "Cancelled by the customer.",
    "open": "Waiting to be scheduled.",
    "scheduled": "Scheduled.",
}


class CannotRun(Exception):
    """A data file is missing or unreadable."""


def load(name: str) -> dict:
    path = DATA / name
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise CannotRun(f"can't read {path.relative_to(ROOT).as_posix()}: {exc}") from exc


def can_do(certs: dict[str, list[dict]], user_id: str, needs: list[str], day: int) -> bool:
    """True if the person holds every needed certification, valid on that day."""
    held = certs.get(user_id, [])
    for name in needs:
        if not any(c["certification"] == name and c["issued_day"] <= day < c["expires_day"]
                   for c in held):
            return False
    return True


def make_jobs() -> dict:
    rng = random.Random(RANDOM_SEED)
    customers = load("customers.json")["rows"]
    job_types = load("job_types.json")["rows"]
    parts = {p["part_number"]: p for p in load("parts.json")["rows"]}
    certs: dict[str, list[dict]] = {}
    for c in load("certifications.json")["rows"]:
        certs.setdefault(c["user_id"], []).append(c)

    gr_customers = [c for c in customers if c["client_id"] == GRAND_RIVER]
    gr_types = [t for t in job_types if t["client_id"] == GRAND_RIVER]
    for t in gr_types:
        for p in PARTS_FOR.get(t["key"], []):
            if p not in parts:
                raise CannotRun(f"part {p} (for {t['key']}) is not in parts.json")

    # Created days, oldest first. Day -365 .. -1.
    created = sorted(rng.randint(-365, -1) for _ in range(GR_JOBS))
    n_ahead = GR_OPEN + GR_SCHEDULED
    past = list(range(GR_JOBS - n_ahead))
    cancelled = set(rng.sample(past, GR_CANCELLED))

    jobs: list[dict] = []
    for i, day in enumerate(created):
        customer = rng.choice(gr_customers)
        site = rng.choice(customer["sites"])
        equipment = rng.choice(site["equipment"])
        job_type = rng.choice(gr_types)

        if i >= GR_JOBS - n_ahead:
            status = "open" if i < GR_JOBS - GR_SCHEDULED else "scheduled"
        elif i in cancelled:
            status = "cancelled"
        else:
            status = "done"

        job = {
            "client_id": GRAND_RIVER,
            "number": FIRST_NUMBER + i,
            "customer": customer["key"],
            "site": site["key"],
            "equipment": equipment["key"],
            "job_type": job_type["key"],
            "status": status,
            "created_day": day,
            "scheduled_day": None,
            "done_day": None,
            "assigned_user_id": None,
            "labour_minutes": 0,
            "parts_used": [],
            "invoiced": False,
            "invoice_day": None,
            "note": NOTES[status],
        }

        if status in ("done", "scheduled"):
            if status == "done":
                work_day = min(day + rng.randint(0, 10), -1)
            else:
                work_day = rng.randint(1, 21)
            able = [u for u in GR_TECHS if can_do(certs, u, job_type["requires"], work_day)]
            if not able and status == "scheduled":
                # e.g. a hydraulic rebuild after Tom's Lockout/tagout expires on day 7: nobody
                # may do it, so the booked job is a kind someone can do that day.
                doable = [t for t in gr_types
                          if any(can_do(certs, u, t["requires"], work_day) for u in GR_TECHS)]
                job_type = rng.choice(doable)
                job["job_type"] = job_type["key"]
                able = [u for u in GR_TECHS if can_do(certs, u, job_type["requires"], work_day)]
            if not able:
                raise CannotRun(f"nobody can do {job_type['key']} on day {work_day}")
            job["assigned_user_id"] = rng.choice(able)
            job["scheduled_day"] = work_day

        if status == "done":
            job["done_day"] = job["scheduled_day"]
            usual = job_type["usual_labour_minutes"]
            job["labour_minutes"] = max(30, usual + 30 * rng.randint(-2, 3))
            choices = PARTS_FOR.get(job_type["key"], [])
            for p in sorted(rng.sample(choices, min(len(choices), rng.randint(0, 3)))):
                low, high = LITRE_OR_METRE.get(p, (1, 2))
                job["parts_used"].append({"part_number": p, "qty": rng.randint(low, high)})

        jobs.append(job)

    # Invoices: every done job but the 5 most recently finished.
    done = sorted((j for j in jobs if j["status"] == "done"),
                  key=lambda j: (j["done_day"], j["number"]))
    for j in done[: len(done) - GR_DONE_NOT_INVOICED]:
        j["invoiced"] = True
        j["invoice_day"] = min(j["done_day"] + rng.randint(0, 3), -1)

    # Other Shop: 5 small jobs, enough for the isolation test to try to read.
    other = [
        ("done", -120, -118, 120, [{"part_number": "OS-BRG-6204", "qty": 2}], True),
        ("done", -60, -57, 90, [{"part_number": "OS-SEAL-35X52", "qty": 1}], True),
        ("done", -20, -19, 150, [{"part_number": "OS-OIL-46", "qty": 6}], True),
        ("scheduled", -3, 4, 0, [], False),
        ("open", -1, None, 0, [], False),
    ]
    for n, (status, day, work_day, minutes, used, invoiced) in enumerate(other):
        equipment = "sample-farms/water-pump" if n % 2 == 0 else "sample-farms/grain-auger"
        jobs.append({
            "client_id": OTHER_SHOP,
            "number": FIRST_NUMBER + n,
            "customer": "sample-farms",
            "site": "sample-farms/yard",
            "equipment": equipment,
            "job_type": "general-repair",
            "status": status,
            "created_day": day,
            "scheduled_day": work_day,
            "done_day": work_day if status == "done" else None,
            "assigned_user_id": OTTO if work_day is not None else None,
            "labour_minutes": minutes,
            "parts_used": used,
            "invoiced": invoiced,
            "invoice_day": work_day if invoiced else None,
            "note": NOTES[status],
        })

    return {
        "about": ("A year of jobs, made by tools/make_fake_jobs.py (random seed "
                  f"{RANDOM_SEED}); never edit by hand, run the script. Loaded by jobs, "
                  "scheduling and money. Days are offsets from the seed day. customer, site, "
                  "equipment and job_type are keys from customers.json and job_types.json; "
                  "parts_used names part numbers from parts.json (history only: parts.json "
                  "stock is what is on hand now)."),
        "version": 1,
        "rows": jobs,
    }


def render(doc: dict) -> str:
    return json.dumps(doc, indent=1, ensure_ascii=False) + "\n"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--check", action="store_true", help="only compare; don't write")
    ap.add_argument("--json", action="store_true", help="print a JSON summary")
    args = ap.parse_args(argv)

    def finish(code: int, status: str, summary: str, problems: list[str], counts: dict) -> int:
        if args.json:
            print(json.dumps({"status": status, "summary": summary, "counts": counts,
                              "problems": problems}))
        else:
            print(f"make_fake_jobs: {summary}")
            for p in problems:
                print(f"  - {p}")
        return code

    try:
        text = render(make_jobs())
        rows = json.loads(text)["rows"]
        counts = {"jobs": len(rows)}
        if args.check:
            current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
            if current.replace("\r\n", "\n") != text:
                return finish(2, "fail", "jobs.json is not what the script makes",
                              ["run: python tools/make_fake_jobs.py"], counts)
            return finish(0, "pass", f"jobs.json is up to date ({len(rows)} jobs)", [], counts)
        OUT.write_text(text, encoding="utf-8", newline="\n")
        return finish(0, "pass", f"wrote {len(rows)} jobs to "
                      f"{OUT.relative_to(ROOT).as_posix()}", [], counts)
    except CannotRun as exc:
        return finish(3, "could_not_run", str(exc), [str(exc)], {})
    except Exception as exc:  # an unhandled error is 3, never 0 (CONTRACTS.md §6)
        return finish(3, "could_not_run", f"unexpected error: {exc!r}", [repr(exc)], {})


if __name__ == "__main__":
    sys.exit(main())
