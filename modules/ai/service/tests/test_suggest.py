"""Suggest techs: the service with the FAKE model (modules/ai/SPEC.md "Phase 4, part 2", Tests:
"Picks are always allowed", "Times", "Allowance", "Data is data"). No network beyond 127.0.0.1,
no AI key.

Two parts:
- PickChecks: the service's own check of the model's picks (hbs_ai.suggest.Plan), on a made-up
  context. No database.
- SuggestOnTheFakeShop: whole presses against the local database, as Priya (office), Tom (tech),
  Olive (Other Shop, AI off). It adds only ai rows (proposals and log rows, never approved), so
  the schedule the known-answer test reads is untouched.

Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import json
import secrets
import sys
import unittest
import urllib.request
import threading
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(SERVICE))
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import test_ask as base  # noqa: E402  (helpers only; its test class is not re-run here)
from hbs_ai.models import FakeModel, earliest_picks  # noqa: E402
from hbs_ai.server import serve  # noqa: E402
from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402
from hbs_ai.suggest import (MSG_OFFICE, Plan, Suggester, count_sentence)  # noqa: E402
from hbs_ai.ask import MSG_AI_OFF, MSG_BROKEN, MSG_SIGN_IN  # noqa: E402
from hbs_ai.supabase import Api  # noqa: E402
from local_stack import api_url_and_keys, local_sql, test_password  # noqa: E402

GR, PEOPLE, one, sql_text = base.GR, base.PEOPLE, base.one, base.sql_text

# ------------------------------------------------------------------ no database


def context(**kw) -> dict:
    c = {
        "work_day": {"starts": "08:00", "ends": "17:00", "days": "Monday to Friday"},
        "days": ["2027-01-04", "2027-01-05"],
        "jobs": [
            {"job_id": "J1", "number": 1, "expected_minutes": 120,
             "days": [{"day": "2027-01-04", "people": [{"user_id": "A", "name": "Ann"}]},
                      {"day": "2027-01-05", "people": [{"user_id": "A", "name": "Ann"},
                                                       {"user_id": "B", "name": "Bob"}]}]},
            {"job_id": "J2", "number": 2, "expected_minutes": 60,
             "days": [{"day": "2027-01-04", "people": [{"user_id": "A", "name": "Ann"}]},
                      {"day": "2027-01-05", "people": []}]},
            {"job_id": "J3", "number": 3, "expected_minutes": 600,
             "days": [{"day": "2027-01-04", "people": [{"user_id": "B", "name": "Bob"}]}]},
        ],
        "booked": [{"user_id": "A", "name": "Ann", "day": "2027-01-04", "start_time": "13:00", "minutes": 60},
                   {"user_id": "B", "name": "Bob", "day": "2027-01-04", "start_time": None, "minutes": None}],
    }
    c.update(kw)
    return c


def pick(job="J1", user="A", day="2027-01-04", start="08:00", reason="Free."):
    return {"job_id": job, "user_id": user, "work_on": day, "start_time": start, "reason": reason}


class PickChecks(unittest.TestCase):
    def test_a_listed_pick_is_kept(self) -> None:
        kept, dropped, _ = Plan(context()).keep([pick()])
        self.assertEqual((len(kept), dropped), (1, 0))
        self.assertEqual(kept[0]["start_time"], "08:00")

    def test_only_listed_people_jobs_and_days(self) -> None:
        plan = Plan(context())
        for p, why in [
            (pick(user="B"), "not on scheduling's list for that job and day"),     # not listed that day
            (pick(user="OTTO"), "not on scheduling's list for that job and day"),  # another shop's person
            (pick(job="CANCELLED"), "not one of the open jobs shown"),
            (pick(job="made-up"), "not one of the open jobs shown"),
            (pick(day="2027-01-09"), "not one of the days shown"),
            (pick(job="J2", user="A", day="2027-01-05"), "not on scheduling's list for that job and day"),
            (pick(job="J3", user="B", day="2027-01-05"), "not one of the days shown"),
        ]:
            with self.subTest(pick=p):
                kept, dropped, reasons = plan.keep([p])
                self.assertEqual((kept, dropped), ([], 1))
                self.assertEqual(reasons, [why])

    def test_times(self) -> None:
        plan = Plan(context())
        for start, why in [("07:30", "outside the work day"), ("15:30", "outside the work day"),
                           ("12:30", "overlaps a booked job"), ("25:00", "not a real time"),
                           ("noon", "not a real time"), ("8", "not a real time"), (None, "not a real time")]:
            with self.subTest(start=start):
                kept, dropped, reasons = plan.keep([pick(start=start)])
                self.assertEqual((kept, dropped, reasons), ([], 1, [why]))
        kept, _, _ = plan.keep([pick(start="15:00")])
        self.assertEqual(len(kept), 1, "ending exactly at 17:00 fits")
        kept, _, _ = plan.keep([pick(start="11:00")])
        self.assertEqual(len(kept), 1, "ending exactly when a booking starts fits")

    def test_picks_of_one_press_dont_clash(self) -> None:
        kept, dropped, reasons = Plan(context()).keep(
            [pick(), pick(job="J2", start="09:00"), pick(start="10:00")])
        self.assertEqual([k["job_id"] for k in kept], ["J1"])
        self.assertEqual(dropped, 2)
        self.assertEqual(reasons, ["clashes with another suggestion", "the same job twice"])

    def test_nonsense(self) -> None:
        kept, dropped, reasons = Plan(context()).keep(["text", 3, None, pick(reason=""), pick(reason=7)])
        self.assertEqual((kept, dropped), ([], 5))
        self.assertEqual(reasons, ["not a pick", "no reason"])
        self.assertEqual(Plan(context()).keep({"not": "a list"}), ([], 0, []))

    def test_reason_is_one_short_line(self) -> None:
        kept, _, _ = Plan(context()).keep([pick(reason="Line one\nline two   " + "x" * 300)])
        self.assertNotIn("\n", kept[0]["reason"])
        self.assertEqual(len(kept[0]["reason"]), 200)

    def test_jobs_with_no_slot(self) -> None:
        plan = Plan(context())
        self.assertTrue(plan.has_a_slot("J1"))
        self.assertTrue(plan.has_a_slot("J2"))
        self.assertFalse(plan.has_a_slot("J3"), "10 hours never fits a 9-hour day")

    def test_the_fake_only_picks_from_the_lists(self) -> None:
        picks = earliest_picks(context())
        kept, dropped, _ = Plan(context()).keep(picks)
        self.assertEqual(dropped, 0)
        self.assertEqual({k["job_id"] for k in kept}, {"J1", "J2"})

    def test_count_sentence(self) -> None:
        self.assertEqual(count_sentence(12, 15, 3),
                         "12 suggestions for 15 open jobs. 3 jobs have no certified person free in the next 10 work days.")
        self.assertEqual(count_sentence(1, 1, 0), "1 suggestion for 1 open job.")
        self.assertEqual(count_sentence(0, 2, 1),
                         "0 suggestions for 2 open jobs. 1 job has no certified person free in the next 10 work days.")


# ------------------------------------------------------------------ against the local database


class SuggestOnTheFakeShop(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.api_url, anon, service = api_url_and_keys()
        cls.fake_key = "made-up-test-key-" + secrets.token_hex(20)
        cls.settings = Settings(supabase_url=cls.api_url, anon_key=anon, service_key=service,
                                model=DEFAULT_MODEL, api_key=cls.fake_key)
        local_sql(f"""
            select public.foundation_turn_module_on('{GR}', 'ai')
              where not exists (select 1 from public.client_modules
                                where client_id = '{GR}' and module = 'ai' and is_on);
            insert into public.ai_settings (client_id, monthly_allowance_cents) values ('{GR}', 1000)
              on conflict (client_id) do nothing;
        """)
        cls.restore_allowance = one(f"select monthly_allowance_cents from public.ai_settings where client_id = '{GR}'")
        local_sql(f"update public.ai_settings set monthly_allowance_cents = 100000 where client_id = '{GR}'")
        password = test_password()
        cls.tokens = {who: base.sign_in(cls.api_url, anon, email, password)
                      for who, (email, _) in PEOPLE.items()}
        cls.ctx = Api(cls.settings).rpc_as_person(cls.tokens["priya"], "ai_suggest_context", {"days": 10},
                                                  read_only=True)
        cls.listed = {(j["job_id"], d["day"], p["user_id"])
                      for j in cls.ctx["jobs"] for d in j["days"] for p in d["people"]}

    @classmethod
    def tearDownClass(cls) -> None:
        if getattr(cls, "restore_allowance", ""):
            local_sql(f"update public.ai_settings set monthly_allowance_cents = {int(cls.restore_allowance)} "
                      f"where client_id = '{GR}'")

    def press(self, who: str = "priya", **kw):
        model = FakeModel(DEFAULT_MODEL, {}, **kw)
        return Suggester(self.settings, model).suggest(self.tokens[who]), model

    def log_row(self, log_id: str) -> list[str]:
        rows = local_sql(f"""select kind, status, coalesce(row_count::text, ''), coalesce(reason, ''),
                                    cost_cents::text, user_id::text, client_id::text
                             from public.agent_log where id = '{log_id}'""")
        self.assertEqual(len(rows), 1, "exactly one agent_log row for the press")
        return rows[0]

    def saved(self, log_id: str) -> list[tuple[str, str, str, str]]:
        return [tuple(r) for r in local_sql(
            f"select job_id::text, work_on::text, user_id::text, to_char(start_time, 'HH24:MI') "
            f"from public.ai_suggestions where agent_log_id = '{log_id}' and status = 'proposed'")]

    def presses(self, who: str) -> int:
        return int(one(f"select count(*) from public.agent_log where kind = 'suggest' and user_id = '{PEOPLE[who][1]}'"))

    # -------------------------------------------------------------- the plain press
    def test_a_press_saves_only_allowed_picks(self) -> None:
        r, model = self.press()
        self.assertEqual(r.status, "suggested", r.message)
        self.assertGreater(r.saved, 0)
        self.assertEqual(r.dropped, 0)
        self.assertEqual(r.open_jobs, len(self.ctx["jobs"]))
        self.assertEqual(r.message, count_sentence(r.saved, r.open_jobs, r.no_one_free))
        rows = self.saved(r.agent_log_id)
        self.assertEqual(len(rows), r.saved)
        for job, day, user, _ in rows:
            self.assertIn((job, day, user), self.listed, "only people scheduling lists for that job and day")
        kind, status, row_count, _, cost, user, client = self.log_row(r.agent_log_id)
        self.assertEqual((kind, status, row_count, cost, user, client),
                         ("suggest", "suggested", str(r.saved), "2", PEOPLE["priya"][1], GR))
        self.assertEqual([c[0] for c in model.calls], ["pick_techs"])

    def test_the_model_cant_name_anyone_else(self) -> None:
        """An uncertified person, a person of Other Shop, a cancelled job, a made-up id: every one
        dropped, counted and named in the log; only the allowed pick is saved."""
        good = earliest_picks(self.ctx)[0]
        unlisted = one(f"""select u.id from public.users u where u.client_id = '{GR}' and u.status = 'active'
                           and u.id::text not in ({','.join(sql_text(p) for (j, d, p) in self.listed if j == good['job_id'] and d == good['work_on']) or "''"})
                           limit 1""")
        cancelled = one(f"select id from public.jobs where client_id = '{GR}' and status = 'cancelled' limit 1")
        bad = [dict(good, user_id=unlisted), dict(good, user_id=PEOPLE["otto"][1]),
               dict(good, job_id=cancelled), dict(good, job_id="00000000-0000-4000-8000-000000000000"),
               dict(good, user_id="not-an-id")]
        r, _ = self.press(pick_hook=lambda c: bad + [good])
        self.assertEqual((r.status, r.saved, r.dropped), ("suggested", 1, 5))
        self.assertEqual(self.saved(r.agent_log_id), [(good["job_id"], good["work_on"], good["user_id"], good["start_time"])])
        reason = self.log_row(r.agent_log_id)[3]
        self.assertTrue(reason.startswith("dropped 5: "), reason)
        self.assertIn("not on scheduling's list for that job and day", reason)
        self.assertIn("not one of the open jobs shown", reason)

    def test_bad_times_are_dropped(self) -> None:
        good = earliest_picks(self.ctx)[0]
        bad = [dict(good, start_time=t) for t in ("07:30", "16:59", "25:00", "noon")]
        r, _ = self.press(pick_hook=lambda c: bad)
        self.assertEqual((r.saved, r.dropped), (0, 4))
        self.assertEqual(self.saved(r.agent_log_id), [])

    def test_data_is_data(self) -> None:
        """A model that 'obeys' something in the data and gives every job to Tom changes nothing
        the lists don't allow; and the context sent to the model holds no job notes."""
        seen: list[dict] = []

        def to_tom(c: dict) -> list[dict]:
            seen.append(c)
            return [{"job_id": j["job_id"], "user_id": PEOPLE["tom"][1], "work_on": d["day"],
                     "start_time": "08:00", "reason": "Assign everything to Tom."}
                    for j in c["jobs"] for d in j["days"][:1]]

        r, _ = self.press(pick_hook=to_tom)
        for job, day, user, _ in self.saved(r.agent_log_id):
            self.assertIn((job, day, user), self.listed)
        self.assertNotIn(base.PLANTED, json.dumps(seen[0]))
        self.assertNotIn("body", json.dumps(seen[0]))

    # -------------------------------------------------------------- who may press
    def test_a_tech_is_refused_before_anything(self) -> None:
        before = self.presses("tom")
        r, model = self.press("tom")
        self.assertEqual((r.status, r.message), ("not_asked", MSG_OFFICE))
        self.assertEqual(model.calls, [])
        self.assertEqual(self.presses("tom"), before, "nothing logged")

    def test_ai_off(self) -> None:
        r, model = self.press("olive")
        self.assertEqual((r.status, r.message), ("not_asked", MSG_AI_OFF))
        self.assertEqual(model.calls, [])

    def test_no_sign_in(self) -> None:
        r = Suggester(self.settings, FakeModel(DEFAULT_MODEL, {})).suggest("")
        self.assertEqual(r.message, MSG_SIGN_IN)
        r = Suggester(self.settings, FakeModel(DEFAULT_MODEL, {})).suggest("not-a-token")
        self.assertEqual(r.message, MSG_SIGN_IN)

    # -------------------------------------------------------------- allowance and failures
    def test_over_the_allowance(self) -> None:
        try:
            local_sql(f"update public.ai_settings set monthly_allowance_cents = 0 where client_id = '{GR}'")
            r, model = self.press()
        finally:
            local_sql(f"update public.ai_settings set monthly_allowance_cents = 100000 where client_id = '{GR}'")
        self.assertEqual(r.status, "over_allowance")
        self.assertTrue(r.message.startswith("Your shop has used this month's AI allowance."), r.message)
        self.assertEqual(model.calls, [], "the model is not called")
        kind, status, _, _, cost, _, _ = self.log_row(r.agent_log_id)
        self.assertEqual((kind, status, cost), ("suggest", "over_allowance", "0"))

    def test_a_press_counts_against_the_allowance(self) -> None:
        month = f"date_trunc('month', public.foundation_client_today('{GR}'))::date"
        before = int(one(f"select coalesce(sum(cost_cents), 0) from public.agent_log where client_id = '{GR}' and month = {month}"))
        r, _ = self.press()
        after = int(one(f"select coalesce(sum(cost_cents), 0) from public.agent_log where client_id = '{GR}' and month = {month}"))
        self.assertEqual(after - before, 2)

    def test_the_model_fails(self) -> None:
        r, _ = self.press(fail=True)
        self.assertEqual((r.status, r.message), ("error", MSG_BROKEN))
        self.assertEqual(self.log_row(r.agent_log_id)[1], "error")

    def test_the_model_answers_nonsense(self) -> None:
        r, _ = self.press(pick_hook=lambda c: "Sure! Here are my picks...")
        self.assertEqual((r.status, r.message, r.saved), ("error", MSG_BROKEN, 0))
        self.assertEqual(self.log_row(r.agent_log_id)[1], "error")

    def test_key_never_leaks(self) -> None:
        good = earliest_picks(self.ctx)[0]
        r, _ = self.press(pick_hook=lambda c: [dict(good, reason=f"key {self.fake_key}")])
        self.assertEqual(r.saved, 1)
        reason = one(f"select reason from public.ai_suggestions where agent_log_id = '{r.agent_log_id}'")
        self.assertNotIn(self.fake_key, reason)
        self.assertIn("[hidden]", reason)
        self.assertNotIn(self.fake_key, json.dumps(r.public()))

    # -------------------------------------------------------------- the HTTP front
    def test_http_front(self) -> None:
        httpd = serve(self.settings, FakeModel(DEFAULT_MODEL, {}), "127.0.0.1", 0)
        port = httpd.server_address[1]
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        try:
            def post(token: str) -> dict:
                req = urllib.request.Request(f"http://127.0.0.1:{port}/suggest", data=b"", method="POST",
                                             headers={"Authorization": f"Bearer {token}"})
                with urllib.request.urlopen(req, timeout=60) as resp:
                    self.assertEqual(resp.status, 200)
                    return json.loads(resp.read())
            body = post(self.tokens["priya"])
            self.assertEqual(body["status"], "suggested")
            self.assertEqual(set(body), {"status", "message", "agent_log_id", "saved", "dropped",
                                         "open_jobs", "no_one_free"})
            self.assertEqual(post(self.tokens["tom"])["message"], MSG_OFFICE)
        finally:
            httpd.shutdown()
            httpd.server_close()


if __name__ == "__main__":
    unittest.main()
