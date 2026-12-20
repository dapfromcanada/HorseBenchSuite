-- The certification check (modules/scheduling/SPEC.md "Tests": The cert check, Live problems).
--
-- On the seed: a Hydraulic pump rebuild job (needs Hydraulics repair and Lockout/tagout):
-- Jordan, today+2, saved with a warning naming both; Tom, today+10, saved with a warning naming
-- Lockout/tagout and its expiry; Tom, today+7 (the last valid day) no warning; Tom, today+2 no
-- warning and the job is scheduled. Mei on a CNC turned part today: a warning (expired). A job
-- type with no certifications: any active person. A disabled person: refused. Another business's
-- person: refused without their name. Then live problems: shorten Tom's cert after scheduling.
-- Slice 5.2 (Derek, 2026-12-19 and 2026-12-20): certifications warn, never block. The warning is
-- today's sentence with "Warning: " in front, on work order 1 (scheduling_work_order_v1).
--
-- "today" is the shop's own date (Grand River's time zone), computed here by hand, never
-- current_date (finding #54). The last section proves the code doesn't use current_date.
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

-- The shop's own date, by hand (not foundation_client_today(), not current_date).
create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;
-- "Dec 7, 2026", as messages show dates (GUI_Standards.md).
create function pg_temp.words(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

-- Grand River's people.
create function pg_temp.dana()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.mei()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000007'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.otto()   returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000002'::uuid $$;

create temp table t_jobs (name text primary key, id uuid);
grant all on t_jobs to public;
create function pg_temp.job(n text) returns uuid language sql as $$ select id from t_jobs where name = n $$;
create function pg_temp.gr_job(num integer) returns uuid language sql as $$
  select id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and number = num $$;

-- A new open job of a type, the Job form's way, signed in as Dana; remembered by name.
create function pg_temp.new_job(n text, type_name text) returns void language plpgsql as $$
begin
  with j as (
    insert into public.jobs (customer_id, site_id, job_type_id, description)
    select c.id, s.id, t.id, 'Scheduling test: ' || n
    from public.customers c
    join public.customer_sites s on s.customer_id = c.id and s.name = 'Main barn'
    join public.job_types t on t.name = type_name
    where c.name = 'Paris Plains Dairy'
    returning id)
  insert into t_jobs select n, id from j;
end $$;

-- Work order 1's warnings (the signed-in person's view).
create function pg_temp.warnings(job uuid) returns text[] language sql as $$
  select warnings from public.scheduling_work_order_v1 where job_id = job and number = 1 $$;

create function pg_temp.assign(job uuid, who uuid, d date) returns text language sql as $$
  select format('select public.scheduling_assign(job_id => %L, user_id => %L, work_on => %L, start_time => null, expected_minutes => null)',
                job, who, d)
$$;

select pg_temp.sign_in(pg_temp.dana());
select pg_temp.new_job('hyd', 'Hydraulic pump rebuild');
select pg_temp.new_job('hyd2', 'Hydraulic pump rebuild');
select pg_temp.new_job('insp', 'Inspection');
select pg_temp.new_job('cnc', 'CNC turned part');
select pg_temp.new_job('weld', 'Weld repair');
select pg_temp.sign_out();
select is((select count(*) from t_jobs where id is not null), 5::bigint, 'five open test jobs made');

-- ---------------------------------------------------------------- the cert check, known answer 4a / 4b / 4c

select pg_temp.sign_in(pg_temp.priya());  -- office

-- 4a: Jordan holds neither certification.
select lives_ok(pg_temp.assign(pg_temp.job('hyd'), pg_temp.jordan(), pg_temp.today() + 2),
  '4a: Jordan, today+2: saved (a certification warns, never blocks)');
select is(pg_temp.warnings(pg_temp.job('hyd')),
  array[format('Warning: Jordan Price can''t do this job on %s: missing Hydraulics repair and Lockout/tagout.', pg_temp.words(pg_temp.today() + 2))],
  '4a: the warning names both certifications');

-- 4b: Tom's Lockout/tagout expires at today+7.
select lives_ok(pg_temp.assign(pg_temp.job('hyd'), pg_temp.tom(), pg_temp.today() + 10), '4b: Tom, today+10: saved');
select is(pg_temp.warnings(pg_temp.job('hyd')),
  array[format('Warning: Tom Kowalczyk can''t do this job on %s: Lockout/tagout expired on %s.',
               pg_temp.words(pg_temp.today() + 10), pg_temp.words(pg_temp.today() + 7))],
  '4b: the warning names Lockout/tagout and its expiry');
select is((select status from public.jobs where id = pg_temp.job('hyd')), 'scheduled', 'with a warning: the job is scheduled');
select is((select count(*) from public.assignments where job_id = pg_temp.job('hyd')), 1::bigint, 'with a warning: one assignment saved');

-- The day after the last valid day warns; the last valid day itself is fine.
select lives_ok(pg_temp.assign(pg_temp.job('hyd2'), pg_temp.tom(), pg_temp.today() + 8),
  'Tom, today+8 (one day past the expiry): saved');
select is(pg_temp.warnings(pg_temp.job('hyd2')),
  array[format('Warning: Tom Kowalczyk can''t do this job on %s: Lockout/tagout expired on %s.',
               pg_temp.words(pg_temp.today() + 8), pg_temp.words(pg_temp.today() + 7))],
  'Tom, today+8: warned');
select lives_ok(pg_temp.assign(pg_temp.job('hyd2'), pg_temp.tom(), pg_temp.today() + 7),
  'Tom, today+7 (the last valid day): allowed');
select is(pg_temp.warnings(pg_temp.job('hyd2')), '{}'::text[], 'Tom, today+7: no warning');

-- 4c
select lives_ok(pg_temp.assign(pg_temp.job('hyd'), pg_temp.tom(), pg_temp.today() + 2), '4c: Tom, today+2: allowed');
select is((select status from public.jobs where id = pg_temp.job('hyd')), 'scheduled', '4c: the job is scheduled');
select results_eq(
  format('select user_id, person_name, work_on, problems from public.scheduling_assignment_v1 where job_id = %L', pg_temp.job('hyd')),
  format('values (%L::uuid, %L::text, %L::date, %L::text[])', pg_temp.tom(), 'Tom Kowalczyk', pg_temp.today() + 2, '{}'),
  '4c: the view shows Tom on today+2 with no problems');
select is((select count(*) from public.scheduling_check_assignment(pg_temp.job('hyd'), pg_temp.today() + 2)), 0::bigint,
  '4c: the check finds no problem on the work day');

-- Every problem at once: missing ones grouped, the rest each named.
select lives_ok(pg_temp.assign(pg_temp.job('hyd2'), pg_temp.tom(), pg_temp.today() + 400), 'two expired certifications: saved');
select is(pg_temp.warnings(pg_temp.job('hyd2')),
  array[format('Warning: Tom Kowalczyk can''t do this job on %s: Hydraulics repair expired on %s; Lockout/tagout expired on %s.',
               pg_temp.words(pg_temp.today() + 400), pg_temp.words(pg_temp.today() + 300), pg_temp.words(pg_temp.today() + 7))],
  'two expired certifications: both named in the warning');

-- Mei's CNC lathe expired 30 days ago.
select lives_ok(pg_temp.assign(pg_temp.job('cnc'), pg_temp.mei(), pg_temp.today()), 'Mei, CNC turned part, today: saved');
select is(pg_temp.warnings(pg_temp.job('cnc')),
  array[format('Warning: Mei Chen can''t do this job on %s: CNC lathe expired on %s.', pg_temp.words(pg_temp.today()), pg_temp.words(pg_temp.today() - 30))],
  'Mei, CNC turned part, today: warned (expired)');
select lives_ok(pg_temp.assign(pg_temp.job('cnc'), pg_temp.marcus(), pg_temp.today()), 'Marcus (CNC lathe valid), today: allowed');
select is(pg_temp.warnings(pg_temp.job('cnc')), '{}'::text[], 'Marcus: no warning');

-- A job type with no certifications: any active person.
select lives_ok(pg_temp.assign(pg_temp.job('insp'), pg_temp.jordan(), pg_temp.today() + 1), 'Inspection: Jordan (no certifications) allowed');
select lives_ok(pg_temp.assign(pg_temp.job('insp'), pg_temp.dana(), pg_temp.today() + 3), 'Inspection: moved to Dana (admin) on today+3');
select results_eq(format('select user_id, work_on from public.assignments where job_id = %L', pg_temp.job('insp')),
  format('values (%L::uuid, %L::date)', pg_temp.dana(), pg_temp.today() + 3), 'the move kept one assignment, now Dana''s');
select pg_temp.sign_out();

-- Not yet valid: a Welding cert issued after the work day.
insert into public.person_certifications (client_id, user_id, kind_id, issued_on, expires_on)
select 'd1000000-0000-4000-8000-000000000000', pg_temp.aaron(), k.id, pg_temp.today() + 30, pg_temp.today() + 900
from public.certification_kinds k where k.client_id = 'd1000000-0000-4000-8000-000000000000' and k.name = 'Welding';
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(pg_temp.assign(pg_temp.job('weld'), pg_temp.aaron(), pg_temp.today() + 5),
  'Aaron, Welding issued after the work day: saved');
select is(pg_temp.warnings(pg_temp.job('weld')),
  array[format('Warning: Aaron Little can''t do this job on %s: Welding isn''t valid until %s.', pg_temp.words(pg_temp.today() + 5), pg_temp.words(pg_temp.today() + 30))],
  'Aaron, Welding issued after the work day: warned, naming when it becomes valid');
select lives_ok(pg_temp.assign(pg_temp.job('weld'), pg_temp.aaron(), pg_temp.today() + 30), 'Aaron, on the day it becomes valid: allowed');

-- Another business's person: refused, never named.
select throws_ok(pg_temp.assign(pg_temp.job('weld'), pg_temp.otto(), pg_temp.today() + 30), '23514',
  'This person can''t be scheduled.', 'Otto (Other Shop): refused without his name');
select throws_ok(pg_temp.assign(pg_temp.job('weld'), gen_random_uuid(), pg_temp.today() + 30), '23514',
  'This person can''t be scheduled.', 'an unknown person: the same answer');
select pg_temp.sign_out();

-- A disabled person, and an invited one.
update public.users set status = 'disabled' where id = pg_temp.jordan();
update public.users set status = 'invited' where id = pg_temp.mei();
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(pg_temp.assign(pg_temp.job('insp'), pg_temp.jordan(), pg_temp.today() + 3), '23514',
  'Jordan Price can''t be scheduled: not an active member of this business.', 'a disabled person: refused');
select throws_ok(pg_temp.assign(pg_temp.job('insp'), pg_temp.mei(), pg_temp.today() + 3), '23514',
  'Mei Chen can''t be scheduled: not an active member of this business.', 'an invited person: refused');

-- Who can do it: active people with no problem for that job type that day.
select set_eq(format('select user_id from public.scheduling_who_can_do(%L, %L)', pg_temp.job('hyd2'), pg_temp.today() + 2),
  format('values (%L::uuid)', pg_temp.tom()), 'Hydraulic pump rebuild, today+2: only Tom');
select is_empty(format('select user_id from public.scheduling_who_can_do(%L, %L)', pg_temp.job('hyd2'), pg_temp.today() + 10),
  'Hydraulic pump rebuild, today+10: nobody');
select set_eq(format('select user_id from public.scheduling_who_can_do(%L, %L)', pg_temp.job('insp'), pg_temp.today()),
  $$select id from public.users where client_id = 'd1000000-0000-4000-8000-000000000000' and status = 'active'$$,
  'Inspection: every active person (not the disabled or invited ones)');
select results_eq(
  format('select can_do, reason from public.scheduling_people_for_job(%L, %L) where user_id = %L', pg_temp.job('hyd2'), pg_temp.today() + 2, pg_temp.marcus()),
  $$values (false, 'missing Hydraulics repair')$$, 'everyone, with the reason: Marcus misses Hydraulics repair');
select results_eq(
  format('select can_do, reason from public.scheduling_people_for_job(%L, %L) where user_id = %L', pg_temp.job('hyd2'), pg_temp.today() + 2, pg_temp.jordan()),
  $$values (false, 'not an active member of this business')$$, 'everyone, with the reason: Jordan is disabled');
select pg_temp.sign_out();
update public.users set status = 'active' where id in (pg_temp.jordan(), pg_temp.mei());

-- An archived certification kind counts as a problem.
update public.certification_kinds set archived_at = now()
where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Forklift';
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(pg_temp.assign(pg_temp.gr_job(1347), 'd1000000-0000-4000-8000-000000000004', pg_temp.today() + 4),
  'Equipment move with Forklift archived: saved');
select is(pg_temp.warnings(pg_temp.gr_job(1347)),
  array[format('Warning: Sofia Duarte can''t do this job on %s: Forklift is archived.', pg_temp.words(pg_temp.today() + 4))],
  'Equipment move with Forklift archived: warned');
select pg_temp.sign_out();
update public.certification_kinds set archived_at = null
where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Forklift';

-- ---------------------------------------------------------------- live problems

-- Tom is on job 'hyd' for today+2. Dana (Admin) shortens his Lockout/tagout to today+1.
select pg_temp.sign_in(pg_temp.dana());
update public.person_certifications pc set expires_on = pg_temp.today() + 1
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = pg_temp.tom();
select is((select problems from public.scheduling_assignment_v1 where job_id = pg_temp.job('hyd')),
  array[format('Lockout/tagout expired on %s', pg_temp.words(pg_temp.today() + 1))],
  'the view shows the new problem');
select results_eq(
  format('select problem, kind_name, expires_on, person_name from public.scheduling_check_assignment(%L, %L)', pg_temp.job('hyd'), pg_temp.today() + 2),
  format('values (%L::text, %L::text, %L::date, %L::text)', 'expired', 'Lockout/tagout', pg_temp.today() + 1, 'Tom Kowalczyk'),
  'the check (used by mark done) names it for the work day');
select is((select count(*) from public.scheduling_check_assignment(pg_temp.job('hyd'), pg_temp.today() + 1)), 0::bigint,
  'checked for a day it is still valid: fine (the day, never today)');
-- The check (jobs reads it for mark done) names a cert that expired before the work day. Tom is
-- moved to today first. Whether mark done then refuses or warns is jobs' (slice 5.2: it warns),
-- tested in jobs' own tests.
select pg_temp.sign_out();
update public.person_certifications pc set expires_on = pg_temp.today() + 7
from public.certification_kinds k where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = pg_temp.tom();
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(pg_temp.assign(pg_temp.job('hyd'), pg_temp.tom(), pg_temp.today()), 'Tom moved to today');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
update public.person_certifications pc set expires_on = pg_temp.today() - 1
from public.certification_kinds k where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = pg_temp.tom();
select results_eq(
  format('select problem, kind_name, expires_on from public.scheduling_check_assignment(%L, %L)', pg_temp.job('hyd'), pg_temp.today()),
  format('values (%L::text, %L::text, %L::date)', 'expired', 'Lockout/tagout', pg_temp.today() - 1),
  'the check names the cert and its expiry for that day');
select is(pg_temp.warnings(pg_temp.job('hyd')),
  array[format('Warning: Tom Kowalczyk can''t do this job on %s: Lockout/tagout expired on %s.',
               pg_temp.words(pg_temp.today()), pg_temp.words(pg_temp.today() - 1))],
  'work order 1 shows it as a warning');
select is((select status from public.jobs where id = pg_temp.job('hyd')), 'scheduled', 'the job is still scheduled');
-- Restore it: the problem is gone.
update public.person_certifications pc set expires_on = pg_temp.today() + 7
from public.certification_kinds k where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = pg_temp.tom();
select is((select problems from public.scheduling_assignment_v1 where job_id = pg_temp.job('hyd')), '{}'::text[],
  'restored: no problem in the view');
select is((select count(*) from public.scheduling_check_assignment(pg_temp.job('hyd'), pg_temp.today())), 0::bigint,
  'restored: the check is clean');

-- A job type's certifications change after scheduling: not blocked then, but shown.
select lives_ok(format($$select public.jobs_save_job_type(t.id, t.name, t.usual_labour_minutes, array[k.id])
                        from public.job_types t, public.certification_kinds k
                        where t.name = 'Inspection' and k.name = 'Welding'$$),
  'Dana makes Inspection need Welding');
select is((select problems from public.scheduling_assignment_v1 where job_id = pg_temp.job('insp')),
  array['missing Welding'], 'Dana''s Inspection now shows "missing Welding"');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the check needs a job and a day

select pg_temp.sign_in(pg_temp.priya());
-- 'weld' is Aaron's from today+30 (his Welding is valid from then): checked for today, it says when.
select results_eq(format('select problem, kind_name, valid_from, message from public.scheduling_check_assignment(%L, %L)', pg_temp.job('weld'), pg_temp.today()),
  format('values (%L::text, %L::text, %L::date, %L::text)', 'not_yet_valid', 'Welding', pg_temp.today() + 30,
         'Welding isn''t valid until ' || pg_temp.words(pg_temp.today() + 30)),
  'checked for a day before the cert is valid: not_yet_valid, with the day it starts');
select results_eq(format('select problem, message from public.scheduling_check_assignment(%L, %L)', pg_temp.gr_job(1342), pg_temp.today()),
  $$values ('not_assigned'::text, 'This job isn''t on the schedule.'::text)$$, 'an open job with no assignment: not_assigned');
select throws_ok(format('select * from public.scheduling_check_assignment(%L, null)', pg_temp.job('hyd')),
  '22004', 'A day is needed to check the schedule.', 'no day: refused');
select pg_temp.sign_out();
select throws_ok(format('select * from public.scheduling_check_assignment(%L, %L)', pg_temp.job('hyd'), pg_temp.today()),
  '42501', 'Sign in to check the schedule.', 'nobody signed in: refused');

-- ---------------------------------------------------------------- "today" is the shop's date, never current_date

-- Move Grand River to a time zone whose date differs from UTC's right now. Kiritimati is UTC+14
-- (a day ahead from 10:00 UTC), Pago Pago UTC-11 (a day behind until 11:00 UTC): one always differs.
update public.clients set time_zone = case
    when (now() at time zone 'Pacific/Kiritimati')::date <> (now() at time zone 'UTC')::date then 'Pacific/Kiritimati'
    else 'Pacific/Pago_Pago' end
where id = 'd1000000-0000-4000-8000-000000000000';
update shop_day set d = (select (now() at time zone time_zone)::date from public.clients where id = 'd1000000-0000-4000-8000-000000000000');
select isnt(pg_temp.today(), (now() at time zone 'UTC')::date, 'the shop''s date now differs from UTC''s');
select pg_temp.sign_in(pg_temp.priya());
select is(public.foundation_client_today(), pg_temp.today(), 'foundation_client_today() is the shop''s date');
select throws_ok(pg_temp.assign(pg_temp.gr_job(1342), pg_temp.marcus(), pg_temp.today() - 1), '23514',
  'Choose today or a later day.', 'the shop''s yesterday is refused, whatever UTC says');
select lives_ok(pg_temp.assign(pg_temp.gr_job(1342), pg_temp.marcus(), pg_temp.today()),
  'the shop''s today is allowed, whatever UTC says');
select pg_temp.sign_out();

select * from finish();
rollback;
