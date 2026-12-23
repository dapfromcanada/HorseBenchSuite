"""The overage emails to our side (slice 5.10, backoffice SPEC.md).

Runs the REAL sender against the LOCAL stack (or the test slot the run uses), with a FAKE
mailer: no real email is ever sent. One test runs the script as a subprocess with the real SMTP
mailer pointed at a closed port on 127.0.0.1, to prove it only contacts the mail server when
there is something to send, and that a server that won't take the email leaves rows unsent.

The overage rows are made here, as postgres (inside the local database container), in the
seeded fake shops; each test removes its own rows. Any other unsent row already in the database
(another test's) is set aside for the test (marked) and put back exactly as it was afterwards,
so these tests send only their own rows.

What it checks:
- One email per unsent row, oldest first, to our address; then emailed_at is set.
- The email names the shop, plan, people count, the person, who did it, and when.
- Rows already emailed (the seed's) are never sent again; a second run sends nothing.
- A failed email stays unsent, is tried again in the run (--tries), and is sent by a later run.
- A row marked by someone else while this run was sending is reported, never marked twice.
- Two claims (or two whole runs) at once never get the same row: each row gets one email.
- A claim under 10 minutes old is held; an older one (a run that died) is taken again; a
  failed email gives its claim back.
- Missing or wrong settings exit 3 and send nothing; no key or password is ever printed.

Run from the repo root:  python -m unittest discover -s modules/backoffice/service/tests -v
"""

from __future__ import annotations

import json
import os
import re
import secrets
import subprocess
import sys
import threading
import unittest
from email.message import EmailMessage
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
SERVICE = ROOT / "modules" / "backoffice" / "service"
sys.path.insert(0, str(SERVICE))
sys.path.insert(0, str(ROOT / "tools"))

import overage_emails as oe  # noqa: E402
from local_stack import api_url_and_keys  # noqa: E402
from local_stack import local_sql as _local_sql  # noqa: E402

GRAND_RIVER = "d1000000-0000-4000-8000-000000000000"
OTHER_SHOP = "d2000000-0000-4000-8000-000000000000"
DANA = "dana.whitfield@grandriver.test"
PRIYA = "priya.raman@grandriver.test"
OUR_ADDRESS = "overages@ourside.test"


TAG = re.compile(r"^(INSERT|UPDATE|DELETE|SELECT) \d+( \d+)?$")


def local_sql(sql: str) -> list[list[str]]:
    """Rows only: psql also prints command tags ("UPDATE 0") for statements with RETURNING."""
    return [r for r in _local_sql(sql) if not (len(r) == 1 and TAG.match(r[0]))]


def q(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


class FakeMailer:
    """Keeps every email instead of sending it. `fail` = how many sends to refuse first."""

    def __init__(self, fail: int = 0, on_send=None) -> None:  # noqa: ANN001
        self.sent: list[EmailMessage] = []
        self.tries = 0
        self.fail = fail
        self.on_send = on_send

    def send(self, message: EmailMessage) -> None:
        self.tries += 1
        if self.tries <= self.fail:
            raise oe.SendFailed("fake mailer: refused (test only)")
        if self.on_send:
            self.on_send(message)
        self.sent.append(message)

    def ids(self) -> list[str]:
        return [m["X-HBS-Overage-Id"] for m in self.sent]


class OverageEmails(unittest.TestCase):

    @classmethod
    def setUpClass(cls) -> None:
        cls.api, cls.anon, cls.service = api_url_and_keys(None)
        found = local_sql(f"select email, id from public.users where email in ({q(DANA)}, {q(PRIYA)})")
        if len(found) != 2:
            raise unittest.SkipTest("the fake shop isn't seeded: run `npx supabase db reset`")
        cls.ids = dict(found)

    def setUp(self) -> None:
        self.mine: list[str] = []
        # Set aside other unsent rows (another test's) for this test; put back afterwards.
        self.aside = [r[0] for r in local_sql(
            "update public.foundation_plan_overages set emailed_at = '1999-01-01'"
            " where emailed_at is null returning id")]
        self.addCleanup(self.put_back)

    def put_back(self) -> None:
        if self.mine:
            local_sql("delete from public.foundation_plan_overages where id in ("
                      + ",".join(q(i) for i in self.mine) + ")")
        if self.aside:
            local_sql("update public.foundation_plan_overages set emailed_at = null where id in ("
                      + ",".join(q(i) for i in self.aside) + ")")

    # ---------------------------------------------------------------- helpers

    def settings(self) -> dict[str, str]:
        return {"api": self.api, "service": self.service, "to": OUR_ADDRESS,
                "smtp_from": "hbs@ourside.test"}

    def add_row(self, client: str = GRAND_RIVER, person: str | None = None,
                by: str | None = None, count: int = 6, max_people: int = 5,
                at: str = "2026-12-23 14:05:00+00", emailed: bool = False) -> str:
        value = lambda v: q(v) if v else "null"  # noqa: E731
        row = local_sql(
            "insert into public.foundation_plan_overages"
            " (client_id, person_id, people_count, plan_max_people, by_user_id, at, emailed_at)"
            f" values ({q(client)}, {value(person)}, {count}, {max_people}, {value(by)}, {q(at)},"
            f" {'now()' if emailed else 'null'}) returning id")[0][0]
        self.mine.append(row)
        return row

    def emailed_at(self, row: str) -> str:
        # "" when unsent (local_sql drops blank lines, so ask for a word and turn it back).
        value = local_sql(f"select coalesce(emailed_at::text, 'unsent') from public.foundation_plan_overages"
                          f" where id = {q(row)}")[0][0]
        return "" if value == "unsent" else value

    def env(self, **override: str | None) -> dict[str, str]:
        env = {k: v for k, v in os.environ.items() if not k.startswith(("HBS_", "SUPABASE_"))}
        env.update({"SUPABASE_URL": self.api, "SUPABASE_SERVICE_ROLE_KEY": self.service,
                    "HBS_OVERAGE_EMAIL_TO": OUR_ADDRESS, "HBS_SMTP_HOST": "127.0.0.1",
                    "HBS_SMTP_PORT": "9", "HBS_SMTP_FROM": "hbs@ourside.test",
                    "HBS_SMTP_TLS": "none", "HBS_SMTP_USER": "smtp-user-for-test",
                    "HBS_SMTP_PASSWORD": "smtp-password-for-test"})
        for k, v in override.items():
            if v is None:
                env.pop(k, None)
            else:
                env[k] = v
        return env

    def run_cli(self, env: dict[str, str]) -> tuple[int, dict, str]:
        done = subprocess.run([sys.executable, str(SERVICE / "overage_emails.py"), "--json"],
                              cwd=ROOT, env=env, capture_output=True, text=True, timeout=180)
        lines = [ln for ln in done.stdout.splitlines() if ln.strip()]
        self.assertEqual(len(lines), 1, f"--json must print one object: {done.stdout!r}")
        result = json.loads(lines[0])
        print(f"\n  overage_emails -> exit {done.returncode}: {result}")
        for secret in (self.service, "smtp-password-for-test"):
            self.assertNotIn(secret, done.stdout + done.stderr, "a key or password was printed")
        return done.returncode, result, done.stderr

    # ---------------------------------------------------------------- sending

    def test_one_email_per_unsent_row_oldest_first_then_marked(self) -> None:
        later = self.add_row(person=self.ids[PRIYA], by=self.ids[DANA], at="2026-12-23 15:00:00+00")
        first = self.add_row(client=OTHER_SHOP, count=4, max_people=3, at="2026-12-23 09:00:00+00")
        mailer = FakeMailer()
        r = oe.send_all(self.settings(), mailer)
        self.assertEqual(mailer.ids(), [first, later], "one email per row, oldest first")
        self.assertEqual((r["sent"], r["failed"], r["unmarked"]), ([first, later], [], []))
        self.assertTrue(self.emailed_at(first) and self.emailed_at(later), "both marked emailed")
        for m in mailer.sent:
            self.assertEqual(m["To"], OUR_ADDRESS)

        # A second run finds nothing to send.
        again = FakeMailer()
        r = oe.send_all(self.settings(), again)
        self.assertEqual((again.sent, r["found"]), ([], 0))

    def test_the_email_says_what_happened(self) -> None:
        row = self.add_row(person=self.ids[PRIYA], by=self.ids[DANA], count=7, max_people=5,
                           at="2026-12-23 14:05:00+00")
        mailer = FakeMailer()
        oe.send_all(self.settings(), mailer)
        msg = mailer.sent[0]
        body = msg.get_content()
        print("\n" + msg["Subject"] + "\n" + body)
        self.assertEqual(msg["Subject"],
                         "Over plan: Grand River Machine & Repair has 7 people, plan allows 5")
        for words in ("Grand River Machine & Repair went over its plan's people limit.",
                      f"Shop:          Grand River Machine & Repair ({GRAND_RIVER})",
                      "Plan limit:    5 people at the time (plan now: team_10)", "People now:    7 (active or invited), 2 over",
                      f"<{PRIYA}>", f"<{DANA}>", "2026-12-23 09:05 America/Toronto (2026-12-23 14:05 UTC)",
                      f"Overage id:    {row}"):
            self.assertIn(words, body)

    def test_cancelled_person_and_our_own_tool_are_named_plainly(self) -> None:
        self.add_row(person="00000000-0000-4000-8000-00000000dead", by=None)
        mailer = FakeMailer()
        oe.send_all(self.settings(), mailer)
        body = mailer.sent[0].get_content()
        self.assertIn("Person added:  no longer in the shop (invite cancelled)", body)
        self.assertIn("Done by:       HorseBenchSuite (our own tool)", body)

    def test_already_emailed_rows_are_never_sent(self) -> None:
        done = self.add_row(emailed=True)
        before = self.emailed_at(done)
        seed = local_sql("select count(*) from public.foundation_plan_overages"
                         " where emailed_at is not null and emailed_at > '2000-01-01'")[0][0]
        mailer = FakeMailer()
        r = oe.send_all(self.settings(), mailer)
        self.assertEqual((mailer.sent, r["found"]), ([], 0), f"{seed} already-emailed rows exist")
        self.assertEqual(self.emailed_at(done), before, "an emailed row was touched")

    # ---------------------------------------------------------------- failures

    def test_a_failed_email_stays_unsent_and_is_sent_next_run(self) -> None:
        row = self.add_row()
        broken = FakeMailer(fail=99)
        r = oe.send_all(self.settings(), broken, tries=2)
        self.assertEqual((broken.tries, broken.sent, r["failed"]), (2, [], [row]),
                         "tried twice, then left")
        self.assertEqual(self.emailed_at(row), "", "a failed email must stay unsent")
        self.assertTrue(r["problems"])

        fixed = FakeMailer()
        r = oe.send_all(self.settings(), fixed)
        self.assertEqual((fixed.ids(), r["sent"]), ([row], [row]))
        self.assertTrue(self.emailed_at(row))

    def test_a_second_try_in_the_same_run(self) -> None:
        row = self.add_row()
        flaky = FakeMailer(fail=1)
        r = oe.send_all(self.settings(), flaky, tries=2)
        self.assertEqual((flaky.tries, flaky.ids(), r["sent"]), (2, [row], [row]))

    def test_one_failure_doesnt_stop_the_others(self) -> None:
        a = self.add_row(at="2026-12-23 10:00:00+00")
        b = self.add_row(at="2026-12-23 11:00:00+00")
        mailer = FakeMailer(fail=1)
        r = oe.send_all(self.settings(), mailer, tries=1)
        self.assertEqual((r["failed"], r["sent"]), ([a], [b]))
        self.assertEqual(self.emailed_at(a), "")

    def test_a_row_marked_meanwhile_is_reported_not_marked_twice(self) -> None:
        row = self.add_row()
        stamp = "2026-12-23 20:00:00+00"

        def someone_else_marks(_msg: EmailMessage) -> None:
            local_sql(f"update public.foundation_plan_overages set emailed_at = {q(stamp)}"
                      f" where id = {q(row)}")

        r = oe.send_all(self.settings(), FakeMailer(on_send=someone_else_marks))
        self.assertEqual((r["sent"], r["unmarked"]), ([], [row]))
        self.assertEqual(self.emailed_at(row), "2026-12-23 20:00:00+00", "the other mark was changed")

    # ---------------------------------------------------------------- two runs at once

    def at_once(self, *jobs):  # noqa: ANN002, ANN201
        """Run the jobs in threads that start together; return their results in order."""
        gate = threading.Barrier(len(jobs))
        results: list = [None] * len(jobs)
        errors: list = []

        def go(i: int, job) -> None:  # noqa: ANN001
            try:
                gate.wait(timeout=30)
                results[i] = job()
            except Exception as exc:  # noqa: BLE001 - reported below
                errors.append(exc)

        threads = [threading.Thread(target=go, args=(i, j)) for i, j in enumerate(jobs)]
        for t in threads:
            t.start()
        for t in threads:
            t.join(timeout=120)
        self.assertEqual(errors, [])
        return results

    def test_two_claims_at_once_never_get_the_same_row(self) -> None:
        rows = [self.add_row(at=f"2026-12-23 10:{m:02d}:00+00") for m in range(20)]
        s = self.settings()
        for round_no in range(5):
            with self.subTest(round=round_no):
                a, b = self.at_once(lambda: oe.claim(s, 20), lambda: oe.claim(s, 20))
                ids_a, ids_b = {r["id"] for r in a}, {r["id"] for r in b}
                self.assertEqual(ids_a & ids_b, set(), "two claims got the same row")
                self.assertEqual(ids_a | ids_b, set(rows), "every row claimed once")
                self.assertTrue(all(r["email_claimed_at"] for r in a + b))
            local_sql("update public.foundation_plan_overages set email_claimed_at = null where id in ("
                      + ",".join(q(i) for i in rows) + ")")

    def test_two_runs_at_once_send_each_row_exactly_once(self) -> None:
        rows = [self.add_row(at=f"2026-12-23 11:{m:02d}:00+00") for m in range(10)]
        one, two = FakeMailer(), FakeMailer()
        s = self.settings()
        self.at_once(lambda: oe.send_all(s, one), lambda: oe.send_all(s, two))
        both = one.ids() + two.ids()
        print(f"\n  two runs at once: {len(one.ids())} + {len(two.ids())} emails for {len(rows)} rows")
        self.assertEqual(sorted(both), sorted(rows), "each row exactly one email")
        self.assertTrue(all(self.emailed_at(r) for r in rows))

    def test_a_claim_older_than_10_minutes_is_tried_again(self) -> None:
        row = self.add_row()
        s = self.settings()
        self.assertEqual([r["id"] for r in oe.claim(s, 5)], [row])   # a run claims it, then dies
        mailer = FakeMailer()
        r = oe.send_all(s, mailer)
        self.assertEqual((mailer.sent, r["found"]), ([], 0), "a fresh claim (under 10 min) is held")
        self.assertEqual(self.emailed_at(row), "")

        local_sql("update public.foundation_plan_overages"
                  f" set email_claimed_at = now() - interval '11 minutes' where id = {q(row)}")
        r = oe.send_all(s, mailer)
        self.assertEqual((mailer.ids(), r["sent"]), ([row], [row]), "an old claim is taken again")
        self.assertTrue(self.emailed_at(row))

    def test_a_failed_email_gives_its_claim_back(self) -> None:
        row = self.add_row()
        oe.send_all(self.settings(), FakeMailer(fail=99), tries=1)
        claimed = local_sql("select coalesce(email_claimed_at::text, 'none') from public.foundation_plan_overages"
                            f" where id = {q(row)}")[0][0]
        self.assertEqual(claimed, "none", "a failed row must be free for the next run")

    # ---------------------------------------------------------------- the script itself

    def test_script_exit_codes_with_the_real_mailer(self) -> None:
        # Nothing to send: exit 0, and the (closed) mail server is never contacted.
        code, result, _ = self.run_cli(self.env())
        self.assertEqual((code, result["status"], result["counts"]["found"]), (0, "pass", 0))

        # Something to send, but the mail server won't take it: exit 2, the row stays unsent.
        row = self.add_row()
        code, result, stderr = self.run_cli(self.env())
        self.assertEqual((code, result["status"], result["failed"]), (2, "fail", [row]))
        self.assertEqual(self.emailed_at(row), "")
        self.assertIn("mail server", stderr)
        self.assertNotIn("Errno", json.dumps(result), "raw server messages go to stderr only")

    def test_missing_settings_exit_3_and_send_nothing(self) -> None:
        row = self.add_row()
        cases = [
            ({"SUPABASE_SERVICE_ROLE_KEY": None}, "SUPABASE_SERVICE_ROLE_KEY is not set"),
            ({"HBS_OVERAGE_EMAIL_TO": None}, "HBS_OVERAGE_EMAIL_TO must be"),
            ({"HBS_OVERAGE_EMAIL_TO": "not-an-address"}, "HBS_OVERAGE_EMAIL_TO must be"),
            ({"HBS_SMTP_HOST": None}, "HBS_SMTP_HOST is not set"),
            ({"HBS_SMTP_FROM": None}, "HBS_SMTP_FROM must be"),
            ({"HBS_SMTP_HOST": "smtp.example.com"}, '"none" is only for 127.0.0.1'),
            ({"HBS_SMTP_TLS": "maybe"}, "HBS_SMTP_TLS must be"),
            ({"SUPABASE_URL": "http://db.example.com"}, "must use https"),
        ]
        for override, words in cases:
            with self.subTest(words=words):
                code, result, _ = self.run_cli(self.env(**override))
                self.assertEqual((code, result["status"]), (3, "could_not_run"))
                self.assertIn(words, result["summary"])
        self.assertEqual(self.emailed_at(row), "", "nothing may be marked when it can't run")


if __name__ == "__main__":
    unittest.main()
