-- Scheduling rules (modules/scheduling/SPEC.md "Tests": Rules, All or nothing).
--
-- Every blocked case in "Rules to enforce", for a tech and for direct table writes; unassign and
-- cancel; the view and setup check; all or nothing when jobs_mark_scheduled fails.
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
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

create function pg_temp.dana()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.otto()   returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000002'::uuid $$;

create function pg_temp.gr_job(num integer) returns uuid language sql as $$
  select id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and number = num $$;
create function pg_temp.os_job(num integer) returns uuid language sql as $$
  select id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' and number = num $$;

create function pg_temp.assign(job uuid, who uuid, d date, mins integer default null) returns text language sql as $$
  select format('select public.scheduling_assign(job_id => %L, user_id => %L, work_on => %L, start_time => %L, expected_minutes => %L)',
                job, who, d, '08:30', mins)
$$;

-- Seed jobs used here: 1341 Manual machining (open; Aaron holds it), 1344 Manual machining
-- (open), 1348 Manual machining (open), 1001 done, 1061 cancelled. Other Shop 1005 open.

-- ---------------------------------------------------------------- only the office schedules

select pg_temp.sign_in(pg_temp.marcus());  -- tech
select throws_ok(pg_temp.assign(pg_temp.gr_job(1341), pg_temp.aaron(), pg_temp.today() + 1), '42501',
  'Only an admin or office staff can change the schedule.', 'a tech can''t assign');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(pg_temp.assign(pg_temp.gr_job(1341), pg_temp.aaron(), pg_temp.today() + 1, 90), 'office assigns 1341 to Aaron');
select results_eq(format('select user_id, work_on, start_time, expected_minutes, assigned_by from public.assignments where job_id = %L', pg_temp.gr_job(1341)),
  format('values (%L::uuid, %L::date, %L::time, 90, %L::uuid)', pg_temp.aaron(), pg_temp.today() + 1, '08:30', pg_temp.priya()),
  'saved with the time, the expected minutes and who assigned it');
select is((select status from public.jobs where id = pg_temp.gr_job(1341)), 'scheduled', 'job 1341 is scheduled');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.marcus());
select throws_ok(pg_temp.assign(pg_temp.gr_job(1341), pg_temp.aaron(), pg_temp.today() + 2), '42501',
  'Only an admin or office staff can change the schedule.', 'a tech can''t move');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.gr_job(1341)), '42501',
  'Only an admin or office staff can change the schedule.', 'a tech can''t take a job off the schedule');
select throws_ok(format('select public.scheduling_cancel_job(%L, null)', pg_temp.gr_job(1341)), '42501',
  'Only an admin or office staff can change the schedule.', 'a tech can''t cancel a scheduled job');
-- A tech reads the schedule (My schedule), read-only.
select is((select count(*) from public.scheduling_assignment_v1 where job_id = pg_temp.gr_job(1341)), 1::bigint,
  'a tech can read the schedule');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- only through the functions

select pg_temp.sign_in(pg_temp.marcus());
select throws_ok(format('insert into public.assignments (job_id, user_id, work_on) values (%L, %L, %L)',
                        pg_temp.gr_job(1344), pg_temp.marcus(), pg_temp.today() + 1),
  '42501', 'Use Schedule to change the schedule.', 'a tech''s plain insert is refused');
select throws_ok(format('update public.assignments set work_on = %L where job_id = %L', pg_temp.today() + 5, pg_temp.gr_job(1341)),
  '42501', 'Use Schedule to change the schedule.', 'a tech''s plain update is refused');
select throws_ok(format('delete from public.assignments where job_id = %L', pg_temp.gr_job(1341)),
  '42501', 'Use Schedule to change the schedule.', 'a tech''s plain delete is refused');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.dana());  -- even the admin
select throws_ok(format('insert into public.assignments (job_id, user_id, work_on) values (%L, %L, %L)',
                        pg_temp.gr_job(1344), pg_temp.aaron(), pg_temp.today() + 1),
  '42501', 'Use Schedule to change the schedule.', 'the admin''s plain insert is refused');
select throws_ok(format('update public.assignments set user_id = %L where job_id = %L', pg_temp.jordan(), pg_temp.gr_job(1341)),
  '42501', 'Use Schedule to change the schedule.', 'the admin''s plain update is refused');
select throws_ok(format('delete from public.assignments where job_id = %L', pg_temp.gr_job(1341)),
  '42501', 'Use Schedule to change the schedule.', 'the admin''s plain delete is refused');
select pg_temp.sign_out();
select results_eq(format('select user_id, work_on from public.assignments where job_id = %L', pg_temp.gr_job(1341)),
  format('values (%L::uuid, %L::date)', pg_temp.aaron(), pg_temp.today() + 1), 'the assignment is unchanged');

-- Anonymous: nothing to read, nothing to do.
select set_config('request.jwt.claims', '{"role":"anon"}', true);
set local role anon;
select throws_ok(pg_temp.assign(pg_temp.gr_job(1344), pg_temp.aaron(), pg_temp.today() + 1), '42501', null, 'anonymous can''t assign');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- only open or scheduled jobs

select pg_temp.sign_in(pg_temp.priya());
select throws_ok(pg_temp.assign(pg_temp.gr_job(1001), pg_temp.aaron(), pg_temp.today() + 1), '23514',
  'This job is done and can''t be scheduled.', 'a done job can''t be scheduled');
select throws_ok(pg_temp.assign(pg_temp.gr_job(1061), pg_temp.aaron(), pg_temp.today() + 1), '23514',
  'This job is cancelled and can''t be scheduled.', 'a cancelled job can''t be scheduled');

-- ---------------------------------------------------------------- no past days; sensible values

select throws_ok(pg_temp.assign(pg_temp.gr_job(1344), pg_temp.aaron(), pg_temp.today() - 1), '23514',
  'Choose today or a later day.', 'yesterday is refused');
select throws_ok(pg_temp.assign(pg_temp.gr_job(1344), pg_temp.aaron(), null), '23514',
  'Choose a day.', 'no day is refused');
select throws_ok(pg_temp.assign(pg_temp.gr_job(1344), null, pg_temp.today()), '23514',
  'Choose a person.', 'no person is refused');
select throws_ok(pg_temp.assign(pg_temp.gr_job(1344), pg_temp.aaron(), pg_temp.today(), -5), '23514',
  'The expected time can''t be less than 0.', 'negative expected time is refused');
-- Every problem in one message.
select throws_ok(pg_temp.assign(pg_temp.gr_job(1344), pg_temp.jordan(), pg_temp.today() - 1, -5), '23514',
  format('Choose today or a later day. The expected time can''t be less than 0. Jordan Price can''t do this job on %s: missing Manual machining.',
         to_char(pg_temp.today() - 1, 'Mon FMDD, YYYY')),
  'every problem is listed in one go');
select is((select count(*) from public.assignments where job_id = pg_temp.gr_job(1344)), 0::bigint, 'nothing saved for 1344');
select lives_ok(pg_temp.assign(pg_temp.gr_job(1344), pg_temp.aaron(), pg_temp.today(), 0), 'today, with 0 minutes, is fine');

-- ---------------------------------------------------------------- another business

select throws_ok(pg_temp.assign(pg_temp.os_job(1005), pg_temp.otto(), pg_temp.today() + 1), '42501',
  'This record belongs to another business.', 'Other Shop''s job can''t be scheduled from Grand River');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.os_job(1004)), '42501',
  'This record belongs to another business.', 'nor taken off Other Shop''s schedule');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.olive());
select throws_ok(pg_temp.assign(pg_temp.os_job(1005), pg_temp.aaron(), pg_temp.today() + 1), '23514',
  'This person can''t be scheduled.', 'Other Shop can''t schedule Grand River''s person (not named)');
select is((select count(*) from public.scheduling_assignment_v1 where job_id = pg_temp.gr_job(1341)), 0::bigint,
  'Other Shop doesn''t see Grand River''s schedule');
select pg_temp.sign_out();

-- Our side (the seed loader) writes directly, but still within one business.
select throws_ok(format($$insert into public.assignments (client_id, job_id, user_id, work_on) values (%L, %L, %L, %L)$$,
                        'd1000000-0000-4000-8000-000000000000', pg_temp.gr_job(1348), pg_temp.otto(), pg_temp.today()),
  '42501', 'This record belongs to another business.', 'our side: a person from another business is refused');
select throws_ok(format($$insert into public.assignments (client_id, job_id, user_id, work_on) values (%L, %L, %L, %L)$$,
                        'd1000000-0000-4000-8000-000000000000', pg_temp.os_job(1005), pg_temp.aaron(), pg_temp.today()),
  '42501', 'This record belongs to another business.', 'our side: a job from another business is refused');
-- The seed already loads done job 1001's assignment; take it out first (as postgres, rolled back
-- with the test) so this proves the load itself, whatever the seed holds.
delete from public.assignments where job_id = pg_temp.gr_job(1001);
select lives_ok(format($$insert into public.assignments (client_id, job_id, user_id, work_on) values (%L, %L, %L, %L)$$,
                        'd1000000-0000-4000-8000-000000000000', pg_temp.gr_job(1001), pg_temp.aaron(), pg_temp.today() - 360),
  'our side may load history (a past day, a done job)');
select throws_ok(format($$insert into public.assignments (client_id, job_id, user_id, work_on) values (%L, %L, %L, %L)$$,
                        'd1000000-0000-4000-8000-000000000000', pg_temp.gr_job(1001), pg_temp.aaron(), pg_temp.today() - 360),
  '23505', null, 'one assignment per job');

-- ---------------------------------------------------------------- unassign

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.scheduling_unassign(%L)', pg_temp.gr_job(1344)), 'office takes 1344 off the schedule');
select is((select status from public.jobs where id = pg_temp.gr_job(1344)), 'open', '1344 is open again');
select is((select count(*) from public.assignments where job_id = pg_temp.gr_job(1344)), 0::bigint, 'its assignment is gone');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.gr_job(1344)), '23514',
  'This job isn''t on the schedule.', 'taking it off twice is refused');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.gr_job(1001)), '23514',
  'This job is done and can''t be changed.', 'a done job''s assignment stays (history)');

-- ---------------------------------------------------------------- cancel a scheduled job

select lives_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.gr_job(1341), 'Customer sold the machine'),
  'office cancels scheduled job 1341');
select results_eq(format('select status, cancel_reason from public.jobs where id = %L', pg_temp.gr_job(1341)),
  $$values ('cancelled'::text, 'Customer sold the machine'::text)$$, '1341 is cancelled with the reason');
select is((select count(*) from public.assignments where job_id = pg_temp.gr_job(1341)), 0::bigint, 'and off the schedule');
select lives_ok(format('select public.scheduling_cancel_job(%L, null)', pg_temp.gr_job(1344)), 'an open job can be cancelled here too');
select throws_ok(format('select public.scheduling_cancel_job(%L, null)', pg_temp.gr_job(1001)), '23514',
  'This job is done and can''t be changed.', 'a done job can''t be cancelled');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- all or nothing

-- Make jobs_mark_scheduled fail (a temporary trigger on jobs, rolled back with the test).
create function public.scheduling_test_refuse() returns trigger language plpgsql as $$
begin
  if new.status = 'scheduled' then
    raise exception 'Test: mark scheduled fails.' using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger zz_scheduling_test_refuse before update on public.jobs
  for each row execute function public.scheduling_test_refuse();
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(pg_temp.assign(pg_temp.gr_job(1348), pg_temp.aaron(), pg_temp.today() + 1), 'P0001',
  'Test: mark scheduled fails.', 'when jobs_mark_scheduled fails, the assign fails');
select pg_temp.sign_out();
select is((select count(*) from public.assignments where job_id = pg_temp.gr_job(1348)), 0::bigint,
  'and no assignment is saved');
select is((select status from public.jobs where id = pg_temp.gr_job(1348)), 'open', 'and the job is still open');
drop trigger zz_scheduling_test_refuse on public.jobs;
drop function public.scheduling_test_refuse();

-- ---------------------------------------------------------------- audit, setup, version

select ok(exists (select 1 from public.audit_log where table_name = 'assignments'), 'changes to assignments are audited');

select pg_temp.sign_in(pg_temp.priya());
select results_eq('select done, missing from public.scheduling_setup_status()', $$values (true, '{}'::text[])$$,
  'setup: always done in Phase 1');
select pg_temp.sign_out();
select is_empty('select * from public.scheduling_setup_status()', 'setup: no row with nobody signed in');
-- The module's current version: 0.2.0 since Phase 2 (SPEC "Phase 2", Done when, approved 2026-12-07).
select is((select version from public.module_versions where module = 'scheduling'), '0.2.0', 'scheduling is version 0.2.0');

select * from finish();
rollback;
