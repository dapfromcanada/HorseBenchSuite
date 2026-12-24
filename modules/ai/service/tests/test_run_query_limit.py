"""The 5-second limit holds when ai_run_query is called in plain SQL, not only through the API
(outside audit 2026-12-24, finding D4).

The finding: through the API the limit held (5.0 s; test_ask's "too big" question checks it),
because the API starts the function's statement_timeout with the request. In plain SQL the same
query ran on (past the audit's own 40-second stop): a function's `set statement_timeout` changes the
setting but doesn't start a timer for a statement already running. ai_run_query now also sets
transaction_timeout = 6s, which Postgres 17 starts as the function begins: through the API the
5-second limit still answers first; in plain SQL the query stops by 6 s (the connection is ended,
so nothing else runs on it).

Here: as Tom, read-only, a held 4-way join of every job, with a 20-second safety stop of our own.
Needs the local stack, migrated and seeded.
Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import sys
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / "tools"))

from local_stack import CannotRun, local_sql  # noqa: E402

TOM = "d1000000-0000-4000-8000-000000000005"
SLOW = "select count(*) from jobs_job_v1 a, jobs_job_v1 b, jobs_job_v1 c, jobs_job_v1 d"
SAFETY_SECONDS = 20

PLAIN_SQL = f"""
set statement_timeout = '{SAFETY_SECONDS}s';
begin;
set local role service_role;
select public.ai_hold_query('{TOM}', '{SLOW}') as t \\gset
reset role;
select set_config('request.jwt.claims', '{{"sub":"{TOM}","role":"authenticated"}}', true);
set local role authenticated;
set transaction read only;
select public.ai_run_query(:'t');
rollback;
"""


class FiveSecondsInPlainSql(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        try:
            local_sql("select 1")
        except CannotRun as e:
            raise unittest.SkipTest(f"needs the local stack: {e}")

    def test_the_settings_are_on_the_function(self) -> None:
        config = local_sql("select array_to_string(proconfig, ',') from pg_proc "
                           "where oid = 'public.ai_run_query(uuid)'::regprocedure")[0][0]
        self.assertIn("statement_timeout=5s", config)
        self.assertIn("transaction_timeout=6s", config)

    def test_a_slow_query_stops_by_six_seconds(self) -> None:
        started = time.monotonic()
        with self.assertRaises(CannotRun, msg="the slow query finished: it should have been stopped") as ctx:
            local_sql(PLAIN_SQL)
        took = time.monotonic() - started
        self.assertIn("timeout", str(ctx.exception))
        self.assertLess(took, 9, f"ran {took:.1f} s (our safety stop is {SAFETY_SECONDS} s): "
                                 "the function's own limit didn't stop it")
        self.assertGreater(took, 4, f"stopped after {took:.1f} s: too soon for a 5-6 second limit")


if __name__ == "__main__":
    unittest.main()
