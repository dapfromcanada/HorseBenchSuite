-- Mark scheduled, unscheduled and done (modules/jobs/SPEC.md "Tests": Status, the slice (h) part):
-- open -> scheduled only with a valid assignment; scheduled -> open only once the assignment is
-- gone; mark done needs a valid assignment, the time worked, a done date that isn't in the future,
-- the right person, and the assigned person certified on the done date (every problem named).
-- Dates are the shop's own date (Grand River's time zone), never current_date (UTC).
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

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

-- The shop's own date, computed by hand here (not by the function under test).
create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;
-- "Dec 7, 2026", as the messages write dates (GUI_Standards.md).
create function pg_temp.said(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

-- UNTIL FOUNDATION HAS IT: foundation_client_today() and foundation_client_today(client_id), made
-- here only if they don't exist, behaving as foundation's (20261208100000_client_today.sql): the
-- no-argument form refuses our side (postgres, service_role), which is who runs inside a security
-- definer function. So a definer function that forgets to pass the business fails here too.
do $stand_in$
begin
  if to_regprocedure('public.foundation_client_today(uuid)') is null then
    create function public.foundation_client_today(client_id uuid) returns date language sql stable set search_path = '' as $f$
      select (now() at time zone c.time_zone)::date from public.clients c where c.id = foundation_client_today.client_id
    $f$;
    grant execute on function public.foundation_client_today(uuid) to authenticated;
  end if;
  if to_regprocedure('public.foundation_client_today()') is null then
    create function public.foundation_client_today() returns date language plpgsql stable set search_path = '' as $f$
    begin
      if current_user in ('postgres', 'service_role') then
        raise exception 'Our side has no business of its own: use foundation_client_today(client_id).' using errcode = '22023';
      end if;
      return public.foundation_client_today(public.foundation_current_client_id());
    end $f$;
    grant execute on function public.foundation_client_today() to authenticated;
  end if;
end
$stand_in$;

-- UNTIL SCHEDULING HAS THEM: scheduling_assignment_v1 and scheduling_check_assignment(job_id,
-- on_day), the shapes agreed by mail (2026-12-06-jobs-seam-proposal.md), over a stand-in table.
-- Made here only if scheduling's aren't there; rolled back. pg_temp.assign / pg_temp.unassign use
-- scheduling_assign / scheduling_unassign when they exist, else the stand-in table plus jobs'
-- own functions (what scheduling's do inside).
create temp table real_scheduling as select to_regclass('public.scheduling_assignment_v1') is not null as yes;
grant select on real_scheduling to public;
do $stand_in$
begin
  if not (select yes from real_scheduling) then
    create table public.jobs_test_assignments (job_id uuid primary key, user_id uuid not null, work_on date not null);
    grant select, insert, delete on public.jobs_test_assignments to authenticated;
    create function public.scheduling_check_assignment(job_id uuid, on_day date)
    returns table (kind_id uuid, kind_name text, problem text, expires_on date, valid_from date,
                   user_id uuid, person_name text, message text)
    language plpgsql stable set search_path = '' as $f$
    declare a public.jobs_test_assignments;
    begin
      select * into a from public.jobs_test_assignments x where x.job_id = scheduling_check_assignment.job_id;
      if not found then
        return query select null::uuid, null::text, 'not_assigned'::text, null::date, null::date,
                            null::uuid, null::text, 'This job isn''t on the schedule.'::text;
        return;
      end if;
      return query select m.kind_id, m.kind_name, m.problem, m.expires_on, null::date, a.user_id,
                          (select u.full_name from public.users u where u.id = a.user_id), null::text
        from public.people_missing_certifications(a.user_id,
        (select coalesce(array_agg(c.kind_id), '{}') from public.jobs j
         join public.job_type_certifications c on c.job_type_id = j.job_type_id
         where j.id = scheduling_check_assignment.job_id), on_day) m;
    end $f$;
    grant execute on function public.scheduling_check_assignment(uuid, date) to authenticated;
    create view public.scheduling_assignment_v1 as
      select a.job_id, a.user_id, u.full_name as person_name, a.work_on, null::time as start_time,
             null::integer as expected_minutes, '{}'::text[] as problems
      from public.jobs_test_assignments a join public.users u on u.id = a.user_id;
    grant select on public.scheduling_assignment_v1 to authenticated;
  end if;
end
$stand_in$;

create function pg_temp.assign(job uuid, who uuid, day date) returns void language plpgsql as $$
begin
  if (select yes from real_scheduling) then
    execute 'select public.scheduling_assign($1, $2, $3, null, null)' using job, who, day;
  else
    execute 'insert into public.jobs_test_assignments values ($1, $2, $3)' using job, who, day;
    perform public.jobs_mark_scheduled(job);
  end if;
end $$;
create function pg_temp.unassign(job uuid) returns void language plpgsql as $$
begin
  if (select yes from real_scheduling) then
    execute 'select public.scheduling_unassign($1)' using job;
  else
    execute 'delete from public.jobs_test_assignments where job_id = $1' using job;
    perform public.jobs_mark_unscheduled(job);
  end if;
end $$;

-- Two new Hydraulic pump rebuild jobs (needs Hydraulics repair and Lockout/tagout; Tom holds
-- both, his Lockout/tagout until today + 7), made the Job form's way as Priya.
create temp table t_jobs (k text primary key, id uuid);
grant select, insert on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Marks test ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs select right(description, 1), id from x;
select pg_temp.sign_out();

create function pg_temp.done(k text, day text, minutes text, note text) returns text language sql as $$
  select format('select public.jobs_mark_done(%L, %s, %s, %s)', pg_temp.j(k), day, minutes, note)
$$;

-- ---------------------------------------------------------------- mark scheduled / unscheduled

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('a')),
                 '23514', 'This job has no valid assignment, so it can''t be scheduled.',
                 'open -> scheduled with no assignment is refused');
select throws_ok(pg_temp.done('a', 'pg_temp.shop_today()', '60', 'null'),
                 '23514', 'Schedule this job before marking it done.', 'an open job can''t be marked done');
select lives_ok(format('select pg_temp.assign(%L, %L, pg_temp.shop_today())', pg_temp.j('a'), 'd1000000-0000-4000-8000-000000000005'),
                'Priya schedules job a for Tom today');
select is((select status from public.jobs where id = pg_temp.j('a')), 'scheduled', 'job a is scheduled');
select lives_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('a')),
                'marking an already scheduled job scheduled again (a move) is fine');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('a')),
                 '23514', 'Take the job off the schedule first.', 'scheduled -> open while still assigned is refused');
select lives_ok(format('select pg_temp.unassign(%L)', pg_temp.j('a')), 'Priya takes job a off the schedule');
select is((select status from public.jobs where id = pg_temp.j('a')), 'open', 'job a is open again');
select lives_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('a')), 'unscheduling an open job does nothing');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('b')),
                 '23514', 'This job has no valid assignment, so it can''t be scheduled.', 'job b has none either');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', gen_random_uuid()),
                 '42501', 'This record belongs to another business.', 'a job id that isn''t ours is refused');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('a')),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t mark a job scheduled');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('a')),
                 '42501', 'Only an admin or office staff can change jobs.', 'nor unscheduled');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- mark done: the details

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format('select pg_temp.assign(%L, %L, pg_temp.shop_today())', pg_temp.j('a'), 'd1000000-0000-4000-8000-000000000005'),
                'job a is scheduled for Tom today again');
select lives_ok(format('select pg_temp.assign(%L, %L, pg_temp.shop_today())', pg_temp.j('b'), 'd1000000-0000-4000-8000-000000000005'),
                'job b is scheduled for Tom today too');
select throws_ok(pg_temp.done('a', 'pg_temp.shop_today()', 'null', 'null'),
                 '23514', 'Add the time worked.', 'no time worked is refused');
select throws_ok(pg_temp.done('a', 'pg_temp.shop_today()', '-5', 'null'),
                 '23514', 'Add the time worked.', 'a negative time worked is refused');
select throws_ok(pg_temp.done('a', 'null', '60', 'null'),
                 '23514', 'Choose the done date.', 'no done date is refused');
select throws_ok(pg_temp.done('a', 'pg_temp.shop_today() + 1', '60', 'null'),
                 '23514', 'The done date can''t be in the future.', 'tomorrow (the shop''s tomorrow) is refused');
select is((select status from public.jobs where id = pg_temp.j('a')), 'scheduled', 'job a is still scheduled');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- who marks done

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, not assigned
select throws_ok(pg_temp.done('a', 'pg_temp.shop_today()', '60', 'null'),
                 '42501', 'Only the person assigned, an admin or office staff can mark this job done.',
                 'a tech can''t mark done a job assigned to someone else');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop's admin
select throws_ok(pg_temp.done('a', 'pg_temp.shop_today()', '60', 'null'),
                 '42501', 'This record belongs to another business.', 'another business can''t mark it done');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- certified on the done date

-- Tom's Lockout/tagout ended yesterday (set as our side; people's own rules are people's tests).
update public.person_certifications pc set expires_on = pg_temp.shop_today() - 1
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
select throws_ok(pg_temp.done('a', 'pg_temp.shop_today()', '60', 'null'),
                 '23514', format('Tom Kowalczyk''s Lockout/tagout expired on %s. This job can''t be marked done for that day.',
                                 pg_temp.said(pg_temp.shop_today() - 1)),
                 'Tom''s Lockout/tagout expired before the done date: refused, naming the cert and its date');
select lives_ok(pg_temp.done('a', 'pg_temp.shop_today() - 1', '60', 'null'),
                'yesterday (its last valid day) is fine');
select pg_temp.sign_out();
select is((select done_on from public.jobs where id = pg_temp.j('a')), pg_temp.shop_today() - 1, 'job a done yesterday');

-- Both of Tom's certs ended yesterday: every problem is named, in kind-name order.
update public.person_certifications pc set expires_on = pg_temp.shop_today() - 1
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Hydraulics repair' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(pg_temp.done('b', 'pg_temp.shop_today()', '60', 'null'),
                 '23514', format('Tom Kowalczyk''s Hydraulics repair expired on %s and Lockout/tagout expired on %s. This job can''t be marked done for that day.',
                                 pg_temp.said(pg_temp.shop_today() - 1), pg_temp.said(pg_temp.shop_today() - 1)),
                 'two problems: both named in one message');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- done: what's saved

-- Back to the seed's dates, then Tom marks job b done himself.
update public.person_certifications pc set expires_on = pg_temp.shop_today() + 300
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Hydraulics repair' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
update public.person_certifications pc set expires_on = pg_temp.shop_today() + 7
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
select lives_ok(pg_temp.done('b', 'pg_temp.shop_today()', '150', '''  Seals replaced, tested.  '''),
                'Tom marks his own job b done today, 150 minutes');
select pg_temp.sign_out();
select results_eq(format('select status, done_on, labour_minutes, done_note, done_by from public.jobs where id = %L', pg_temp.j('b')),
                  format($$values ('done'::text, %L::date, 150, 'Seals replaced, tested.'::text, 'd1000000-0000-4000-8000-000000000005'::uuid)$$, pg_temp.shop_today()),
                  'job b: done today, 150 minutes, the note trimmed, done by Tom');
select is((select count(*) from public.audit_log where table_name = 'jobs' and row_id = pg_temp.j('b')::text
           and actor_user_id = 'd1000000-0000-4000-8000-000000000005'), 1::bigint,
          'the audit log names Tom for the done');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');  -- Dana
select throws_ok(pg_temp.done('b', 'pg_temp.shop_today()', '60', 'null'),
                 '23514', 'This job is done and can''t be changed.', 'a done job can''t be marked done again');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('b')),
                 '23514', 'This job is done and can''t be changed.', 'nor scheduled');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('b')),
                 '23514', 'This job is done and can''t be changed.', 'nor unscheduled');
select throws_ok(format('select public.jobs_mark_done(%L, pg_temp.shop_today(), 60, null)',
                        (select id from public.jobs where number = 1061 and client_id = 'd1000000-0000-4000-8000-000000000000')),
                 '23514', 'This job is cancelled and can''t be changed.', 'a cancelled job (seed 1061) can''t be marked done');
select pg_temp.sign_out();

select * from finish();
rollback;
