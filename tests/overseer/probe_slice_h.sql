-- Overseer's own probes of slice (g): jobs. Everything rolls back.
\set ON_ERROR_STOP off
\pset tuples_only on
begin;

create temp table probe_result (n serial, check_name text, ok boolean, detail text);
grant all on probe_result to authenticated, anon;
grant usage on sequence probe_result_n_seq to authenticated, anon;

create or replace function pg_temp.expect_refused(label text, sql text) returns void language plpgsql as $$
begin
  begin
    execute sql;
    insert into probe_result (check_name, ok, detail) values (label, false, 'NOT refused');
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, true, sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_rows(label text, sql text, want bigint) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got = want, format('got %s, want %s', got, want));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_text(label text, sql text, want text) returns void language plpgsql as $$
declare got text;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got is not distinct from want, format('got %s | want %s', got, want));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_none(label text, sql text) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got = 0, format('got %s rows', got));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, true, 'refused: ' || sqlerrm);
  end;
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

create temp table ids as
select
  (select id from public.customers where client_id='d1000000-0000-4000-8000-000000000000' and name='Paris Plains Dairy') as ppd,
  (select s.id from public.customer_sites s join public.customers c on c.id=s.customer_id where c.name='Paris Plains Dairy' and s.name='Main barn') as barn,
  (select id from public.job_types where client_id='d1000000-0000-4000-8000-000000000000' and name='Hydraulic pump rebuild') as hpr,
  (select id from public.jobs where client_id='d1000000-0000-4000-8000-000000000000' and status='done' order by number limit 1) as done_job,
  (select id from public.jobs where client_id='d2000000-0000-4000-8000-000000000000' and status='scheduled' limit 1) as other_sched,
  (select pc.id from public.person_certifications pc join public.certification_kinds k on k.id=pc.kind_id where pc.user_id='d1000000-0000-4000-8000-000000000005' and k.name='Lockout/tagout') as tom_lot,
  (select count(*) from public.assignments) as all_assign,
  (select count(*) from public.jobs where status in ('scheduled','checked_out','done')) as sched_done_jobs,
  (select count(*) from public.jobs j where status in ('open','cancelled') and exists (select 1 from public.assignments a where a.job_id=j.id)) as open_with_assign,
  (select count(*) from public.assignments where client_id='d2000000-0000-4000-8000-000000000000') as os_assign,
  (select count(*) from public.assignments where client_id='d1000000-0000-4000-8000-000000000000') as gr_assign,
  (select time_zone from public.clients where id='d1000000-0000-4000-8000-000000000000') as gr_zone,
  public.foundation_client_today('d1000000-0000-4000-8000-000000000000') as today;
grant select on ids to authenticated, anon;
select 'ids: ' || row_to_json(ids)::text from ids;

-- A fresh open Hydraulic pump rebuild job, made by whoever is signed in.
create or replace function pg_temp.new_job() returns uuid language sql as $f$
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select ppd, barn, hpr, 'probe job' from ids returning id
$f$;
create temp table pj (k text primary key, id uuid);
grant all on pj to authenticated, anon;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---- Seed facts (as postgres) ----
select pg_temp.expect_rows('Seed: 346 assignments', $q$select all_assign from ids$q$, 346);
select pg_temp.expect_rows('Seed: every scheduled, out or done job has one', $q$select all_assign - sched_done_jobs from ids$q$, 0);
select pg_temp.expect_rows('Seed: no open or cancelled job has one', $q$select open_with_assign from ids$q$, 0);
select pg_temp.expect_rows('Seed: Other Shop has assignments too', $q$select (os_assign > 0)::int from ids$q$, 1);
select pg_temp.expect_text('Seed: today is the shop''s date, by hand', $q$select (today = (now() at time zone gr_zone)::date)::text from ids$q$, 'true');

-- ---- As Priya (office, Grand River) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
insert into pj select 'a', pg_temp.new_job();
insert into pj select 'b', pg_temp.new_job();
insert into pj select 'c', pg_temp.new_job();
insert into pj select 'd', pg_temp.new_job();
insert into pj select 'e', pg_temp.new_job();

-- Since slice 5.2 (certifications warn, never block: Derek 2026-12-19, slice 5.2 approved 2026-12-20)
-- 4a and 4b save, and the live check names each problem.
select public.scheduling_assign((select id from pj where k='a'), 'd1000000-0000-4000-8000-000000000008', (select today+2 from ids));
select pg_temp.expect_rows('4a: Jordan saved; the check names Hydraulics repair and Lockout/tagout',
  $q$select count(distinct kind_name) from public.scheduling_check_assignment((select id from pj where k='a'), (select today+2 from ids)) where person_name='Jordan Price' and kind_name in ('Hydraulics repair','Lockout/tagout')$q$, 2);
select public.scheduling_assign((select id from pj where k='a'), 'd1000000-0000-4000-8000-000000000005', (select today+10 from ids));
select pg_temp.expect_rows('4b: Tom today+10 saved; the check names the expired Lockout/tagout',
  $q$select count(*) from public.scheduling_check_assignment((select id from pj where k='a'), (select today+10 from ids)) where person_name='Tom Kowalczyk' and kind_name='Lockout/tagout' and problem='expired'$q$, 1);
select public.scheduling_assign((select id from pj where k='a'), 'd1000000-0000-4000-8000-000000000005', (select today+7 from ids));
select pg_temp.expect_text('Tom today+7 (last valid day) allowed, job scheduled', $q$select (select status from public.jobs where id=(select id from pj where k='a')) || ':' || (select work_on - (select today from ids) from public.assignments where job_id=(select id from pj where k='a'))$q$, 'scheduled:7');
select pg_temp.expect_refused('Past day refused', $q$select public.scheduling_assign((select id from pj where k='b'), 'd1000000-0000-4000-8000-000000000005', (select today-1 from ids))$q$);
select pg_temp.expect_text('Today allowed (Tom, today)',
  $q$select (public.scheduling_assign((select id from pj where k='b'), 'd1000000-0000-4000-8000-000000000005', (select today from ids)) is not null)::text$q$, 'true');
select pg_temp.expect_refused('Other Shop person refused without a name',
  $q$do $d$ begin perform public.scheduling_assign((select id from pj where k='c'), 'd2000000-0000-4000-8000-000000000002', (select today+2 from ids)); exception when others then if sqlerrm not like '%Otto%' then raise exception 'ok: %', sqlerrm; else raise notice 'NAMED OTTO: %', sqlerrm; end if; end $d$$q$);
select pg_temp.expect_refused('Done job cannot be scheduled', $q$select public.scheduling_assign((select done_job from ids), 'd1000000-0000-4000-8000-000000000005', (select today+2 from ids))$q$);
select pg_temp.expect_refused('Other Shop job cannot be scheduled', $q$select public.scheduling_assign((select other_sched from ids), 'd1000000-0000-4000-8000-000000000005', (select today+2 from ids))$q$);
select pg_temp.expect_refused('Direct insert into assignments refused', $q$insert into public.assignments (job_id, user_id, work_on) select id, 'd1000000-0000-4000-8000-000000000008', (select today+2 from ids) from pj where k='c'$q$);
select pg_temp.expect_refused('Direct switch to an uncertified person refused', $q$update public.assignments set user_id='d1000000-0000-4000-8000-000000000008' where job_id=(select id from pj where k='a')$q$);
select pg_temp.expect_refused('Direct delete of an assignment refused', $q$delete from public.assignments where job_id=(select id from pj where k='a')$q$);
select pg_temp.expect_refused('Status cannot be set to scheduled without an assignment', $q$select public.jobs_mark_scheduled((select id from pj where k='c'))$q$);
select pg_temp.expect_refused('Mark done on an unscheduled job refused', $q$select public.jobs_mark_done((select id from pj where k='c'), (select today from ids), 60, 'x')$q$);
select pg_temp.expect_refused('Mark done in the future refused', $q$select public.jobs_mark_done((select id from pj where k='a'), (select today+1 from ids), 60, 'x')$q$);
select pg_temp.expect_rows('Office sees no Other Shop assignments', $q$select count(*) from public.assignments where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop rows in the view', $q$select count(*) from public.scheduling_assignment_v1 where job_id=(select other_sched from ids)$q$, 0);
select pg_temp.expect_rows('Who can do: Jordan not offered for today+2', $q$select count(*) from public.scheduling_who_can_do((select id from pj where k='c'), (select today+2 from ids)) where user_id='d1000000-0000-4000-8000-000000000008'$q$, 0);
select pg_temp.expect_rows('Who can do: Otto never offered', $q$select count(*) from public.scheduling_who_can_do((select id from pj where k='c'), (select today+2 from ids)) where user_id='d2000000-0000-4000-8000-000000000002'$q$, 0);
select pg_temp.expect_rows('Who can do: Tom offered for today+2', $q$select count(*) from public.scheduling_who_can_do((select id from pj where k='c'), (select today+2 from ids)) where user_id='d1000000-0000-4000-8000-000000000005'$q$, 1);
reset role;

-- ---- Live problems: shorten Tom's Lockout/tagout (as postgres) after scheduling ----
update public.person_certifications set expires_on = (select today+3 from ids) where id = (select tom_lot from ids);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_rows('Live: view shows a problem for Tom on today+7', $q$select count(*) from public.scheduling_assignment_v1 where job_id=(select id from pj where k='a') and cardinality(problems) > 0$q$, 1);
select pg_temp.expect_rows('Live: check_assignment names the expired cert', $q$select count(*) from public.scheduling_check_assignment((select id from pj where k='a'), (select today+7 from ids)) where problem='expired' and kind_name='Lockout/tagout'$q$, 1);
reset role;
-- Expired yesterday: marking job b (Tom, today) done is allowed since slice 5.2 (certifications
-- warn, never block: Derek 2026-12-19, slice 5.2 approved 2026-12-20), and the warning naming
-- the expired cert is saved on the job.
update public.person_certifications set expires_on = (select today-1 from ids) where id = (select tom_lot from ids);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select public.jobs_mark_done((select id from pj where k='b'), (select today from ids), 60, 'probe');
select pg_temp.expect_text('Mark done with an expired cert: done, done_by Tom',
  $q$select status || ':' || done_by::text from public.jobs where id=(select id from pj where k='b')$q$, 'done:d1000000-0000-4000-8000-000000000005');
-- Audit D1/D5 (Derek 2026-12-24): the job keeps only the unnamed warning; the name goes to
-- job_cert_warnings, read only by an admin, the person and the certifications permission.
select pg_temp.expect_rows('Mark done saved the unnamed warning on the job',
  $q$select count(*) from public.jobs where id=(select id from pj where k='b') and array_to_string(done_warnings, ' ') like '%Nobody on this work order holds Lockout/tagout on%' and array_to_string(done_warnings, ' ') not like '%Tom Kowalczyk%'$q$, 1);
reset role;
select pg_temp.expect_rows('Mark done kept the named warning in job_cert_warnings, naming Tom',
  $q$select count(*) from public.job_cert_warnings where job_id=(select id from pj where k='b') and source='mark_done' and user_id='d1000000-0000-4000-8000-000000000005' and message like '%Lockout/tagout%'$q$, 1);
-- Restore: the live problem goes away.
update public.person_certifications set expires_on = (select today+7 from ids) where id = (select tom_lot from ids);
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_rows('Live: problem gone after restore', $q$select count(*) from public.scheduling_check_assignment((select id from pj where k='a'), (select today+7 from ids))$q$, 0);
select pg_temp.expect_refused('Done job cannot be taken off the schedule', $q$select public.scheduling_unassign((select id from pj where k='b'))$q$);
-- Unassign and cancel.
select public.scheduling_assign((select id from pj where k='d'), 'd1000000-0000-4000-8000-000000000005', (select today+2 from ids));
select public.scheduling_unassign((select id from pj where k='d'));
select pg_temp.expect_text('Unassign: job open, no assignment', $q$select status || ':' || (select count(*) from public.assignments where job_id=(select id from pj where k='d')) from public.jobs where id=(select id from pj where k='d')$q$, 'open:0');
select public.scheduling_assign((select id from pj where k='e'), 'd1000000-0000-4000-8000-000000000005', (select today+2 from ids));
select public.scheduling_cancel_job((select id from pj where k='e'), 'probe cancel');
select pg_temp.expect_text('Cancel scheduled job: cancelled, assignment removed', $q$select status || ':' || (select count(*) from public.assignments where job_id=(select id from pj where k='e')) from public.jobs where id=(select id from pj where k='e')$q$, 'cancelled:0');
reset role;
-- Clear Priya's claims too: since foundation 0.14.0 a request carrying an app user's claims counts
-- as that user even as postgres, so the setup below must run with no claims (as our side).
select set_config('request.jwt.claims', '', true);

-- ---- Time zone: the shop's date, not UTC's ----
-- Kiritimati is UTC+14 and Pago Pago UTC-11: at any moment at least one is on another date than UTC.
update public.clients set time_zone='Pacific/Kiritimati' where id='d1000000-0000-4000-8000-000000000000';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_refused('Kiritimati: the shop''s yesterday is refused', $q$select public.scheduling_assign((select id from pj where k='c'), 'd1000000-0000-4000-8000-000000000005', (now() at time zone 'Pacific/Kiritimati')::date - 1)$q$);
select pg_temp.expect_text('Kiritimati: the shop''s today is allowed', $q$select (public.scheduling_assign((select id from pj where k='c'), 'd1000000-0000-4000-8000-000000000005', (now() at time zone 'Pacific/Kiritimati')::date) is not null)::text$q$, 'true');
select public.scheduling_unassign((select id from pj where k='c'));
reset role;
select set_config('request.jwt.claims', '', true);
update public.clients set time_zone='Pacific/Pago_Pago' where id='d1000000-0000-4000-8000-000000000000';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_refused('Pago Pago: the shop''s yesterday is refused', $q$select public.scheduling_assign((select id from pj where k='c'), 'd1000000-0000-4000-8000-000000000005', (now() at time zone 'Pacific/Pago_Pago')::date - 1)$q$);
select pg_temp.expect_text('Pago Pago: the shop''s today is allowed', $q$select (public.scheduling_assign((select id from pj where k='c'), 'd1000000-0000-4000-8000-000000000005', (now() at time zone 'Pacific/Pago_Pago')::date) is not null)::text$q$, 'true');
reset role;
select set_config('request.jwt.claims', '', true);
update public.clients set time_zone=(select gr_zone from ids) where id='d1000000-0000-4000-8000-000000000000';

-- ---- As Marcus (tech) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select pg_temp.expect_refused('Tech cannot assign', $q$select public.scheduling_assign((select id from public.jobs where status='open' limit 1), 'd1000000-0000-4000-8000-000000000003', (select today+2 from ids))$q$);
select pg_temp.expect_refused('Tech cannot unassign', $q$select public.scheduling_unassign((select id from pj where k='a'))$q$);
select pg_temp.expect_refused('Tech cannot cancel a scheduled job', $q$select public.scheduling_cancel_job((select id from pj where k='a'), 'x')$q$);
select pg_temp.expect_refused('Tech cannot write assignments directly', $q$update public.assignments set work_on=work_on+1 where job_id=(select id from pj where k='a')$q$);
select pg_temp.expect_refused('Tech cannot mark someone else''s job done', $q$select public.jobs_mark_done((select id from pj where k='c'), (select today from ids), 30, 'x')$q$);
select pg_temp.expect_rows('Tech sees no Other Shop assignments', $q$select count(*) from public.scheduling_assignment_v1 where job_id=(select other_sched from ids)$q$, 0);
reset role;

-- ---- As Olive (owner, Other Shop) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d2000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select pg_temp.expect_rows('Other Shop sees exactly its own assignments', $q$select count(*) - (select os_assign from ids) from public.assignments$q$, 0);
select pg_temp.expect_rows('Other Shop sees no Grand River rows in the view', $q$select count(*) from public.scheduling_assignment_v1 where job_id in (select id from pj)$q$, 0);
select pg_temp.expect_refused('Other Shop cannot unassign a Grand River job', $q$select public.scheduling_unassign((select id from pj where k='a'))$q$);
select pg_temp.expect_rows('Other Shop check of a Grand River job says not_assigned', $q$select count(*) from public.scheduling_check_assignment((select id from pj where k='a'), (select today+7 from ids)) where problem='not_assigned'$q$, 1);
reset role;

-- ---- Anonymous ----
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.expect_none('Anonymous sees no assignments', $q$select count(*) from public.assignments$q$);
select pg_temp.expect_refused('Anonymous cannot assign', $q$select public.scheduling_assign((select id from pj where k='c'), 'd1000000-0000-4000-8000-000000000005', (select today+2 from ids))$q$);
reset role;

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;
