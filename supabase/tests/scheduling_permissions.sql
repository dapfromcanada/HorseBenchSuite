-- Roles and switches (Phase 5 slice 5.1, step 3; SPEC "Phase 5, slice 5.1: roles and switches").
-- Assign, move, take off and recall ask foundation_caller_can('schedule'); cancel stays on the
-- office check (jobs_cancel needs 'jobs'). Both ways: a tech with 'schedule' switched on is allowed;
-- an office person with it switched off is refused at the database, "You can't change the schedule.
-- Ask an admin to turn it on for you.", and nothing changes. A tech without it keeps "Only an admin
-- or office staff can change the schedule.". With no switches set, today's answers stand. The
-- person check still comes first.
-- Dates are the shop's own. Everything is rolled back.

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

create function pg_temp.dana()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.tom()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;

create temp table t_jobs (k text primary key, id uuid);
grant select, insert on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;
create function pg_temp.status(k text) returns text language sql as $$ select status from public.jobs where id = pg_temp.j(k) $$;
create function pg_temp.assigned(k text) returns text language sql as $$
  select coalesce((select a.user_id::text || ' ' || a.work_on::text from public.assignments a where a.job_id = pg_temp.j(k)), 'none') $$;

-- Priya (office, no switches yet): a, e (open); b, c, f, g (scheduled for Tom today);
-- d and h (scheduled, then out on Tom's tablet).
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Schedule permission ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b'), ('c'), ('d'), ('e'), ('f'), ('g'), ('h')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, pg_temp.tom(), pg_temp.today(), null, null) from t_jobs where k not in ('a', 'e');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select public.jobs_check_out(pg_temp.j('d'), 'tab-schedule-perm-d');
select public.jobs_check_out(pg_temp.j('h'), 'tab-schedule-perm-h');
select pg_temp.sign_out();

select is((select count(*) from t_jobs), 8::bigint, 'eight test jobs');
select is(pg_temp.status('d'), 'checked_out', 'd is out on Tom''s tablet');
select is(pg_temp.status('h'), 'checked_out', 'h is out on Tom''s tablet');

-- ---------------------------------------------------------------- no switches: today's answers

select pg_temp.sign_in(pg_temp.tom());
select ok(not public.foundation_caller_can('schedule'), 'Tom (tech), no switch: no schedule permission');
select ok(not public.scheduling_caller_can_change(), 'Tom (tech), no switch: the office check says no');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'), pg_temp.tom(), pg_temp.today()),
  '42501', 'Only an admin or office staff can change the schedule.', 'Tom, no switch: assigning is refused');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('d'), 'Tom recall'),
  '42501', 'Only an admin or office staff can change the schedule.', 'Tom, no switch: recalling is refused');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.priya());
select ok(public.foundation_caller_can('schedule'), 'Priya (office), no switch: has the schedule permission');
select ok(public.scheduling_caller_can_change(), 'Priya (office), no switch: the office check says yes');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Dana (admin) switches Tom on, Priya off

select pg_temp.sign_in(pg_temp.dana());
select lives_ok(format('select public.foundation_set_person_permission(%L, %L, true)', pg_temp.tom(), 'schedule'),
  'Dana switches schedule on for Tom');
select lives_ok(format('select public.foundation_set_person_permission(%L, %L, false)', pg_temp.priya(), 'schedule'),
  'Dana switches schedule off for Priya');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Tom, a tech with it on: allowed

select pg_temp.sign_in(pg_temp.tom());
select ok(public.foundation_caller_can('schedule'), 'Tom, switch on: has the schedule permission');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'), pg_temp.tom(), pg_temp.today()),
  'Tom, switch on: assigning works');
select is(pg_temp.status('a'), 'scheduled', 'a is scheduled');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('b'), pg_temp.tom(), pg_temp.today() + 1),
  'Tom, switch on: moving works');
select is(pg_temp.assigned('b'), pg_temp.tom()::text || ' ' || (pg_temp.today() + 1)::text, 'b moved to tomorrow');
select lives_ok(format('select public.scheduling_unassign(%L)', pg_temp.j('b')), 'Tom, switch on: taking off the schedule works');
select is(pg_temp.status('b'), 'open', 'b is open again');
-- Cancelling isn't 'schedule': it stays on the office check (jobs_cancel needs 'jobs').
select throws_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.j('c'), 'No longer needed'),
  '42501', 'Only an admin or office staff can change the schedule.', 'Tom, switch on: cancelling is still refused');
select is(pg_temp.status('c'), 'scheduled', 'c is still scheduled');
select lives_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('d'), 'Customer moved the visit'), 'Tom, switch on: recalling works');
select is(pg_temp.status('d'), 'scheduled', 'd is scheduled again');
-- The switch doesn't loosen the other rules: the certification check still blocks (Jordan has
-- none), and a past day is still refused.
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('e'), 'd1000000-0000-4000-8000-000000000008', pg_temp.today()),
  '23514', null, 'Tom, switch on: the certification check still blocks');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('e'), pg_temp.tom(), pg_temp.today() - 1),
  '23514', 'Choose today or a later day.', 'Tom, switch on: a past day is still refused');
select is(pg_temp.status('e'), 'open', 'e is still open');
select pg_temp.sign_out();

-- The person check still comes first, switch or not.
select pg_temp.sign_in(pg_temp.tom(), true);
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('e'), pg_temp.tom(), pg_temp.today()),
  '42501', 'A person has to do this.', 'Tom with the agent mark, switch on: still "A person has to do this."');
select pg_temp.sign_out();

-- Aaron, another tech without a switch, is still refused: Tom's switch is his alone.
select pg_temp.sign_in(pg_temp.aaron());
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('e'), pg_temp.tom(), pg_temp.today()),
  '42501', 'Only an admin or office staff can change the schedule.', 'Aaron (tech, no switch): still refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Priya, office with it off: refused

select pg_temp.sign_in(pg_temp.priya());
select ok(not public.foundation_caller_can('schedule'), 'Priya, switch off: no schedule permission');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('e'), pg_temp.tom(), pg_temp.today()),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'Priya, switch off: assigning is refused');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('f'), pg_temp.tom(), pg_temp.today() + 1),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'Priya, switch off: moving is refused');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.j('f')),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'Priya, switch off: taking off the schedule is refused');

select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('h'), 'Office recall'),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'Priya, switch off: recalling is refused');
-- Refused before scheduling's own checks, so nothing about the job is told.
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', gen_random_uuid(), pg_temp.tom(), pg_temp.today()),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'Priya, switch off: refused before looking the job up');
-- Reading stays allowed.
select ok((select count(*) from public.scheduling_assignment_v2 where job_id in (select id from t_jobs)) > 0,
  'Priya, switch off: still reads the schedule');
select pg_temp.sign_out();

-- Nothing changed.
select is(pg_temp.status('e'), 'open', 'after the refusals: e still open');
select is(pg_temp.assigned('e'), 'none', 'after the refusals: e has no assignment');
select is(pg_temp.assigned('f'), pg_temp.tom()::text || ' ' || pg_temp.today()::text, 'after the refusals: f same person and day');

select is(pg_temp.status('h'), 'checked_out', 'after the refusals: h still out');
select is((select state from public.job_checkouts where job_id = pg_temp.j('h')), 'out', 'after the refusals: h''s check-out still out');

-- Cancelling stays on the office check: Priya, switched off for 'schedule', may still cancel.
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.j('g'), 'No longer needed'),
  'Priya, switch off: cancelling still works (office check)');
select is(pg_temp.status('g'), 'cancelled', 'g is cancelled');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the shop default, and back to the default

-- Dana sets the shop's default for techs on: Aaron (no switch of his own) is now allowed.
select pg_temp.sign_in(pg_temp.dana());
select lives_ok($$select public.foundation_set_role_permission('tech', 'schedule', true)$$, 'Dana: techs may schedule (shop default)');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.aaron());
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('e'), pg_temp.tom(), pg_temp.today()),
  'Aaron, shop default on: assigning works');
select is(pg_temp.status('e'), 'scheduled', 'e is scheduled');
select pg_temp.sign_out();

-- Dana puts Priya back on "use the default": office has it, so she is allowed again.
select pg_temp.sign_in(pg_temp.dana());
select lives_ok(format('select public.foundation_set_person_permission(%L, %L, null)', pg_temp.priya(), 'schedule'),
  'Dana puts Priya back on the default');
-- An admin always may, whatever the switches say.
select ok(public.scheduling_caller_can_change(), 'Dana (admin): the office check says yes');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('f'), pg_temp.tom(), pg_temp.today() + 1),
  'Priya, back on the default: moving works');
select is(pg_temp.assigned('f'), pg_temp.tom()::text || ' ' || (pg_temp.today() + 1)::text, 'f moved to tomorrow');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'scheduling'), '0.4.0', 'scheduling is version 0.4.0');

select * from finish();
rollback;
