"""The query guard: a bracketed FROM and cast(... as type) (outside audit 2026-12-24, finding D4).

The bug: after `FROM (` the guard took the bracket for a sub-query and never checked the first
name inside it, so `select * from (users u cross join ai_jobs j)` passed, and so did auth.users,
storage.objects, money_payments and ai_private.query_tickets. And `cast(x as <type>)` wasn't
checked against the type list (only `::type` was). Both are refused now; a bracket after FROM is
either a sub-query (it starts with SELECT, WITH or VALUES) or a bracketed join, whose first name
is checked like any other.

No database, no network.
Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hbs_ai.guard import Refused, check  # noqa: E402

VIEWS = frozenset({"jobs_job_v1", "money_invoice_v1", "customers_customer_v1", "ai_jobs"})

REFUSED = {
    "the audit's bracketed join": "select * from (users u cross join ai_jobs j)",
    "auth.users in a bracket": "select * from (auth.users u cross join jobs_job_v1 j)",
    "storage.objects in a bracket": "select * from (storage.objects o cross join jobs_job_v1 j)",
    "money_payments in a bracket": "select * from (money_payments p cross join jobs_job_v1 j)",
    "ai_private.query_tickets in a bracket": "select * from (ai_private.query_tickets q cross join jobs_job_v1 j)",
    "audit_log in a bracket": "select * from (audit_log a cross join jobs_job_v1 c)",
    "a table alone in a bracket": "select * from (users)",
    "a view then a table in a bracket": "select * from (jobs_job_v1 j cross join users u)",
    "two brackets deep": "select * from ((users u cross join jobs_job_v1 j))",
    "a bracket after a comma": "select * from jobs_job_v1 j, (users u cross join money_invoice_v1 m)",
    "a bracket after JOIN": "select * from jobs_job_v1 j join (users u cross join money_invoice_v1 m) on true",
    "a bracket after a sub-query's FROM": "select * from (select * from (users u cross join jobs_job_v1 j)) s",
    "an empty bracket": "select * from ()",
    "cast to a table's row type": "select cast(j as users) from jobs_job_v1 j",
    "cast to oid": "select cast(1 as oid)",
    "cast to a schema type": "select cast(1 as auth.users)",
    "cast to a type with a size": "select cast(number as varchar(5)) from jobs_job_v1",
    "cast with no type": "select cast(1 as) from jobs_job_v1",
}

ALLOWED = [
    "select * from (jobs_job_v1 j cross join customers_customer_v1 c)",
    "select * from (jobs_job_v1 j join money_invoice_v1 m on m.job_id = j.id) left join customers_customer_v1 c on c.id = j.customer_id",
    "select * from ((jobs_job_v1 j cross join customers_customer_v1 c))",
    "select * from (select id from jobs_job_v1) s",
    "select * from (values (1), (2)) v",
    "select cast(number as text) from jobs_job_v1 limit 5",
    "select cast(total_cents as numeric) / 100 from money_invoice_v1",
    "select cast(created_at as date) from jobs_job_v1",
    "select cast(cast(number as text) as integer) from jobs_job_v1",
]


class BracketsAndCasts(unittest.TestCase):
    def test_refused(self) -> None:
        for name, sql in REFUSED.items():
            with self.subTest(case=name):
                with self.assertRaises(Refused, msg=f"allowed: {sql!r}") as ctx:
                    check(sql, VIEWS)
                self.assertTrue(ctx.exception.reason)

    def test_views_in_brackets_and_plain_casts_still_pass(self) -> None:
        for sql in ALLOWED:
            with self.subTest(sql=sql):
                try:
                    check(sql, VIEWS)
                except Refused as r:
                    self.fail(f"refused ({r.reason}): {sql}")


if __name__ == "__main__":
    unittest.main()
