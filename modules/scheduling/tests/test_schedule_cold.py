"""The schedule is quick on a database that has no table statistics yet (audit D8; 2026-12-25).

Right after a reset, a restore or a new shop's first load, Postgres knows nothing about its tables
until it gathers statistics by itself, about a minute later. The app's API adds LIMIT 1000 OFFSET 0
to every list read, and with no statistics that LIMIT made Postgres read the week's work orders
again for every job of the shop: 5.8 s on the seed, and "Loading..." on the Schedule.

Each check opens a transaction as the database's own admin, writes the tables out compactly (rows
that other tests added and rolled back leave the files bigger, and the file size alone changes
Postgres' plan), takes the statistics away (exactly
what a fresh reset looks like: tables at -1 rows, indexes at 0 rows and 1 page), becomes the
signed-in person, sends the read the way the API writes it, and rolls everything back. So the
answer doesn't depend on how long ago the reset was. Runs only against the local stack.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))

from local_stack import CannotRun, project_id  # noqa: E402

TOM = "d1000000-0000-4000-8000-000000000005"  # tech
PRIYA = "d1000000-0000-4000-8000-000000000002"  # office
LIMIT_MS = 1000

COLD = """
do $do$ declare t record; begin
  for t in select c.oid::regclass as tbl, x.relname as pk from pg_index i join pg_class c on c.oid = i.indrelid
             join pg_class x on x.oid = i.indexrelid
           where i.indisprimary and c.relkind = 'r' and c.relnamespace = 'public'::regnamespace loop
    execute format('cluster %s using %I', t.tbl, t.pk);
  end loop;
end $do$;
delete from pg_statistic s using pg_class c where c.oid = s.starelid and c.relnamespace = 'public'::regnamespace;
update pg_class set reltuples = -1, relpages = 0, relallvisible = 0
  where relnamespace = 'public'::regnamespace and relkind = 'r';
update pg_class set reltuples = 0, relpages = 1 where relnamespace = 'public'::regnamespace and relkind = 'i';
"""

# Past jobs, copied from one seeded assigned job (as in db/tests/schedule_speed_fresh.sql). Which plan
# Postgres picked went up and down with the shop's size: 50 and 800 more jobs took 8 and 7 s, 1,500 didn't.
MORE_JOBS = """
create temp table src on commit drop as
  select j.client_id, j.customer_id, j.site_id, j.job_type_id, a.user_id
  from public.jobs j join public.assignments a on a.job_id = j.id
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' order by j.number limit 1;
insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
  select s.client_id, 100000 + g, s.customer_id, s.site_id, s.job_type_id, 'Old job ' || g, 'done', date '2020-01-01' + (g %% 700), 60
  from src s cross join generate_series(1, %d) g;
insert into public.work_orders (client_id, job_id, number, title, status, work_on)
  select j.client_id, j.id, 1, 'Old work', 'done', j.done_on from public.jobs j where j.number > 100000
  on conflict (job_id, number) do nothing;
insert into public.assignments (client_id, job_id, user_id, work_on)
  select j.client_id, j.id, s.user_id, j.done_on from public.jobs j cross join src s where j.number > 100000
  on conflict (job_id) do nothing;
"""

WEEK_COLUMNS = (
    "work_order_id, job_id, job_number, number, title, status, work_on, start_time, job_status, job_type_name, "
    "customer_id, site_id, supervisor_id, supervisor_name, crew_ids, crew_names, warnings, checked_out, kind, "
    "planning_warnings, vendor_name, overlap_warnings"
)
WEEK = "status in ('open', 'scheduled', 'done') and work_on >= '{today}' and work_on <= '{end}'"


def psql(sql: str) -> list[str]:
    """Rows from the LOCAL database container, as the admin who may change pg_statistic."""
    docker = shutil.which("docker")
    if not docker:
        raise CannotRun("docker not found (the local Supabase stack runs in docker)")
    done = subprocess.run(
        [docker, "exec", "-i", f"supabase_db_{project_id()}", "psql", "-U", "supabase_admin", "-d", "postgres",
         "-qAt", "-v", "ON_ERROR_STOP=1"],
        input=sql, capture_output=True, text=True, encoding="utf-8", timeout=180)
    if done.returncode != 0:
        raise AssertionError(done.stderr.strip()[:600])
    return [line for line in done.stdout.splitlines() if line.strip()]


def cold_read(who: str, columns: str, where: str, tail: str = "", setup: str = "") -> tuple[float, int]:
    """(milliseconds, rows) of one read of scheduling_work_order_v1, as the API sends it."""
    today, end = psql("select d, d + 6 from (select (now() at time zone 'America/Toronto')::date) x(d);")[0].split("|")
    read = (
        f'with pgrst_source as (select {columns} from public.scheduling_work_order_v1 '
        f'where {where.format(today=today, end=end)} {tail} limit 1000 offset 0) '
        "select count(t) as n, coalesce(json_agg(t), '[]')::text as body from (select * from pgrst_source) t"
    )
    rows = psql(f"""
begin;
{setup}
{COLD}
create temp table took (ms numeric, n integer) on commit drop;
grant all on took to authenticated;
select set_config('request.jwt.claims', '{{"sub":"{who}","role":"authenticated"}}', true) is null;
set local role authenticated;
do $do$
declare t0 timestamptz := clock_timestamp(); r record;
begin
  execute $read${read}$read$ into r;
  insert into took values (extract(epoch from clock_timestamp() - t0) * 1000, r.n);
end $do$;
select 'took|' || ms || '|' || n from took;
rollback;
""")
    _, ms, n = next(r for r in rows if r.startswith("took|")).split("|")
    return float(ms), int(n)


class ScheduleWithNoStatistics(unittest.TestCase):
    def check(self, who: str, columns: str, where: str, tail: str = "", setup: str = "") -> int:
        ms, n = cold_read(who, columns, where, tail, setup)
        self.assertLess(ms, LIMIT_MS, f"{ms:.0f} ms, {n} rows")
        return n

    def test_toms_week(self) -> None:
        self.assertGreater(self.check(TOM, WEEK_COLUMNS, WEEK), 0, "the seed has work this week")

    def test_the_offices_week(self) -> None:
        self.assertGreater(self.check(PRIYA, WEEK_COLUMNS, WEEK), 0, "the seed has work this week")

    def test_an_empty_week(self) -> None:
        self.check(TOM, WEEK_COLUMNS, "status in ('open', 'scheduled', 'done') and work_on >= '2031-06-07' and work_on <= '2031-06-13'")

    def test_the_week_in_a_bigger_shop(self) -> None:
        for more in (50, 800, 1500):
            for name, who in (("Tom", TOM), ("the office", PRIYA)):
                with self.subTest(more_jobs=more, who=name):
                    self.check(who, WEEK_COLUMNS, WEEK, setup=MORE_JOBS % more)
    def test_the_tablets_list_of_work_to_take_out(self) -> None:  # modules/jobs/ui/Tablet.tsx
        self.check(TOM,
                   "work_order_id, job_id, job_number, number, title, work_on, customer_id, supervisor_id, crew_ids, status, checked_out",
                   f"status = 'scheduled' and checked_out = false and (supervisor_id = '{TOM}' or crew_ids @> '{{{{{TOM}}}}}')",
                   "order by work_on, job_number, number")

    def test_a_persons_open_work_orders(self) -> None:  # modules/people/ui/data.ts, Turn off
        self.check(PRIYA, "work_order_id, status, supervisor_id, crew_ids",
                   f"status not in ('done', 'cancelled') and (supervisor_id = '{TOM}' or crew_ids @> '{{{{{TOM}}}}}')")

    def test_one_jobs_people_and_warnings(self) -> None:  # modules/jobs/ui/data.ts, Job page
        self.check(PRIYA, "work_order_id, supervisor_id, supervisor_name, crew_ids, crew_names, warnings",
                   "job_id = (select job_id from public.scheduling_assignment_v1 order by work_on desc limit 1)")


if __name__ == "__main__":
    unittest.main()
