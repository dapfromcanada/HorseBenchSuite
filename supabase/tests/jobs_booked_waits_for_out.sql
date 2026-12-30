-- Explore #16 follow-up (overseer 2026-12-30, after run 75; SPEC #16 "Clarified 2026-12-30"): one
-- waits-for warning per waited-for work order. Once this work order is out or done, only the
-- existing "isn't done yet" warning shows, never the booking one too.
-- Seed job 1347 (Grand River): work order 2 waits for work order 1. Work order 1 is booked
-- March 10, 2027, 9:00 for 3 hours; work order 2 the same day at 10:00, so it is booked too early.
-- Work order 2 is marked out at the table (the check-out functions' own tests cover them; here only
-- the warnings matter). Everything is rolled back.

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

create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;

create temp table t_wo as
  select w.number, w.id, w.title, w.job_id
  from public.work_orders w
  join public.jobs j on j.id = w.job_id
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347 and w.number in (1, 2);
grant select on t_wo to public;
create function pg_temp.wo(n int) returns uuid language sql as $$ select id from t_wo where number = n $$;
create function pg_temp.title(n int) returns text language sql as $$ select title from t_wo where number = n $$;

create function pg_temp.book(n int, d date, t time, mins int) returns void language sql as $$
  select public.jobs_save_work_order(pg_temp.wo(n), null, pg_temp.title(n), d, t, mins, null, null)
$$;
-- Work order 2's warnings that speak of work order 1, in order.
create function pg_temp.about_wo1() returns text[] language sql as $$
  select coalesce(array_agg(x.message order by x.position), '{}')
  from public.jobs_work_order_warnings_v1 x
  where x.work_order_id = pg_temp.wo(2) and x.message like 'Waits for WO 1 %'
$$;
create function pg_temp.not_done() returns text language sql as $$
  select format('Waits for WO 1 %s, which isn''t done yet.', pg_temp.title(1)) $$;
create function pg_temp.ends_noon() returns text language sql as $$
  select format('Waits for WO 1 %s, which is booked until 12:00 PM on Mar 10, 2027.', pg_temp.title(1)) $$;

select is((select count(*)::int from t_wo), 2, 'seed: job 1347 has work orders 1 and 2');

select pg_temp.sign_in(pg_temp.priya());
select pg_temp.book(1, '2027-03-10', '09:00', 180);
select pg_temp.book(2, '2027-03-10', '10:00', 60);
select is(pg_temp.about_wo1(), array[pg_temp.ends_noon()], 'not out yet: only the booking warning');
select pg_temp.sign_out();

-- The tablet packet is made as the work order goes out: only "isn't done yet".
select is((select array_agg(m) from unnest(public.jobs_planning_warnings_for(pg_temp.wo(2), true)) m where m like 'Waits for WO 1 %'),
          array[pg_temp.not_done()], 'the packet (going out): one waits-for warning, the "isn''t done yet" one');

-- Work order 2 out.
insert into public.job_checkouts (client_id, job_id, work_order_id, user_id, device_id, work_on, packet)
  select 'd1000000-0000-4000-8000-000000000000', job_id, id, pg_temp.marcus(), 'tablet-16', '2027-03-10', '{}'
  from t_wo where number = 2;
select is((select count(*)::int from public.job_checkouts where work_order_id = pg_temp.wo(2) and state = 'out'), 1,
          'work order 2 is out');

select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.about_wo1(), array[pg_temp.not_done()], 'out: exactly one waits-for warning, the "isn''t done yet" one');
select is((select count(*)::int from unnest((select s.planning_warnings from public.scheduling_work_order_v1 s where s.work_order_id = pg_temp.wo(2))) m
           where m like 'Waits for WO 1 %'), 1, 'the schedule''s planning warnings: one for work order 1');
select is((select array_agg(m) from unnest(public.jobs_planning_warnings_for(pg_temp.wo(2), false)) m where m like 'Waits for WO 1 %'),
          array[pg_temp.not_done()], 'jobs_planning_warnings_for while out: the "isn''t done yet" one only');
select pg_temp.sign_out();

-- Work order 2 done (set at the table): still only "isn't done yet".
update public.job_checkouts set state = 'checked_in' where work_order_id = pg_temp.wo(2) and state = 'out';
update public.work_orders set status = 'done' where id = pg_temp.wo(2);
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.about_wo1(), array[pg_temp.not_done()], 'done: exactly one waits-for warning, the "isn''t done yet" one');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'jobs'), '0.10.11',
          'version: jobs 0.10.11 (one waits-for warning each, explore #16 follow-up)');

select * from finish();
rollback;
