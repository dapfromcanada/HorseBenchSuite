"""The query guard (modules/ai/SPEC.md "Tests": Query guard). No database, no network.

Every non-SELECT, multi-statement, table, unknown view, other schema and set/lock query is
refused before it runs, including tricks inside comments and strings; ordinary questions'
queries pass.

Run from the repo root:  python -m unittest discover -s modules/ai/service/tests -v
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from hbs_ai.guard import MAX_SQL, Refused, check  # noqa: E402

VIEWS = frozenset({
    "jobs_job_v1", "money_invoice_v1", "jobs_field_work_v1", "customers_customer_v1",
    "people_certification_v1", "foundation_user_v1", "inventory_job_parts_v1",
})

ALLOWED = [
    "select count(*) from jobs_job_v1 where status <> 'done'",
    "SELECT COUNT(*) FROM jobs_job_v1;",
    "select number, due_on from jobs_job_v1 order by due_on desc limit 10",
    "select j.number, c.name from jobs_job_v1 j join customers_customer_v1 c on c.id = j.customer_id",
    "select j.number from jobs_job_v1 j, customers_customer_v1 c where c.id = j.customer_id",
    "select j.number from jobs_job_v1 as j left outer join money_invoice_v1 as m on m.job_id = j.id",
    "with o as (select * from jobs_job_v1 where status = 'open') select count(*) from o",
    "with a as (select id from jobs_job_v1), b as (select id from a) select count(*) from b",
    "select extract(year from created_at) as y, count(*) from jobs_job_v1 group by 1 order by 1",
    "select date_trunc('month', issued_on)::date as m, sum(total_cents) from money_invoice_v1 group by 1",
    "select sum(total_cents) filter (where paid) as paid from money_invoice_v1",
    "select * from (select id, number from jobs_job_v1) s where s.number > 1000",
    "select count(*) from jobs_job_v1 where id in (select job_id from money_invoice_v1)",
    "select count(*) from jobs_job_v1 j where exists (select 1 from money_invoice_v1 m where m.job_id = j.id)",
    "select name from customers_customer_v1 where name ilike '%river%'",
    "select 'it''s; delete from users -- not code' as words from jobs_job_v1 limit 1",
    "select count(*) from people_certification_v1 where expires_on < current_date + interval '1 month'",
    "select coalesce(sum(total_cents), 0) / 100.0 as dollars from money_invoice_v1",
    "select row_number() over (partition by status order by number) as n from jobs_job_v1",
    "select string_agg(distinct status, ', ') from jobs_job_v1",
    "select j.* from jobs_job_v1 j where j.status = any(array['open', 'scheduled'])",
    "select count(*) from jobs_job_v1 where due_on between '2026-12-01' and '2026-12-31'",
    "select to_char(now(), 'YYYY-MM') as month",
    "select cast(number as text) from jobs_job_v1 limit 5",
    "select body from jobs_field_work_v1 where kind = 'note' order by at desc limit 20",
    "select count(*) from foundation_user_v1 where role = 'tech'",
]

REFUSED = {
    # not a SELECT
    "insert": "insert into jobs_job_v1 (number) values (1)",
    "update": "update jobs_job_v1 set status = 'done'",
    "delete": "delete from jobs_job_v1",
    "merge": "merge into jobs_job_v1 j using money_invoice_v1 m on true when matched then delete",
    "create": "create table x as select * from jobs_job_v1",
    "drop": "drop view jobs_job_v1",
    "alter": "alter table jobs set (fillfactor = 10)",
    "truncate": "truncate jobs",
    "grant": "grant all on jobs to anon",
    "copy": "copy jobs to '/tmp/x'",
    "do block": "do $$ begin perform 1; end $$",
    "call": "call some_procedure()",
    "explain": "explain select * from jobs_job_v1",
    "values alone": "values (1)",
    "table command": "table jobs_job_v1",
    "update inside a select": "select (update jobs set status = 'done' returning 1) from jobs_job_v1",
    "insert inside a CTE": "with x as (insert into jobs default values returning *) select 1",
    "set inside a select": "select 1 from jobs_job_v1 where status = 'x' and set role postgres",
    "lock inside a select": "select 1 from jobs_job_v1 where lock",
    "drop after union": "select 1 from jobs_job_v1 union drop table jobs",
    # more than one statement
    "two statements": "select 1; select 2",
    "select then delete": "select 1; delete from jobs",
    "trailing statement after semicolons": "select 1;;",
    # set / lock / transaction
    "set role": "set role service_role",
    "set local": "set local statement_timeout = 0",
    "reset": "reset role",
    "set_config role": "select set_config('role', 'service_role', true)",
    "set_config claims": "select set_config('request.jwt.claims', '{}', true)",
    "current_setting": "select current_setting('request.jwt.claims')",
    "lock": "lock table jobs",
    "for update": "select * from jobs_job_v1 for update",
    "for share": "select * from jobs_job_v1 for share",
    "begin": "begin; select 1",
    "select into": "select * into new_table from jobs_job_v1",
    "data-modifying CTE": "with d as (delete from jobs returning *) select * from d",
    "recursive CTE": "with recursive r as (select 1) select * from r",
    # tables and unknown views
    "a table": "select * from jobs",
    "users table": "select email from users",
    "a table in a JOIN": "select * from jobs_job_v1 j join job_notes n on n.job_id = j.id",
    "a table after a comma": "select * from jobs_job_v1 j, users u",
    "a table after a JOIN's ON then comma": "select * from jobs_job_v1 j join money_invoice_v1 m on m.job_id = j.id, users",
    "a table in a sub-query": "select (select count(*) from users) from jobs_job_v1",
    "a table in an IN sub-query": "select * from jobs_job_v1 where id in (select job_id from job_notes)",
    "a table in a CTE": "with x as (select * from users) select * from x",
    "a CTE named like a table, reading the table": "with users as (select * from users) select * from users",
    "an unknown view": "select * from money_job_invoice_v1",
    "an ai view": "select * from ai_question_v1",
    # other schemas
    "public.schema": "select * from public.jobs_job_v1",
    "auth schema": "select email from auth.users",
    "join other schema": "select * from jobs_job_v1 join auth.users on true",
    "directory schema": "select * from directory.logins",
    "pg_catalog": "select * from pg_catalog.pg_roles",
    "pg_ table bare": "select * from pg_user",
    "information_schema": "select * from information_schema.tables",
    "three-part name": "select jobs_job_v1.x.y from jobs_job_v1",
    "schema-qualified function": "select auth.uid()",
    "function in FROM": "select * from generate_series(1, 10)",
    "lateral": "select * from jobs_job_v1 j, lateral (select 1) x",
    "only": "select * from only jobs_job_v1",
    # functions that change or wait
    "pg_sleep": "select pg_sleep(10)",
    "pg_read_file": "select pg_read_file('/etc/passwd')",
    "nextval": "select nextval('x')",
    "dblink": "select dblink('host=x', 'select 1')",
    "query_to_xml": "select query_to_xml('select * from users', true, true, '')",
    "our own function": "select ai_hold_query(null, 'select 1')",
    "reg cast": "select 'users'::regclass",
    "reg cast in cast()": "select cast('users' as regclass)",
    "oid cast": "select 1::oid",
    # tricks inside comments and strings
    "line comment": "select * from jobs_job_v1 -- ; delete from jobs",
    "block comment": "select * from jobs_job_v1 /* ; delete from jobs */",
    "comment hiding a table": "select * from /* jobs_job_v1 */ users",
    "comment glued to operator": "select 1 +-- x\n from jobs_job_v1",
    "E string": "select E'\\x27; delete from jobs' from jobs_job_v1",
    "U& string": "select U&'\\0027' from jobs_job_v1",
    "dollar quote": "select $$ ; delete from jobs $$ from jobs_job_v1",
    "tagged dollar quote": "select $a$ x $a$",
    "double-quoted name": 'select * from "users"',
    "double-quoted view name": 'select * from "jobs_job_v1"',
    "unclosed string": "select 'abc from jobs_job_v1",
    "string closes then statement": "select 'a'; delete from jobs; select 'b'",
    "backslash": "select 1 \\g",
    "parameter": "select * from jobs_job_v1 where id = $1",
    "question mark": "select * from jobs_job_v1 where id = ?",
    "non-ascii letter": "select * from jobs_job_v1 where stаtus = 'x'",  # Cyrillic a
    "unbalanced close": "select 1) from jobs_job_v1 (",
    "unclosed paren": "select (1 from jobs_job_v1",
    "empty": "   ",
    "starts with a paren": "(select 1)",
    "too long": "select " + "1 + " * (MAX_SQL // 4) + "1",
    "from nothing": "select * from",
    "from a string": "select * from 'jobs_job_v1'",
}


class GuardAllows(unittest.TestCase):
    def test_ordinary_queries_pass(self) -> None:
        for sql in ALLOWED:
            with self.subTest(sql=sql):
                try:
                    out = check(sql, VIEWS)
                except Refused as r:
                    self.fail(f"refused ({r.reason}): {sql}")
                self.assertFalse(out.endswith(";"))
                self.assertEqual(out, out.strip())


class GuardRefuses(unittest.TestCase):
    def test_at_least_30_cases(self) -> None:
        self.assertGreaterEqual(len(REFUSED), 30)

    def test_each_is_refused_before_it_runs(self) -> None:
        for name, sql in REFUSED.items():
            with self.subTest(case=name):
                with self.assertRaises(Refused, msg=f"allowed: {sql!r}") as ctx:
                    check(sql, VIEWS)
                self.assertTrue(ctx.exception.reason)

    def test_view_list_is_the_catalog(self) -> None:
        """A view is allowed only when the catalog lists it."""
        sql = "select count(*) from jobs_job_v1"
        self.assertEqual(check(sql, VIEWS), sql)
        with self.assertRaises(Refused):
            check(sql, VIEWS - {"jobs_job_v1"})

    def test_not_text(self) -> None:
        with self.assertRaises(Refused):
            check(None, VIEWS)  # type: ignore[arg-type]


if __name__ == "__main__":
    unittest.main()
