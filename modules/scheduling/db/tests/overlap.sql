-- Slice 5.9 (Derek approved 2026-12-23; SPEC "Slice 5.9", oversight/SPEC_DRAFT_5_9_names_and_overlap.md):
-- the overlap warning. Same person, same day, start and expected time on both, and the times
-- overlap: "Sofia Reyes is also on Job 1347 · WO 2 from 9:00 AM to 11:00 AM.", on both work orders. Back-to-back
-- isn't an overlap; no start or no expected time, nothing to compare; done or cancelled work
-- orders don't count. Warns, never blocks: every save goes through. Work order 1's times are its
-- job's assignment's. Own business only. Dates are the shop's own, 20 days out (clear of the
-- seed). Rolled back.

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

create temp table shop_day as
  select (now() at time zone time_zone)::date + 20 as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.day() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.sofia()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000004'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.num(k text) returns integer language sql as $$ select number from public.jobs where id = pg_temp.v(k) $$;
create function pg_temp.warns(k text) returns text[] language sql as $$
  select public.scheduling_work_order_overlaps(pg_temp.v(k)) $$;
-- Save work order k's day, start and expected time (null = none), as the Work order form does.
create function pg_temp.times(k text, title text, starts time, minutes integer, day date default null) returns void language plpgsql as $$
begin
  perform public.jobs_save_work_order(pg_temp.v(k), (select job_id from public.work_orders where id = pg_temp.v(k)), title,
                                      coalesce(day, pg_temp.day()), starts, minutes, null, '{}');
end $$;

-- Three jobs: X, Y and Z, each with work order 1; X and Y also get a work order 2.
create function pg_temp.new_job(k text) returns void language plpgsql as $$
begin
  with j as (
    insert into public.jobs (customer_id, site_id, job_type_id, description)
    select c.id, s.id, ty.id, 'Overlap test ' || k from public.customers c
    join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
    join public.job_types ty on ty.client_id = c.client_id and ty.name = 'Inspection'
    where c.name = 'Brant Valley Pumps' returning id)
  insert into t select k, j.id from j;
end $$;
select pg_temp.sign_in(pg_temp.priya());
select pg_temp.new_job('job_1');
select pg_temp.new_job('job_2');
select pg_temp.new_job('job_3');
select pg_temp.sign_out();
select is((select count(*) from t), 3::bigint, 'setup: three jobs');
select pg_temp.sign_in(pg_temp.priya());
insert into t select 'x2', public.jobs_save_work_order(null, pg_temp.v('job_1'), 'Rig and move', pg_temp.day(), '09:00', 120, null, '{}');
insert into t select 'y2', public.jobs_save_work_order(null, pg_temp.v('job_2'), 'Set and level', pg_temp.day(), '10:00', 60, null, '{}');
insert into t select 'z1', w.id from public.work_orders w where w.job_id = pg_temp.v('job_3') and w.number = 1;

-- ---------------------------------------------------------------- warns, never blocks

select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('x2'), pg_temp.sofia()),
                'save: Sofia supervises X-2, 9:00 for 2 hours');
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('y2'), pg_temp.sofia()),
                'save: Sofia also supervises Y-2, 10:00 for 1 hour; saved, not refused');
select is((select array_agg(p.work_order_id order by p.work_order_id) from public.scheduling_work_order_people_v1 p
           where p.user_id = pg_temp.sofia() and p.work_order_id in (pg_temp.v('x2'), pg_temp.v('y2'))),
          (select array_agg(id order by id) from t where k in ('x2', 'y2')), 'save: both are saved');

-- ---------------------------------------------------------------- on both work orders, the other's number and times

select is(pg_temp.warns('x2'), array[format('Sofia Duarte is also on Job %s · WO 2 from 10:00 AM to 11:00 AM.', pg_temp.num('job_2'))],
          'overlap: X-2 names Y-2 and its times');
select is(pg_temp.warns('y2'), array[format('Sofia Duarte is also on Job %s · WO 2 from 9:00 AM to 11:00 AM.', pg_temp.num('job_1'))],
          'overlap: Y-2 names X-2 and its times');

-- The view carries it, apart from jobs' other planning warnings (never twice).
select is((select overlap_warnings from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('x2')),
          pg_temp.warns('x2'), 'view: overlap_warnings on the schedule''s row');
select is((select planning_warnings from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('x2')),
          '{}'::text[], 'view: not in planning_warnings');
select is((select warnings from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('x2')),
          '{}'::text[], 'view: not among the certification warnings');

-- ---------------------------------------------------------------- back-to-back, no times, another day

select pg_temp.times('y2', 'Set and level', '11:00', 60);
select is(pg_temp.warns('x2'), '{}'::text[], 'back-to-back: 9:00-11:00 and 11:00-12:00 don''t overlap (X-2)');
select is(pg_temp.warns('y2'), '{}'::text[], 'back-to-back: and none on Y-2 either');

select pg_temp.times('y2', 'Set and level', '10:59', 60);
select is(pg_temp.warns('x2'), array[format('Sofia Duarte is also on Job %s · WO 2 from 10:59 AM to 11:59 AM.', pg_temp.num('job_2'))],
          'one minute in: an overlap');

select pg_temp.times('y2', 'Set and level', '10:00', null);
select is(pg_temp.warns('x2'), '{}'::text[], 'no expected time on one: nothing to compare (X-2)');
select is(pg_temp.warns('y2'), '{}'::text[], 'no expected time on one: nothing to compare (Y-2)');

select pg_temp.times('y2', 'Set and level', null, 60);
select is(pg_temp.warns('x2'), '{}'::text[], 'no start time on one: nothing to compare');

select pg_temp.times('y2', 'Set and level', '10:00', 60, pg_temp.day() + 1);
select is(pg_temp.warns('x2'), '{}'::text[], 'another day: no overlap');

select pg_temp.times('y2', 'Set and level', '08:00', 300);
select is(pg_temp.warns('x2'), array[format('Sofia Duarte is also on Job %s · WO 2 from 8:00 AM to 1:00 PM.', pg_temp.num('job_2'))],
          'one inside the other: an overlap, afternoon times as 1:00 PM');

-- ---------------------------------------------------------------- crew too, and work order 1's times from its assignment

select lives_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('x2'), pg_temp.marcus()), 'crew: Marcus on X-2');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, %L, %L)', pg_temp.v('job_3'), pg_temp.marcus(),
                       pg_temp.day(), '10:30', 30),
                'work order 1: job Z assigned to Marcus 10:30 for 30 minutes; saved');
select is(pg_temp.warns('x2'),
          array[format('Marcus Bell is also on Job %s · WO 1 from 10:30 AM to 11:00 AM.', pg_temp.num('job_3')),
                format('Sofia Duarte is also on Job %s · WO 2 from 8:00 AM to 1:00 PM.', pg_temp.num('job_2'))],
          'two people: one sentence each, by name');
select is(pg_temp.warns('z1'), array[format('Marcus Bell is also on Job %s · WO 2 from 9:00 AM to 11:00 AM.', pg_temp.num('job_1'))],
          'work order 1: its times are the assignment''s');

-- ---------------------------------------------------------------- done or cancelled don't count

select lives_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.v('y2')), 'done: Y-2 marked done');
select is(pg_temp.warns('x2'), array[format('Marcus Bell is also on Job %s · WO 1 from 10:30 AM to 11:00 AM.', pg_temp.num('job_3'))],
          'done: Y-2 no longer counts');
select is(pg_temp.warns('y2'), '{}'::text[], 'done: a done work order has nothing to warn about');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- who sees it

select pg_temp.sign_in(pg_temp.marcus());
select is((select overlap_warnings from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('z1')),
          array[format('Marcus Bell is also on Job %s · WO 2 from 9:00 AM to 11:00 AM.', pg_temp.num('job_1'))],
          'a tech sees the warning on his own work order');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.priya());
-- Sofia comes off X-2, so it is open again, with Marcus still on it as crew; then it's cancelled.
select lives_ok(format('select public.scheduling_remove_person(%L, %L)', pg_temp.v('x2'), pg_temp.sofia()), 'cancelled: Sofia off X-2');
select lives_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.v('x2')), 'cancelled: X-2 cancelled, Marcus still on it');
select is((select count(*) from public.work_order_people where work_order_id = pg_temp.v('x2') and user_id = pg_temp.marcus()),
          1::bigint, 'cancelled: Marcus is still listed on X-2');
select is(pg_temp.warns('z1'), '{}'::text[], 'cancelled: X-2 no longer counts');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.olive());
select is(public.scheduling_work_order_overlaps(pg_temp.v('x2')), '{}'::text[],
          'isolation: Other Shop learns nothing about Grand River''s work orders');
select is((select count(*) from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('x2')), 0::bigint,
          'isolation: nor sees the row');
select pg_temp.sign_out();

-- The tech path (overseer, 2026-12-23: the "My schedule" screenshots found 0 rows): a tech runs the
-- Schedule screen's own select, overlap_warnings included, and gets their own seeded week.
-- Aaron: jobs 1355 (today+2) and 1359 (today+3); Tom: job 1354 (today+6).
create function pg_temp.aaron() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.tom()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.my_week(uid uuid) returns integer[] language sql as $$
  select coalesce(array_agg(distinct job_number order by job_number), '{}')
  from public.scheduling_work_order_v1
  where status in ('open', 'scheduled', 'done') and work_on is not null
    and work_on between pg_temp.day() - 20 and pg_temp.day() - 14
    and (supervisor_id = uid or uid = any(crew_ids)) $$;
select pg_temp.sign_in(pg_temp.aaron());
select lives_ok($$select work_order_id, job_id, job_number, number, title, status, work_on, start_time, job_status,
  job_type_name, customer_id, site_id, supervisor_id, supervisor_name, crew_ids, crew_names, warnings, checked_out, kind,
  planning_warnings, vendor_name, overlap_warnings from public.scheduling_work_order_v1
  where status in ('open', 'scheduled', 'done') and work_on is not null$$,
  'tech path: Aaron runs the Schedule screen''s select, overlap_warnings included');
select is(pg_temp.my_week(pg_temp.aaron()), array[1355, 1359], 'tech path: Aaron reads his own week, jobs 1355 and 1359');
select is((select count(*) from public.scheduling_work_order_v1 where overlap_warnings is null), 0::bigint,
          'tech path: overlap_warnings is never null for Aaron');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select is(pg_temp.my_week(pg_temp.tom()), array[1354], 'tech path: Tom reads his own week, job 1354');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'scheduling'), '0.9.4', 'version: scheduling 0.9.4');

select * from finish();
rollback;
