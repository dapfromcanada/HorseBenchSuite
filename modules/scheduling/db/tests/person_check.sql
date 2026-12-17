-- A person approves (outside audit C2; Derek, 2026-12-12; foundation SPEC "A person approves").
-- Every schedule change (assign, move, unassign, cancel, recall) needs a signed-in person: a token
-- with the hbs_agent mark (top level or in app_metadata) is refused, "A person has to do this.",
-- and nothing changes. The same calls without the mark work as today. Reading stays allowed.
-- Dates are the shop's own. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent text default null) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case agent
      when 'top' then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
      when 'app_metadata' then json_build_object('sub', uid, 'role', 'authenticated',
                                                 'app_metadata', json_build_object('hbs_agent', true))
      else json_build_object('sub', uid, 'role', 'authenticated')
    end::text, true);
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

create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.tom()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;

create temp table t_jobs (k text primary key, id uuid);
grant select, insert on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;

create function pg_temp.status(k text) returns text language sql as $$ select status from public.jobs where id = pg_temp.j(k) $$;
create function pg_temp.assigned(k text) returns text language sql as $$
  select coalesce((select a.user_id::text || ' ' || a.work_on::text from public.assignments a where a.job_id = pg_temp.j(k)), 'none') $$;

-- Priya, a person: a (open), b and c (scheduled for Tom today), d (scheduled, then out on Tom's tablet).
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Schedule person check ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b'), ('c'), ('d')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, pg_temp.tom(), pg_temp.today(), null, null) from t_jobs where k <> 'a';
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select public.jobs_check_out(pg_temp.j('d'), 'tab-schedule-person');
select pg_temp.sign_out();

select is((select count(*) from t_jobs), 4::bigint, 'four test jobs');
select is(pg_temp.status('a'), 'open', 'a is open');
select is(pg_temp.status('b'), 'scheduled', 'b is scheduled for Tom');
select is(pg_temp.status('d'), 'checked_out', 'd is out on Tom''s tablet');

-- ---------------------------------------------------------------- Priya with the agent mark: refused

select pg_temp.sign_in(pg_temp.priya(), 'top');
select ok(not public.foundation_caller_is_person(), 'the mark makes the caller not a person');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'), pg_temp.tom(), pg_temp.today()),
  '42501', 'A person has to do this.', 'agent: assigning a job is refused');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('b'), pg_temp.tom(), pg_temp.today() + 1),
  '42501', 'A person has to do this.', 'agent: moving a job is refused');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.j('b')),
  '42501', 'A person has to do this.', 'agent: taking a job off the schedule is refused');
select throws_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.j('c'), 'Agent cancel'),
  '42501', 'A person has to do this.', 'agent: cancelling a scheduled job is refused');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('d'), 'Agent recall'),
  '42501', 'A person has to do this.', 'agent: recalling a job is refused');
-- Scheduling refuses the agent itself, first: before its own checks and before it calls jobs (so
-- the refusal doesn't depend on jobs' own check, and an agent learns nothing about the job).
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'), pg_temp.tom(), pg_temp.today() - 1),
  '42501', 'A person has to do this.', 'agent: refused before "Choose today or a later day."');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'), 'd1000000-0000-4000-8000-000000000008', pg_temp.today()),
  '42501', 'A person has to do this.', 'agent: refused before the certification check');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.j('a')),
  '42501', 'A person has to do this.', 'agent: refused before "This job isn''t on the schedule."');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('b'), 'Agent recall'),
  '42501', 'A person has to do this.', 'agent: refused before "This job isn''t out on a tablet."');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('d'), '  '),
  '42501', 'A person has to do this.', 'agent: refused before "Say why you''re recalling it."');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', gen_random_uuid(), pg_temp.tom(), pg_temp.today()),
  '42501', 'A person has to do this.', 'agent: refused before looking the job up');
-- Reading stays allowed.
select ok((select count(*) from public.scheduling_assignment_v2 where job_id in (select id from t_jobs)) = 3,
  'agent: still reads the schedule (v2)');
select ok((select count(*) from public.scheduling_assignment_v1 where job_id in (select id from t_jobs)) = 3,
  'agent: still reads the schedule (v1)');
select lives_ok(format('select * from public.scheduling_who_can_do(%L, %L)', pg_temp.j('a'), pg_temp.today()),
  'agent: still sees who can do a job');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.priya(), 'app_metadata');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'), pg_temp.tom(), pg_temp.today()),
  '42501', 'A person has to do this.', 'agent (mark in app_metadata): assigning is refused');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('d'), 'Agent recall'),
  '42501', 'A person has to do this.', 'agent (mark in app_metadata): recalling is refused');
select pg_temp.sign_out();

-- Nothing changed.
select is(pg_temp.status('a'), 'open', 'after the refusals: a still open');
select is(pg_temp.assigned('a'), 'none', 'after the refusals: a has no assignment');
select is(pg_temp.status('b'), 'scheduled', 'after the refusals: b still scheduled');
select is(pg_temp.assigned('b'), pg_temp.tom()::text || ' ' || pg_temp.today()::text, 'after the refusals: b same person and day');
select is(pg_temp.status('c'), 'scheduled', 'after the refusals: c still scheduled (not cancelled)');
select is(pg_temp.status('d'), 'checked_out', 'after the refusals: d still out');
select is((select state from public.job_checkouts where job_id = pg_temp.j('d')), 'out', 'after the refusals: d''s check-out still out');

-- ---------------------------------------------------------------- the same calls by Priya, a person: work as today

select pg_temp.sign_in(pg_temp.priya());
select ok(public.foundation_caller_is_person(), 'without the mark the caller is a person');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'), pg_temp.tom(), pg_temp.today()),
  'person: assigning works');
select is(pg_temp.status('a'), 'scheduled', 'a is scheduled');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('b'), pg_temp.tom(), pg_temp.today() + 1),
  'person: moving works');
select is(pg_temp.assigned('b'), pg_temp.tom()::text || ' ' || (pg_temp.today() + 1)::text, 'b moved to tomorrow');
select lives_ok(format('select public.scheduling_unassign(%L)', pg_temp.j('b')), 'person: taking off the schedule works');
select is(pg_temp.status('b'), 'open', 'b is open again');
select lives_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.j('c'), 'No longer needed'), 'person: cancelling works');
select is(pg_temp.status('c'), 'cancelled', 'c is cancelled');
select lives_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.j('d'), 'Customer moved the visit'), 'person: recalling works');
select is(pg_temp.status('d'), 'scheduled', 'd is scheduled again');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'scheduling'), '0.3.0', 'scheduling is version 0.3.0');

select * from finish();
rollback;
