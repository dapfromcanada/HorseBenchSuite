"""Phase 4 fixes (oversight/AUDIT_LOG.md X5, X6), with the FAKE model. No network beyond
127.0.0.1, no AI key.

X5  No speed limit, and the cap went over: 980 questions in 11 s took Grand River to $10.03 of a
    $10.00 allowance. Now:
    - one person gets at most 10 model uses a minute (questions and Suggest techs presses
      together); the 11th is refused with MSG_TOO_FAST, no model call, nothing logged;
    - many people asking at the same moment never take the month past the allowance: each
      question holds what it could cost before its model call, and is refused (over_allowance,
      the database's own words) when that wouldn't fit.
X6  "What is the total of all invoices?" answered "The answer is 16147187." (raw cents). Money
    columns (ending _cents) reach the model, and so the answer, as dollars: "$161,471.87". The
    rows under "How I got this" are left as the query gave them.

Needs the local stack, migrated and seeded, with the test passwords (see test_ask.py).
Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import re
import secrets
import sys
import threading
import unittest
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(SERVICE))
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import test_ask as base  # noqa: E402  (helpers only)
from hbs_ai.ask import Asker  # noqa: E402
from hbs_ai.models import FakeModel  # noqa: E402
from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402
from hbs_ai.suggest import Suggester  # noqa: E402
from hbs_ai.supabase import Api  # noqa: E402
from local_stack import api_url_and_keys, local_sql, test_password  # noqa: E402

GR, PEOPLE, one = base.GR, base.PEOPLE, base.one
Q_OPEN, Q_INVOICES, QUERIES = base.Q_OPEN, base.Q_INVOICES, base.QUERIES
MONTH = f"date_trunc('month', public.foundation_client_today('{GR}'))::date"


# ------------------------------------------------------------------ no database

class MoneyAsDollars(unittest.TestCase):
    def test_cents_columns_become_dollars(self) -> None:
        from hbs_ai.ask import money_as_dollars
        self.assertEqual(money_as_dollars([{"total_cents": 16147187}]), [{"total": "$161,471.87"}])
        self.assertEqual(money_as_dollars([{"cost_cents": 5, "price_cents": "120000", "name": "Belt"}]),
                         [{"cost": "$0.05", "price": "$1,200.00", "name": "Belt"}])
        self.assertEqual(money_as_dollars([{"refund_cents": -250}]), [{"refund": "-$2.50"}])
        self.assertEqual(money_as_dollars([{"total_cents": None}]), [{"total": None}])

    def test_other_columns_untouched(self) -> None:
        from hbs_ai.ask import money_as_dollars
        rows = [{"open_jobs": 7, "name": "cents_note", "job_id": "x"}]
        self.assertEqual(money_as_dollars(rows), rows)

    def test_a_name_already_taken_keeps_cents_name(self) -> None:
        from hbs_ai.ask import money_as_dollars
        self.assertEqual(money_as_dollars([{"total": 3, "total_cents": 300}]),
                         [{"total": 3, "total_cents": "$3.00"}])

    def test_not_a_number_is_left_alone(self) -> None:
        from hbs_ai.ask import money_as_dollars
        self.assertEqual(money_as_dollars([{"total_cents": "n/a"}]), [{"total_cents": "n/a"}])


class SpeedLimit(unittest.TestCase):
    """The per-person count, on its own clock (no database)."""

    def test_ten_a_minute_then_refused_until_the_minute_passes(self) -> None:
        from hbs_ai.budget import Budget
        now = [1000.0]
        b = Budget(None, per_minute=10, clock=lambda: now[0])
        self.assertTrue(all(b.admit("p1") for _ in range(10)))
        self.assertFalse(b.admit("p1"), "the 11th in the minute is refused")
        self.assertTrue(b.admit("p2"), "another person has their own count")
        now[0] += 59.0
        self.assertFalse(b.admit("p1"))
        now[0] += 1.5
        self.assertTrue(b.admit("p1"), "a minute after the first, there's room again")

    def test_refused_tries_dont_count(self) -> None:
        from hbs_ai.budget import Budget
        now = [0.0]
        b = Budget(None, per_minute=2, clock=lambda: now[0])
        b.admit("p"), b.admit("p")
        for _ in range(50):
            b.admit("p")
        now[0] += 61
        self.assertTrue(b.admit("p"))


# ------------------------------------------------------------------ against the local database

class FixesOnTheFakeShop(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.api_url, anon, service = api_url_and_keys()
        cls.settings = Settings(supabase_url=cls.api_url, anon_key=anon, service_key=service,
                                model=DEFAULT_MODEL, api_key="made-up-test-key-" + secrets.token_hex(20))
        local_sql(f"""
            select public.foundation_turn_module_on('{GR}', 'ai')
              where not exists (select 1 from public.client_modules
                                where client_id = '{GR}' and module = 'ai' and is_on);
            insert into public.ai_settings (client_id, monthly_allowance_cents) values ('{GR}', 1000)
              on conflict (client_id) do nothing;
        """)
        cls.restore = int(one(f"select monthly_allowance_cents from public.ai_settings where client_id = '{GR}'"))
        password = test_password()
        cls.tokens = {who: base.sign_in(cls.api_url, anon, email, password)
                      for who, (email, _) in PEOPLE.items()}

    @classmethod
    def tearDownClass(cls) -> None:
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {cls.restore} where client_id = '{GR}'")

    def used(self) -> int:
        return int(one(f"select coalesce(sum(cost_cents), 0) from public.agent_log "
                       f"where client_id = '{GR}' and month = {MONTH}"))

    def allow(self, cents: int) -> None:
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {cents} where client_id = '{GR}'")

    def rows_for(self, who: str) -> int:
        return int(one(f"select count(*) from public.agent_log where user_id = '{PEOPLE[who][1]}'"))

    # -------------------------------------------------------------- X6
    def test_invoice_total_is_in_dollars(self) -> None:
        self.allow(self.used() + 100)
        cents = int(one(f"select sum(total_cents) from public.money_invoices where client_id = '{GR}'"))
        r = Asker(self.settings, FakeModel(DEFAULT_MODEL, QUERIES)).ask(self.tokens["dana"], Q_INVOICES)
        self.assertEqual(r.status, "answered", r.message)
        self.assertEqual(r.message, f"The answer is ${cents / 100:,.2f}.")
        self.assertNotIn(str(cents), r.message, "never the raw cents")
        self.assertEqual(r.rows, [{"total_cents": cents}], "How I got this: the rows as the query gave them")

    def test_the_answer_model_is_given_dollars(self) -> None:
        self.allow(self.used() + 100)
        seen: list[list[dict]] = []

        def hook(question: str, sql: str, rows: list[dict]) -> str:
            seen.append(rows)
            return "ok"
        Asker(self.settings, FakeModel(DEFAULT_MODEL, QUERIES, answer_hook=hook)).ask(self.tokens["dana"], Q_INVOICES)
        self.assertEqual(len(seen), 1)
        self.assertEqual(list(seen[0][0]), ["total"])
        self.assertTrue(re.fullmatch(r"\$[\d,]+\.\d\d", seen[0][0]["total"]), seen[0])

    # -------------------------------------------------------------- X5: the speed limit
    def test_eleventh_question_in_a_minute_is_refused(self) -> None:
        from hbs_ai.ask import MSG_TOO_FAST
        self.allow(self.used() + 100)
        model = FakeModel(DEFAULT_MODEL, QUERIES)
        asker = Asker(self.settings, model)
        before = self.rows_for("priya")
        results = [asker.ask(self.tokens["priya"], Q_OPEN) for _ in range(11)]
        self.assertEqual([r.status for r in results[:10]], ["answered"] * 10)
        self.assertEqual((results[10].status, results[10].message), ("not_asked", MSG_TOO_FAST))
        self.assertEqual(len([c for c in model.calls if c[0] == "write_query"]), 10, "no model call for the 11th")
        self.assertEqual(self.rows_for("priya") - before, 10, "the refused one isn't logged")
        r = asker.ask(self.tokens["dana"], Q_OPEN)
        self.assertEqual(r.status, "answered", "another person isn't held up")

    def test_suggest_presses_count_toward_the_limit(self) -> None:
        from hbs_ai.ask import MSG_TOO_FAST
        from hbs_ai.budget import Budget
        self.allow(self.used() + 100)
        budget = Budget(Api(self.settings), per_minute=3)
        model = FakeModel(DEFAULT_MODEL, QUERIES)
        asker = Asker(self.settings, model, budget=budget)
        suggester = Suggester(self.settings, model, budget=budget)
        self.assertEqual(asker.ask(self.tokens["priya"], Q_OPEN).status, "answered")
        self.assertEqual(suggester.suggest(self.tokens["priya"]).status, "suggested")
        self.assertEqual(asker.ask(self.tokens["priya"], Q_OPEN).status, "answered")
        r = suggester.suggest(self.tokens["priya"])
        self.assertEqual((r.status, r.message), ("not_asked", MSG_TOO_FAST))

    # -------------------------------------------------------------- X5: the cap holds
    def test_many_at_once_never_go_over_the_allowance(self) -> None:
        """18 questions at the same moment from 3 people, with room for 3: exactly 3 answered,
        the month ends exactly at the allowance, never over."""
        start = self.used()
        self.allow(start + 3)
        asker = Asker(self.settings, FakeModel(DEFAULT_MODEL, QUERIES))
        results: list = []
        lock = threading.Lock()
        gate = threading.Barrier(18)

        def go(who: str) -> None:
            gate.wait()
            r = asker.ask(self.tokens[who], Q_OPEN)
            with lock:
                results.append(r)
        threads = [threading.Thread(target=go, args=(who,)) for who in ("priya", "dana", "tom") for _ in range(6)]
        for t in threads:
            t.start()
        for t in threads:
            t.join(120)
        self.assertEqual(len(results), 18)
        answered = [r for r in results if r.status == "answered"]
        over = [r for r in results if r.status == "over_allowance"]
        self.assertEqual(len(answered), 3, [r.status for r in results])
        self.assertEqual(len(over), 15)
        self.assertTrue(all(r.message.startswith("Your shop has used this month's AI allowance.") for r in over))
        self.assertEqual(self.used(), start + 3, "exactly the allowance, never over")

    def test_a_question_that_wouldnt_fit_is_refused_before_the_model(self) -> None:
        start = self.used()
        self.allow(start + 1)
        model = FakeModel(DEFAULT_MODEL, QUERIES)
        r = Suggester(self.settings, model).suggest(self.tokens["priya"])  # a press costs 2 cents
        self.assertEqual(r.status, "over_allowance", r.message)
        self.assertEqual(model.calls, [], "the model is not called")
        self.assertEqual(self.used(), start, "nothing spent")
        r = Asker(self.settings, model).ask(self.tokens["priya"], Q_OPEN)  # a question costs 1
        self.assertEqual(r.status, "answered", "a question that fits still goes")
        self.assertEqual(self.used(), start + 1)


if __name__ == "__main__":
    unittest.main()
