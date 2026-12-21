-- Slice 5.3 (Derek approved 2026-12-20; SPEC "Slice 5.3", oversight/SPEC_DRAFT_5_3_field_work.md):
-- a work order out on a tablet is frozen in the schedule, per work order. Changing who is on it is
-- refused ("This work order is out on Tom Kowalczyk's tablet. Recall it first."); another work
-- order of the same job stays free; the "Out" badge is per work order; recall works per work
-- order (scheduling_recall_work_order, which calls jobs' jobs_mark_work_order_recalled).
-- Work order 1 out still freezes the job, as today. Dates are the shop's own. Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when agent then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
         else json_build_object('sub', uid, 'role', 'authenticated') end::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.row(wo uuid) returns public.scheduling_work_order_v1 language sql as $$
  select * from public.scheduling_work_order_v1 where work_order_id = wo $$;

-- A job with work orders 1, 2 (Tom supervises, today) and 3 (Marcus supervises, today).
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Work order out test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
insert into t select 'wo1', w.id from public.work_orders w where w.job_id = pg_temp.v('job') and w.number = 1;
insert into t select 'wo2', public.jobs_save_work_order(null, pg_temp.v('job'), 'Rig and move', pg_temp.today(), null, null, null, '{}');
insert into t select 'wo3', public.jobs_save_work_order(null, pg_temp.v('job'), 'Set, level, anchor', pg_temp.today(), null, null, null, '{}');
select public.scheduling_assign(pg_temp.v('job'), pg_temp.aaron(), pg_temp.today() + 1);
select public.scheduling_set_supervisor(pg_temp.v('wo2'), pg_temp.tom());
select public.scheduling_set_supervisor(pg_temp.v('wo3'), pg_temp.marcus());
select is((pg_temp.row(pg_temp.v('wo2'))).status, 'scheduled', 'work order 2 is scheduled');
select is((pg_temp.row(pg_temp.v('wo2'))).checked_out, false, 'work order 2: not out yet');
select pg_temp.sign_out();

-- Tom takes work order 2 out.
select pg_temp.sign_in(pg_temp.tom());
select lives_ok(format($$select public.jobs_check_out_work_order(%L, 'tab-wo-out')$$, pg_temp.v('wo2')), 'Tom takes work order 2 out');
select pg_temp.sign_out();

-- The Out badge, per work order.
select pg_temp.sign_in(pg_temp.priya());
select is((pg_temp.row(pg_temp.v('wo2'))).checked_out, true, 'the view: work order 2 is out');
select is((pg_temp.row(pg_temp.v('wo2'))).checked_out_by_name, 'Tom Kowalczyk', 'on Tom''s tablet');
select is((pg_temp.row(pg_temp.v('wo3'))).checked_out, false, 'work order 3 of the same job: not out');
select is((pg_temp.row(pg_temp.v('wo1'))).checked_out, false, 'work order 1: not out');

-- Work order 2 is frozen in the schedule.
select throws_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('wo2'), pg_temp.marcus()), '23514',
  'This work order is out on Tom Kowalczyk''s tablet. Recall it first.', 'adding crew to work order 2 while out: refused');
select throws_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo2'), pg_temp.marcus()), '23514',
  'This work order is out on Tom Kowalczyk''s tablet. Recall it first.', 'moving it to another supervisor: refused');
select throws_ok(format('select public.scheduling_set_supervisor(%L, null)', pg_temp.v('wo2')), '23514',
  'This work order is out on Tom Kowalczyk''s tablet. Recall it first.', 'unscheduling it (no supervisor): refused');
select throws_ok(format('select public.scheduling_remove_person(%L, %L)', pg_temp.v('wo2'), pg_temp.tom()), '23514',
  'This work order is out on Tom Kowalczyk''s tablet. Recall it first.', 'taking Tom off it: refused');
select is((pg_temp.row(pg_temp.v('wo2'))).supervisor_name, 'Tom Kowalczyk', 'work order 2 unchanged');
select is((pg_temp.row(pg_temp.v('wo2'))).status, 'scheduled', 'still scheduled');

-- The job's other work orders stay free.
select lives_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('wo3'), pg_temp.aaron()), 'work order 3: crew added');
select lives_ok(format('select public.scheduling_remove_person(%L, %L)', pg_temp.v('wo3'), pg_temp.aaron()), 'work order 3: crew taken off');
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo3'), pg_temp.aaron()), 'work order 3: supervisor changed');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.marcus(), pg_temp.today() + 2),
  'work order 1: the job moves to Marcus on another day');
select lives_ok(format('select public.scheduling_unassign(%L)', pg_temp.v('job')), 'work order 1: the job taken off the schedule');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.aaron(), pg_temp.today() + 1),
  'and back on');

-- Recall, per work order.
select throws_ok(format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('wo3'), 'Not out'), '23514',
  'This work order isn''t out on a tablet.', 'recall work order 3, not out: refused');
select throws_ok(format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('wo2'), '  '), '23514',
  'Say why you''re recalling it.', 'recall with a blank reason: refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.aaron());
select throws_ok(format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('wo2'), 'Mine now'), '42501',
  'Only an admin or office staff can change the schedule.', 'a tech without ''schedule'': refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya(), true);
select throws_ok(format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('wo2'), 'Agent'), '42501',
  'A person has to do this.', 'an agent: refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.olive());
select throws_ok(format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('wo2'), 'Not mine'), '42501',
  'This record belongs to another business.', 'Olive (Other Shop): refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select is((pg_temp.row(pg_temp.v('wo2'))).checked_out, true, 'after the refusals: still out');
select lives_ok(format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('wo2'), 'Crane booked for Friday'),
  'Priya recalls work order 2 with a reason');
select is((pg_temp.row(pg_temp.v('wo2'))).checked_out, false, 'work order 2 is no longer out');
select is((pg_temp.row(pg_temp.v('wo2'))).status, 'scheduled', 'still scheduled, same supervisor');
select lives_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('wo2'), pg_temp.marcus()), 'free again: crew added');

-- Work order 1 out: the job is out, as today; recall per work order brings it back.
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.aaron());
select lives_ok(format($$select public.jobs_check_out(%L, 'tab-wo1-out')$$, pg_temp.v('job')), 'Aaron takes the job (work order 1) out');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select is((pg_temp.row(pg_temp.v('wo1'))).checked_out, true, 'the view: work order 1 is out');
select is((pg_temp.row(pg_temp.v('wo2'))).checked_out, false, 'work order 2 isn''t');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.tom(), pg_temp.today() + 1), '23514',
  'This job is out on Aaron Little''s tablet. Recall it first.', 'moving the job while work order 1 is out: refused, as today');
select throws_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo1'), pg_temp.tom()), '23514',
  'This job is out on Aaron Little''s tablet. Recall it first.', 'work order 1''s supervisor: refused');
select lives_ok(format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('wo1'), 'Wrong tablet'),
  'recall work order 1');
select is((select status from public.jobs where id = pg_temp.v('job')), 'scheduled', 'the job is scheduled again');
select is((pg_temp.row(pg_temp.v('wo1'))).supervisor_name, 'Aaron Little', 'same person');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'scheduling'), '0.7.0', 'scheduling is version 0.7.0');

select * from finish();
rollback;
