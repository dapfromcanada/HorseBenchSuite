"""When the allowance can't be read, a question ends cleanly and what it spent is still counted
(overseer 2026-12-24: test_many_at_once_never_go_over_the_allowance failed once under load).

Measured with probe_allowance.py (60 rounds, 1,140 questions, with random pauses before every
database call): the month never went past the allowance. But when the allowance read right before
a model call failed (an overloaded API), the error escaped `ask`: that thread died, the test got
17 results, not 18. Worse, when it failed right before the answer step, the query-writing model
call had already been made and paid for, and no log row was written: with the real model that
spend would never count against the allowance.

Now: a failed allowance read stops the call, the question ends as "error" (the service's own
"not working" words), and its log row carries the tokens already used, so the cost counts.
Suggest techs ends the same way.

Needs the local stack, migrated and seeded, with the test passwords (see test_ask.py).
Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import secrets
import sys
import unittest
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(SERVICE))
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import test_ask as base  # noqa: E402  (helpers only)
from hbs_ai.ask import MSG_BROKEN, Asker  # noqa: E402
from hbs_ai.budget import Budget  # noqa: E402
from hbs_ai.models import FakeModel  # noqa: E402
from hbs_ai.settings import DEFAULT_MODEL, Settings  # noqa: E402
from hbs_ai.suggest import Suggester  # noqa: E402
from hbs_ai.supabase import Api, ApiError  # noqa: E402
from local_stack import api_url_and_keys, local_sql, test_password  # noqa: E402

GR, PEOPLE, one = base.GR, base.PEOPLE, base.one
Q_OPEN, QUERIES = base.Q_OPEN, base.QUERIES
MONTH = f"date_trunc('month', public.foundation_client_today('{GR}'))::date"


class UsageReadFails(Api):
    """The real API, except that the allowance reads numbered in `fail_on` (1 = the first) fail
    the way an overloaded API does."""

    def __init__(self, settings: Settings, fail_on: set[int]) -> None:
        super().__init__(settings)
        self.fail_on = fail_on
        self.reads = 0

    def rpc_as_person(self, token, name, *a, **k):
        if name == "ai_my_usage":
            self.reads += 1
            if self.reads in self.fail_on:
                raise ApiError(503, "", "the API is overloaded (test)")
        return super().rpc_as_person(token, name, *a, **k)


class AllowanceUnreadable(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        try:
            api_url, anon, service = api_url_and_keys()
            base.sign_in(api_url, anon, PEOPLE["priya"][0], test_password())
        except Exception as e:  # noqa: BLE001
            raise unittest.SkipTest(f"needs the local stack with the test passwords: {e}")
        cls.settings = Settings(supabase_url=api_url, anon_key=anon, service_key=service,
                                model=DEFAULT_MODEL, api_key="made-up-test-key-" + secrets.token_hex(20))
        cls.restore = int(one(f"select monthly_allowance_cents from public.ai_settings where client_id = '{GR}'"))
        cls.tokens = {who: base.sign_in(api_url, anon, email, test_password())
                      for who, (email, _) in PEOPLE.items()}

    @classmethod
    def tearDownClass(cls) -> None:
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {cls.restore} where client_id = '{GR}'")

    def setUp(self) -> None:
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {self.used() + 100} where client_id = '{GR}'")

    def used(self) -> int:
        return int(one(f"select coalesce(sum(cost_cents), 0) from public.agent_log "
                       f"where client_id = '{GR}' and month = {MONTH}"))

    def newest(self) -> tuple[str, int, int]:
        row = local_sql(f"""select status, cost_cents, input_tokens from public.agent_log
                                 where user_id = '{PEOPLE['priya'][1]}' order by created_at desc limit 1""")[0]
        return row[0], int(row[1]), int(row[2])

    def asker(self, fail_on: set[int]) -> Asker:
        return Asker(self.settings, FakeModel(DEFAULT_MODEL, QUERIES),
                     budget=Budget(UsageReadFails(self.settings, fail_on)))

    def test_fails_before_the_answer_step_the_query_call_still_counts(self) -> None:
        start = self.used()
        r = self.asker({2}).ask(self.tokens["priya"], Q_OPEN)  # read 2: right before the answer
        self.assertEqual((r.status, r.message), ("error", MSG_BROKEN))
        self.assertEqual(self.newest(), ("error", 1, 1000), "the query-writing call is logged and paid for")
        self.assertEqual(self.used(), start + 1)

    def test_fails_before_the_first_call_nothing_is_spent(self) -> None:
        start = self.used()
        r = self.asker({1}).ask(self.tokens["priya"], Q_OPEN)
        self.assertEqual((r.status, r.message), ("error", MSG_BROKEN))
        self.assertEqual(self.newest(), ("error", 0, 0), "logged, no model call, nothing spent")
        self.assertEqual(self.used(), start)

    def test_a_suggest_press_ends_cleanly(self) -> None:
        start = self.used()
        r = Suggester(self.settings, FakeModel(DEFAULT_MODEL, QUERIES),
                      budget=Budget(UsageReadFails(self.settings, {1}))).suggest(self.tokens["priya"])
        self.assertEqual((r.status, r.message), ("error", MSG_BROKEN))
        self.assertEqual(self.used(), start, "no model call, nothing spent")


if __name__ == "__main__":
    unittest.main()
