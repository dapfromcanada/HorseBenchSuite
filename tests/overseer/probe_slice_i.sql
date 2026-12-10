-- Overseer's own probes of slice (i): field work. Everything rolls back.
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
  'd1000000-0000-4000-8000-000000000000'::uuid as gr,
  'd2000000-0000-4000-8000-000000000000'::uuid as os,
  (select id from public.customers where client_id='d1000000-0000-4000-8000-000000000000' and name='Paris Plains Dairy') as ppd,
  (select s.id from public.customer_sites s join public.customers c on c.id=s.customer_id where c.name='Paris Plains Dairy' and s.name='Main barn') as barn,
  (select id from public.job_types where client_id='d1000000-0000-4000-8000-000000000000' and name='Hydraulic pump rebuild') as hpr,
  public.foundation_client_today('d1000000-0000-4000-8000-000000000000') as today;
grant select on ids to authenticated, anon;

create or replace function pg_temp.new_job() returns uuid language sql as $f$
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select ppd, barn, hpr, 'probe job' from ids returning id
$f$;
create temp table pj (k text primary key, id uuid);
create temp table co (k text primary key, id uuid);
create temp table u (k text primary key, id uuid default gen_random_uuid());
insert into u (k) values ('ci1'),('ci2'),('ci3'),('ci4'),('t1'),('t2'),('n1'),('p1'),('p2'),('t3'),('t4'),('cx');
grant all on pj, co, u to authenticated, anon;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Build a check-in body. who = user id in the body.
create or replace function pg_temp.body(ci text, cok text, done date, who uuid, client uuid, items jsonb) returns jsonb language sql as $f$
  select jsonb_build_object('id', (select id from u where k=ci), 'checkout_id', (select id from co where k=cok),
    'client_id', client, 'user_id', who, 'done_on', done) || items
$f$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---- Seed facts (as postgres) ----
select pg_temp.expect_rows('Seed: Grand River has field-work check-outs', $q$select (count(*) > 0)::int from public.job_checkouts where client_id=(select gr from ids)$q$, 1);
select pg_temp.expect_rows('Seed: Other Shop has field-work check-outs', $q$select (count(*) > 0)::int from public.job_checkouts where client_id=(select os from ids)$q$, 1);
select pg_temp.expect_rows('Seed: exactly the 3 seeded jobs out', $q$select count(*) from public.jobs where status='checked_out'$q$, 3);
select pg_temp.expect_rows('Seed: one out check-out per out job', $q$select count(*) from public.job_checkouts c join public.jobs j on j.id=c.job_id where c.state='out' and j.status='checked_out'$q$, 3);
select pg_temp.expect_rows('Seed: every check-in item on its check-out''s business', $q$select count(*) from public.job_time_entries t join public.job_checkins c on c.id=t.checkin_id where c.client_id<>t.client_id$q$, 0);

-- ---- Priya (office): four jobs, scheduled to Tom today (b, c, d) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
insert into pj select k, pg_temp.new_job() from (values ('a'),('b'),('c'),('d')) v(k);
select public.scheduling_assign((select id from pj where k=x), 'd1000000-0000-4000-8000-000000000005', (select today from ids)) from (values ('a'),('b'),('c'),('d')) v(x);
select pg_temp.expect_refused('Office cannot take out a job (not assigned to them)', $q$select public.jobs_check_out((select id from pj where k='a'), 'dev-p')$q$);
reset role;

-- ---- Jordan (tech, not assigned) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000008","role":"authenticated"}', true);
select pg_temp.expect_refused('Another tech cannot take out Tom''s job', $q$select public.jobs_check_out((select id from pj where k='a'), 'dev-j')$q$);
reset role;

-- ---- Olive (Other Shop) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d2000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select pg_temp.expect_refused('Other Shop cannot take out a Grand River job', $q$select public.jobs_check_out((select id from pj where k='a'), 'dev-o')$q$);
reset role;

-- ---- Tom (assigned, certified today) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000005","role":"authenticated"}', true);
select pg_temp.expect_refused('Blank device id refused', $q$select public.jobs_check_out((select id from pj where k='a'), '  ')$q$);
insert into co select 'a', (public.jobs_check_out((select id from pj where k='a'), 'dev-t')->>'checkout_id')::uuid;
insert into co select 'b', (public.jobs_check_out((select id from pj where k='b'), 'dev-t')->>'checkout_id')::uuid;
insert into co select 'c', (public.jobs_check_out((select id from pj where k='c'), 'dev-t')->>'checkout_id')::uuid;
select pg_temp.expect_rows('Three check-outs made', $q$select count(*) from co where id is not null$q$, 3);
select pg_temp.expect_text('Job is checked_out', $q$select status from public.jobs where id=(select id from pj where k='a')$q$, 'checked_out');
select pg_temp.expect_refused('Second check-out of the same job refused', $q$select public.jobs_check_out((select id from pj where k='a'), 'dev-2')$q$);
select pg_temp.expect_refused('Tech cannot write time entries directly', $q$insert into public.job_time_entries (id, client_id, job_id, user_id, work_on, minutes) select gen_random_uuid(), gr, (select id from pj where k='a'), 'd1000000-0000-4000-8000-000000000005', today, 60 from ids$q$);
select pg_temp.expect_refused('Tech cannot change a check-out directly', $q$update public.job_checkouts set state='checked_in' where id=(select id from co where k='a') returning 1$q$);
select pg_temp.expect_refused('Tech cannot mark a checked-out job done online', $q$select public.jobs_mark_done((select id from pj where k='a'), (select today from ids), 60, 'x')$q$);
-- Photo in storage: own folder ok, the other business's folder refused
select pg_temp.expect_rows('Tom uploads a photo in his own folder', $q$with i as (insert into storage.objects (bucket_id, name) select 'job-photos', format('%s/%s/%s.jpg', gr, (select id from pj where k='a'), (select id from u where k='p1')) from ids returning 1) select count(*) from i$q$, 1);
select pg_temp.expect_refused('Tom cannot upload into Other Shop''s folder', $q$insert into storage.objects (bucket_id, name) select 'job-photos', format('%s/x/%s.jpg', os, gen_random_uuid()) from ids$q$);
select pg_temp.expect_none('Tom cannot delete his own photo', $q$with d as (delete from storage.objects where name like (select gr::text from ids) || '/%' returning 1) select count(*) from d$q$);
-- Spoofed check-ins
select pg_temp.expect_refused('Check-in with another business''s client_id refused', $q$select public.jobs_check_in(pg_temp.body('cx','a',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select os from ids),'{}'))$q$);
select pg_temp.expect_refused('Check-in naming another person refused', $q$select public.jobs_check_in(pg_temp.body('cx','a',(select today from ids),'d1000000-0000-4000-8000-000000000008',(select gr from ids),'{}'))$q$);
select pg_temp.expect_refused('Check-in listing a photo not uploaded refused', $q$select public.jobs_check_in(pg_temp.body('cx','a',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids), jsonb_build_object('photos', jsonb_build_array(jsonb_build_object('id',(select id from u where k='p2'))))))$q$);
select pg_temp.expect_rows('Refused check-ins saved nothing', $q$select count(*) from public.job_checkins where id=(select id from u where k='cx')$q$, 0);
select pg_temp.expect_refused('Check-in with 0 minutes refused', $q$select public.jobs_check_in(pg_temp.body('cx','a',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids), jsonb_build_object('time_entries', jsonb_build_array(jsonb_build_object('id',(select id from u where k='t3'),'minutes',0)))))$q$);
select pg_temp.expect_refused('Check-in with negative minutes refused', $q$select public.jobs_check_in(pg_temp.body('cx','a',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids), jsonb_build_object('time_entries', jsonb_build_array(jsonb_build_object('id',(select id from u where k='t3'),'minutes',-60)))))$q$);
-- The good one: job a, 120 + 90 min, a note, the photo
select pg_temp.expect_text('Valid check-in is applied', $q$select public.jobs_check_in(pg_temp.body('ci1','a',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids),
  jsonb_build_object('time_entries', jsonb_build_array(jsonb_build_object('id',(select id from u where k='t1'),'minutes',120), jsonb_build_object('id',(select id from u where k='t2'),'minutes',90)),
                     'notes', jsonb_build_array(jsonb_build_object('id',(select id from u where k='n1'),'body','Replaced shaft seal')),
                     'photos', jsonb_build_array(jsonb_build_object('id',(select id from u where k='p1'))))))->>'outcome'$q$, 'applied');
select pg_temp.expect_text('Job a done, 210 min, by Tom', $q$select status||' '||labour_minutes||' '||done_by from public.jobs where id=(select id from pj where k='a')$q$, 'done 210 d1000000-0000-4000-8000-000000000005');
select pg_temp.expect_text('Same check-in again: same answer', $q$select public.jobs_check_in(pg_temp.body('ci1','a',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids),
  jsonb_build_object('time_entries', jsonb_build_array(jsonb_build_object('id',(select id from u where k='t1'),'minutes',120), jsonb_build_object('id',(select id from u where k='t2'),'minutes',90)))))->>'outcome'$q$, 'applied');
select pg_temp.expect_text('Retry under a new check-in id: needs review, not applied twice', $q$select public.jobs_check_in(pg_temp.body('ci2','a',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids),
  jsonb_build_object('time_entries', jsonb_build_array(jsonb_build_object('id',(select id from u where k='t1'),'minutes',120), jsonb_build_object('id',(select id from u where k='t2'),'minutes',90)))))->>'outcome'$q$, 'needs_review');
select pg_temp.expect_rows('Still exactly 2 time entries on job a', $q$select count(*) from public.job_time_entries where job_id=(select id from pj where k='a')$q$, 2);
select pg_temp.expect_rows('Still exactly 1 note and 1 photo on job a', $q$select (select count(*) from public.job_notes where job_id=(select id from pj where k='a')) + (select count(*) from public.job_photos where job_id=(select id from pj where k='a'))$q$, 2);
select pg_temp.expect_rows('Job a labour still 210', $q$select labour_minutes from public.jobs where id=(select id from pj where k='a')$q$, 210);
-- Future done day on job b: saved, needs review, job unchanged
select pg_temp.expect_text('Done day in the future: needs review', $q$select public.jobs_check_in(pg_temp.body('ci3','b',(select today+1 from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids),
  jsonb_build_object('time_entries', jsonb_build_array(jsonb_build_object('id',(select id from u where k='t3'),'minutes',45)))))->>'problems'$q$, '["The done day (' || to_char((select today+1 from ids), 'Mon FMDD, YYYY') || ') is outside the time this job was out."]');
select pg_temp.expect_text('Job b still checked_out, no labour', $q$select status||' '||coalesce(labour_minutes::text,'null') from public.jobs where id=(select id from pj where k='b')$q$, 'checked_out null');
select pg_temp.expect_rows('Job b''s needs-review time entry is kept', $q$select count(*) from public.job_time_entries where id=(select id from u where k='t3')$q$, 1);
select pg_temp.expect_refused('Tech cannot recall', $q$select public.scheduling_recall((select id from pj where k='b'), 'x')$q$);
select pg_temp.expect_refused('Tech cannot call jobs_mark_recalled directly', $q$select public.jobs_mark_recalled((select id from pj where k='b'), 'x')$q$);
select pg_temp.expect_refused('Tech cannot review field work', $q$select public.jobs_review_field_work((select id from u where k='ci3'), 'x')$q$);
reset role;

-- ---- Priya: frozen while out; recall; review ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_refused('Out: move refused', $q$select public.scheduling_assign((select id from pj where k='b'), 'd1000000-0000-4000-8000-000000000005', (select today+1 from ids))$q$);
select pg_temp.expect_refused('Out: take off schedule refused', $q$select public.scheduling_unassign((select id from pj where k='b'))$q$);
select pg_temp.expect_refused('Out: cancel refused', $q$select public.scheduling_cancel_job((select id from pj where k='b'), 'x')$q$);
select pg_temp.expect_refused('Out: jobs_cancel refused', $q$select public.jobs_cancel((select id from pj where k='b'), 'x')$q$);
select pg_temp.expect_refused('Out: mark done online refused', $q$select public.jobs_mark_done((select id from pj where k='b'), (select today from ids), 60, 'x')$q$);
select pg_temp.expect_refused('Out: edit description refused', $q$update public.jobs set description='changed' where id=(select id from pj where k='b') returning 1$q$);
select pg_temp.expect_refused('Out: direct status change to scheduled refused', $q$update public.jobs set status='scheduled' where id=(select id from pj where k='b') returning 1$q$);
select pg_temp.expect_refused('Recall without a reason refused', $q$select public.scheduling_recall((select id from pj where k='b'), '  ')$q$);
select pg_temp.expect_refused('Office calling jobs_mark_recalled directly with no reason refused', $q$select public.jobs_mark_recalled((select id from pj where k='c'), null)$q$);
select public.scheduling_recall((select id from pj where k='b'), 'probe recall');
select pg_temp.expect_text('Recalled job is scheduled again, same person', $q$select j.status||' '||a.user_id from public.jobs j join public.assignments a on a.job_id=j.id where j.id=(select id from pj where k='b')$q$, 'scheduled d1000000-0000-4000-8000-000000000005');
select pg_temp.expect_refused('Recall of a job not out refused', $q$select public.scheduling_recall((select id from pj where k='b'), 'again')$q$);
select pg_temp.expect_refused('Review of an applied check-in refused', $q$select public.jobs_review_field_work((select id from u where k='ci1'), 'x')$q$);
select public.jobs_review_field_work((select id from u where k='ci3'), 'seen');
select pg_temp.expect_refused('Review twice refused', $q$select public.jobs_review_field_work((select id from u where k='ci3'), 'again')$q$);
select pg_temp.expect_text('Review did not change job b', $q$select status from public.jobs where id=(select id from pj where k='b')$q$, 'scheduled');
reset role;

-- ---- Tom: work arrives after the recall ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000005","role":"authenticated"}', true);
select pg_temp.expect_text('Work after recall: needs review', $q$select public.jobs_check_in(pg_temp.body('ci4','b',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids),
  jsonb_build_object('time_entries', jsonb_build_array(jsonb_build_object('id',(select id from u where k='t4'),'minutes',30)))))->>'outcome'$q$, 'needs_review');
select pg_temp.expect_rows('Work after recall names the recall', $q$select count(*) from public.job_checkins where id=(select id from u where k='ci4') and problems[1] like 'This job was recalled on %'$q$, 1);
select pg_temp.expect_text('Job b still scheduled after late work', $q$select status from public.jobs where id=(select id from pj where k='b')$q$, 'scheduled');
reset role;

-- ---- Olive (Other Shop) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d2000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select pg_temp.expect_refused('Other Shop cannot check in on a Grand River check-out', $q$select public.jobs_check_in(pg_temp.body('cx','c',(select today from ids),'d2000000-0000-4000-8000-000000000001',(select os from ids),'{}'))$q$);
select pg_temp.expect_refused('Other Shop cannot recall a Grand River job', $q$select public.scheduling_recall((select id from pj where k='c'), 'x')$q$);
select pg_temp.expect_refused('Other Shop cannot review a Grand River check-in', $q$select public.jobs_review_field_work((select id from u where k='ci4'), 'x')$q$);
select pg_temp.expect_rows('Other Shop sees no Grand River field work rows', $q$select (select count(*) from public.job_checkouts where client_id=(select gr from ids)) + (select count(*) from public.job_checkins where client_id=(select gr from ids)) + (select count(*) from public.job_time_entries where client_id=(select gr from ids)) + (select count(*) from public.job_notes where client_id=(select gr from ids)) + (select count(*) from public.job_photos where client_id=(select gr from ids))$q$, 0);
select pg_temp.expect_rows('Other Shop sees no Grand River views rows', $q$select (select count(*) from public.jobs_checkout_v1 where job_id in (select id from pj)) + (select count(*) from public.jobs_field_work_v1 where job_id in (select id from pj))$q$, 0);
select pg_temp.expect_rows('Other Shop sees no Grand River photo files', $q$select count(*) from storage.objects where name like (select gr::text from ids) || '/%'$q$, 0);
reset role;

-- ---- Anonymous ----
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.expect_refused('Anonymous cannot check in', $q$select public.jobs_check_in(pg_temp.body('cx','c',(select today from ids),'d1000000-0000-4000-8000-000000000005',(select gr from ids),'{}'))$q$);
select pg_temp.expect_none('Anonymous sees no check-outs', $q$select count(*) from public.job_checkouts$q$);
select pg_temp.expect_none('Anonymous sees no photo files', $q$select count(*) from storage.objects where bucket_id='job-photos'$q$);
reset role;

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;