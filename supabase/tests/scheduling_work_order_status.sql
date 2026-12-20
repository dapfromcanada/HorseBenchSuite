-- Slice 5.2 fix (overseer and jobs, 2026-12-20): work order 2 and up is "scheduled" when it has a
-- day and a supervisor, and "open" again when the supervisor is taken off. The day is jobs'; the
-- supervisor is ours, so our trigger on work_order_people calls jobs_work_order_status_follow.
-- Tested through our writers, both ways. Work order 1 still follows its job. Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.status(wo uuid) returns text language sql as $$
  select status from public.scheduling_work_order_v1 where work_order_id = wo $$;

select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Work order status test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
insert into t select 'wo1', w.id from public.work_orders w where w.job_id = pg_temp.v('job') and w.number = 1;
insert into t select 'day', public.jobs_save_work_order(null, pg_temp.v('job'), 'With a day', pg_temp.today() + 3, null, null, null, '{}');
insert into t select 'noday', public.jobs_save_work_order(null, pg_temp.v('job'), 'No day yet', null, null, null, null, '{}');

-- A day, no supervisor: open.
select is(pg_temp.status(pg_temp.v('day')), 'open', 'a day, nobody on it: open');
select lives_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('day'), pg_temp.aaron()), 'Aaron on the crew');
select is(pg_temp.status(pg_temp.v('day')), 'open', 'crew only: still open');

-- A supervisor: scheduled.
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('day'), pg_temp.tom()), 'Tom supervises');
select is(pg_temp.status(pg_temp.v('day')), 'scheduled', 'a day and a supervisor: scheduled');
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('day'), pg_temp.marcus()), 'Marcus replaces Tom');
select is(pg_temp.status(pg_temp.v('day')), 'scheduled', 'a new supervisor: still scheduled');

-- The supervisor off: open again, both ways.
select lives_ok(format('select public.scheduling_set_supervisor(%L, null)', pg_temp.v('day')), 'no supervisor (null)');
select is(pg_temp.status(pg_temp.v('day')), 'open', 'supervisor taken off with null: open');
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('day'), pg_temp.tom()), 'Tom supervises again');
select is(pg_temp.status(pg_temp.v('day')), 'scheduled', 'scheduled again');
select lives_ok(format('select public.scheduling_remove_person(%L, %L)', pg_temp.v('day'), pg_temp.aaron()), 'the crew member off');
select is(pg_temp.status(pg_temp.v('day')), 'scheduled', 'a crew member off: still scheduled');
select lives_ok(format('select public.scheduling_remove_person(%L, %L)', pg_temp.v('day'), pg_temp.tom()), 'Tom taken off');
select is(pg_temp.status(pg_temp.v('day')), 'open', 'supervisor taken off: open');

-- No day: a supervisor doesn't make it scheduled.
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('noday'), pg_temp.tom()), 'Tom supervises the one with no day');
select is(pg_temp.status(pg_temp.v('noday')), 'open', 'a supervisor, no day: open');

-- Work order 1 still follows its job.
select lives_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.aaron(), pg_temp.today() + 1), 'the job assigned');
select is(pg_temp.status(pg_temp.v('wo1')), 'scheduled', 'work order 1: scheduled with its job');
select lives_ok(format('select public.scheduling_remove_person(%L, %L)', pg_temp.v('wo1'), pg_temp.aaron()), 'work order 1''s supervisor off');
select is(pg_temp.status(pg_temp.v('wo1')), 'open', 'work order 1: open with its job');
select is((select status from public.jobs where id = pg_temp.v('job')), 'open', 'the job: open');

select * from finish();
rollback;
