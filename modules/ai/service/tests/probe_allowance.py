"""Probe, not a unit test: can many questions at once take a shop past its allowance?
(overseer 2026-12-24: test_many_at_once_never_go_over_the_allowance failed once under load.)

Runs that test's scenario (room for 3 cents, everyone asks at the same moment) many times:
  plain    as the test does: 18 questions from 3 people
  jitter   30 questions, a random 0-300 ms pause before every database call (the check, the
           allowance read, the held query, the log row), to widen every gap between check and charge
  failing  18 questions, 1 in 6 allowance reads fails, as an overloaded API might
Each round prints answered, over, any other status or message, and how far the month went past
the allowance (must always be 0).

Needs the local stack, migrated and seeded, with the test passwords (see test_ask.py).
Run from the repo root:  python modules/ai/service/tests/probe_allowance.py [rounds]
"""

from __future__ import annotations

import collections
import random
import sys
import threading
import time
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
from hbs_ai.supabase import Api, ApiError  # noqa: E402
from local_stack import api_url_and_keys, local_sql, test_password  # noqa: E402

GR, PEOPLE, one = base.GR, base.PEOPLE, base.one
MONTH = f"date_trunc('month', public.foundation_client_today('{GR}'))::date"


def used() -> int:
    return int(one(f"select coalesce(sum(cost_cents), 0) from public.agent_log "
                   f"where client_id = '{GR}' and month = {MONTH}"))


class SlowApi(Api):
    """The real API, with a random pause before every call and, if asked, failing allowance reads."""

    def __init__(self, settings, pause: float = 0.0, fail_usage: float = 0.0) -> None:
        super().__init__(settings)
        self.pause, self.fail_usage = pause, fail_usage

    def _wait(self) -> None:
        if self.pause:
            time.sleep(random.uniform(0, self.pause))

    def rpc_as_person(self, token, fn, *a, **k):
        self._wait()
        if fn == "ai_my_usage" and random.random() < self.fail_usage:
            raise ApiError(503, "", "the API is overloaded (probe)")
        return super().rpc_as_person(token, fn, *a, **k)

    def rpc_as_service(self, fn, *a, **k):
        self._wait()
        return super().rpc_as_service(fn, *a, **k)

    def select_as_service(self, path, *a, **k):
        self._wait()
        return super().select_as_service(path, *a, **k)


def one_round(settings, tokens, n: int, pause: float, fail_usage: float):
    start = used()
    local_sql(f"update public.ai_settings set monthly_allowance_cents = {start + 3} where client_id = '{GR}'")
    asker = Asker(settings, FakeModel(DEFAULT_MODEL, base.QUERIES))
    asker.api = SlowApi(settings, pause=pause, fail_usage=fail_usage)
    asker.budget.api = asker.api
    people = ["priya", "dana", "tom"]
    results: list = []
    lock = threading.Lock()
    gate = threading.Barrier(n)

    def go(who: str) -> None:
        gate.wait()
        try:
            r = asker.ask(tokens[who], base.Q_OPEN)
        except Exception as e:  # noqa: BLE001  (what a thread would die of)
            r = type("Escaped", (), {"status": f"escaped {type(e).__name__}", "message": str(e)})()
        with lock:
            results.append(r)
    threads = [threading.Thread(target=go, args=(people[i % 3],)) for i in range(n)]
    for t in threads:
        t.start()
    for t in threads:
        t.join(180)
    statuses = collections.Counter(r.status for r in results)
    odd = collections.Counter(r.message[:60] for r in results
                              if r.status != "answered" and not r.message.startswith("Your shop has used"))
    return len(results), statuses, odd, used() - (start + 3)


def main() -> None:
    rounds = int(sys.argv[1]) if len(sys.argv) > 1 else 10
    api_url, anon, service = api_url_and_keys()
    settings = Settings(supabase_url=api_url, anon_key=anon, service_key=service, model=DEFAULT_MODEL,
                        api_key="made-up-test-key-probe-0000000000000000")
    restore = int(one(f"select monthly_allowance_cents from public.ai_settings where client_id = '{GR}'"))
    tokens = {who: base.sign_in(api_url, anon, email, test_password()) for who, (email, _) in PEOPLE.items()}
    worst = 0
    try:
        for mode, n, pause, fail in (("plain", 18, 0.0, 0.0), ("jitter", 30, 0.3, 0.0), ("failing", 18, 0.0, 1 / 6)):
            for i in range(rounds):
                got, statuses, odd, past = one_round(settings, tokens, n, pause, fail)
                worst = max(worst, past)
                print(f"{mode:8} {i + 1:2}: results {got}/{n}, {dict(statuses)}, past the allowance by {past}"
                      + (f"; other messages {dict(odd)}" if odd else ""), flush=True)
    finally:
        local_sql(f"update public.ai_settings set monthly_allowance_cents = {restore} where client_id = '{GR}'")
    print(f"WORST: past the allowance by {worst} cent(s)")


if __name__ == "__main__":
    main()
