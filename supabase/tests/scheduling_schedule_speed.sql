-- Slice 5.9 (overseer, 2026-12-23): the Schedule screen loads one week, never every work order.
-- The whole history took 4-5 s (jobs_work_order_warnings_v1 per row), past Playwright's 5 s on a
-- busy machine. The screen's own select for one week, as Tom (a tech) and as Priya (office), must
-- run in under 1 s on the seed. Rolled back.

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

-- The screen's select (ScheduleList, work orders on) for the week from the shop's today; returns
-- how long it took, in milliseconds, and how many rows came back.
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
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom, a tech
select pg_temp.week_ms();  -- warm up: the first call pays for planning
select cmp_ok((select ms from pg_temp.week_ms()), '<', 1000::numeric, 'speed: Tom''s one-week schedule select runs in under 1 s');
select cmp_ok((select ms from pg_temp.week_full_ms()), '<', 1000::numeric, 'speed: Tom''s week with every column read, warnings too, runs in under 1 s');
select cmp_ok((select n from pg_temp.week_ms()), '>', 0, 'speed: and it has rows (the seed''s week)');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select cmp_ok((select ms from pg_temp.week_ms()), '<', 1000::numeric, 'speed: Priya''s one-week schedule select runs in under 1 s');
select cmp_ok((select ms from pg_temp.week_full_ms()), '<', 1000::numeric, 'speed: Priya''s week with every column read, warnings too, runs in under 1 s');
select pg_temp.sign_out();

select * from finish();
rollback;