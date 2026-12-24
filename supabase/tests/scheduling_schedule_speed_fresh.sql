-- Overseer, 2026-12-23 (full run 57, menu-prices.spec.ts): Tom's "My schedule" stayed on
-- "Loading…" past 5 s. The week's select took 220 ms on the fresh seed and 7 ms once the tables had
-- planner statistics (ANALYZE). Without them the planner read scheduling_assignment_v1 inside jobs'
-- work_order_v1 by walking every job of the business for every work order (352 x 360 = 126,720
-- lookups on the seed), so the time grew with work orders times jobs. A new shop, and every test
-- run right after a reset, has no statistics yet.
-- This test asks for one week as Tom and as Priya on the seed (under 100 ms), then adds 1,500 past
-- jobs, each with work order 1 and an assignment, and asks again (under 300 ms). Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.week_ms(out ms numeric, out n integer) language plpgsql as $$
declare
  t0 timestamptz := clock_timestamp();
  d date := public.foundation_client_today();
begin
  select count(*) into n from (
    select work_order_id, job_id, job_number, number, title, status, work_on, start_time, job_status, job_type_name,
           customer_id, site_id, supervisor_id, supervisor_name, crew_ids, crew_names, warnings, checked_out, kind,
           planning_warnings, vendor_name, overlap_warnings
    from public.scheduling_work_order_v1
    where status in ('open', 'scheduled', 'done') and work_on >= d and work_on <= d + 6) w;
  ms := extract(epoch from clock_timestamp() - t0) * 1000;
end $$;
grant execute on function pg_temp.week_ms() to public;

-- The same select with every column really read (2026-12-24, audit D8): count(*) alone lets the
-- planner drop the columns nobody reads, and the warnings are the costly ones.
create function pg_temp.week_full_ms(out ms numeric, out n integer, out chars bigint) language plpgsql as $$
declare
  t0 timestamptz := clock_timestamp();
  d date := public.foundation_client_today();
begin
  select count(*), sum(length(to_jsonb(w)::text)) into n, chars from (
    select work_order_id, job_id, job_number, number, title, status, work_on, start_time, job_status, job_type_name,
           customer_id, site_id, supervisor_id, supervisor_name, crew_ids, crew_names, warnings, checked_out, kind,
           planning_warnings, vendor_name, overlap_warnings
    from public.scheduling_work_order_v1
    where status in ('open', 'scheduled', 'done') and work_on >= d and work_on <= d + 6) w;
  ms := extract(epoch from clock_timestamp() - t0) * 1000;
end $$;
grant execute on function pg_temp.week_full_ms() to public;
-- The seed as it is, right after a reset (no statistics yet): 220 ms before the fix, about 10 after.
select diag('fresh: jobs last analyzed ' || coalesce(greatest(last_analyze, last_autoanalyze)::text, 'never'))
from pg_stat_user_tables where relid = 'public.jobs'::regclass;
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom, a tech
select pg_temp.week_ms();  -- warm up: the first call pays for planning
select cmp_ok((select ms from pg_temp.week_ms()), '<', 100::numeric,
  'fresh: Tom''s one-week schedule on the seed runs in under 100 ms');
select cmp_ok((select ms from pg_temp.week_full_ms()), '<', 500::numeric,
  'fresh: Tom''s week with every column read, warnings too, runs in under 500 ms');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select pg_temp.week_ms();
select cmp_ok((select ms from pg_temp.week_ms()), '<', 100::numeric,
  'fresh: Priya''s one-week schedule on the seed runs in under 100 ms');
select cmp_ok((select ms from pg_temp.week_full_ms()), '<', 500::numeric,
  'fresh: Priya''s week with every column read, warnings too, runs in under 500 ms');
select pg_temp.sign_out();

-- 1,500 past jobs in Grand River, copied from one seeded assigned job (same customer, site, type,
-- person), done years ago.
create temp table src on commit drop as
  select j.client_id, j.customer_id, j.site_id, j.job_type_id, a.user_id
  from public.jobs j join public.assignments a on a.job_id = j.id
  where j.client_id = (select client_id from public.users where id = 'd1000000-0000-4000-8000-000000000005')
  order by j.number limit 1;

insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
  select s.client_id, 100000 + g, s.customer_id, s.site_id, s.job_type_id, 'Old job ' || g, 'done',
         date '2020-01-01' + (g % 700), 60
  from src s cross join generate_series(1, 1500) g;

insert into public.work_orders (client_id, job_id, number, title, status, work_on)
  select j.client_id, j.id, 1, 'Old work', 'done', j.done_on
  from public.jobs j where j.number > 100000
  on conflict (job_id, number) do nothing;

insert into public.assignments (client_id, job_id, user_id, work_on)
  select j.client_id, j.id, s.user_id, j.done_on
  from public.jobs j cross join src s where j.number > 100000
  on conflict (job_id) do nothing;

select cmp_ok((select count(*) from public.jobs where number > 100000)::int, '=', 1500, 'fresh: 1,500 past jobs added');

-- The statistics the planner has (the test role can't remove them; right after a reset there are
-- none, and the 1,500 new rows are in no statistics either way).
select diag('fresh: jobs last analyzed ' || coalesce(greatest(last_analyze, last_autoanalyze)::text, 'never'))
from pg_stat_user_tables where relid = 'public.jobs'::regclass;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom, a tech
select pg_temp.week_ms();  -- warm up: the first call pays for planning
select cmp_ok((select ms from pg_temp.week_ms()), '<', 300::numeric,
  'fresh: Tom''s one-week schedule stays under 300 ms with 1,500 more jobs and no statistics');
select cmp_ok((select ms from pg_temp.week_full_ms()), '<', 1000::numeric,
  'fresh: and with every column read, warnings too, under 1 s');
select cmp_ok((select n from pg_temp.week_ms()), '>', 0, 'fresh: and it has the seed''s week');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select pg_temp.week_ms();
select cmp_ok((select ms from pg_temp.week_ms()), '<', 300::numeric,
  'fresh: Priya''s one-week schedule stays under 300 ms with 1,500 more jobs and no statistics');
select pg_temp.sign_out();

select * from finish();
rollback;
