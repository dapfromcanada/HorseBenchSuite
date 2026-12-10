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
  (select e.id from public.customer_equipment e join public.customer_sites s on s.id=e.site_id where s.name='Main barn' and e.name='Milk pump #2') as pump2,
  (select id from public.job_types where client_id='d1000000-0000-4000-8000-000000000000' and archived_at is null order by name limit 1) as jt,
  (select name from public.job_types where client_id='d1000000-0000-4000-8000-000000000000' and archived_at is null order by name limit 1) as jt_name,
  (select id from public.job_types where client_id='d2000000-0000-4000-8000-000000000000' limit 1) as other_jt,
  (select id from public.customer_sites where client_id='d2000000-0000-4000-8000-000000000000' limit 1) as other_site,
  (select id from public.customers where client_id='d2000000-0000-4000-8000-000000000000' limit 1) as other_cust,
  (select id from public.jobs where client_id='d1000000-0000-4000-8000-000000000000' and status='open' order by number limit 1) as open_job,
  (select id from public.jobs where client_id='d1000000-0000-4000-8000-000000000000' and status='scheduled' order by number limit 1) as sched_job,
  (select id from public.jobs where client_id='d1000000-0000-4000-8000-000000000000' and status='done' order by number limit 1) as done_job,
  (select id from public.jobs where client_id='d2000000-0000-4000-8000-000000000000' limit 1) as other_job,
  (select count(*) from public.jobs where client_id='d1000000-0000-4000-8000-000000000000') as gr_jobs,
  (select count(*) from public.jobs where client_id='d2000000-0000-4000-8000-000000000000') as os_jobs,
  (select max(number) from public.jobs where client_id='d1000000-0000-4000-8000-000000000000') as gr_max,
  (select next_number from public.job_numbers where client_id='d1000000-0000-4000-8000-000000000000') as gr_next;
grant select on ids to authenticated, anon;
select 'ids: ' || row_to_json(ids)::text from ids;

-- ---- Seed facts (as postgres) ----
select pg_temp.expect_rows('Seed: Grand River highest job number is 1360', $q$select gr_max from ids$q$, 1360);
select pg_temp.expect_rows('Seed: next job number is 1361', $q$select gr_next from ids$q$, 1361);
select pg_temp.expect_rows('Seed: Other Shop has 5 jobs', $q$select os_jobs from ids$q$, 5);
select pg_temp.expect_rows('Seed: there is an open, a scheduled and a done job', $q$select (open_job is not null)::int + (sched_job is not null)::int + (done_job is not null)::int from ids$q$, 3);

-- ---- As Priya (office, Grand River) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_rows('New job gets number 1361', $q$with i as (insert into public.jobs (customer_id, site_id, equipment_id, job_type_id, description) select ppd, barn, pump2, jt, 'probe job' from ids returning number) select number from i$q$, 1361);
select pg_temp.expect_rows('Next job gets 1362 (no gap)', $q$with i as (insert into public.jobs (customer_id, site_id, job_type_id, description) select ppd, barn, jt, 'probe job 2' from ids returning number) select number from i$q$, 1362);
select pg_temp.expect_refused('Office cannot choose the job number', $q$insert into public.jobs (number, customer_id, site_id, job_type_id, description) select 9999, ppd, barn, jt, 'x' from ids$q$);
select pg_temp.expect_refused('Office cannot create a job as done', $q$insert into public.jobs (status, customer_id, site_id, job_type_id, description) select 'done', ppd, barn, jt, 'x' from ids$q$);
select pg_temp.expect_refused('Office cannot set status directly', $q$update public.jobs set status='done', done_on=current_date, labour_minutes=10 where id=(select open_job from ids)$q$);
select pg_temp.expect_refused('Office cannot set status to scheduled directly', $q$update public.jobs set status='scheduled' where id=(select open_job from ids)$q$);
select pg_temp.expect_refused('Office cannot change a job number', $q$update public.jobs set number=number+5000 where id=(select open_job from ids)$q$);
select pg_temp.expect_refused('Jobs cannot be deleted', $q$delete from public.jobs where id=(select open_job from ids)$q$);
select pg_temp.expect_refused('Done job cannot be changed', $q$update public.jobs set description='changed' where id=(select done_job from ids)$q$);
select pg_temp.expect_refused('Scheduled job cannot be cancelled here', $q$select public.jobs_cancel((select sched_job from ids), 'probe')$q$);
select public.jobs_cancel((select open_job from ids), 'probe reason');
select pg_temp.expect_text('Open job can be cancelled, reason kept', $q$select status || ':' || cancel_reason from public.jobs where id=(select open_job from ids)$q$, 'cancelled:probe reason');
select pg_temp.expect_refused('Cancelled job cannot be changed', $q$update public.jobs set description='changed' where id=(select open_job from ids)$q$);
select pg_temp.expect_refused('Job at another business''s site refused', $q$insert into public.jobs (customer_id, site_id, job_type_id, description) select other_cust, other_site, jt, 'x' from ids$q$);
select pg_temp.expect_refused('Job with another business''s job type refused', $q$insert into public.jobs (customer_id, site_id, job_type_id, description) select ppd, barn, other_jt, 'x' from ids where other_jt is not null$q$);
select pg_temp.expect_refused('Site that is not the customer''s refused', $q$insert into public.jobs (customer_id, site_id, job_type_id, description) select (select id from public.customers where name='Brant Valley Pumps'), barn, jt, 'x' from ids$q$);
select pg_temp.expect_refused('Empty description refused', $q$insert into public.jobs (customer_id, site_id, job_type_id, description) select ppd, barn, jt, '   ' from ids$q$);
select pg_temp.expect_refused('Next number below the highest refused', $q$update public.job_numbers set next_number=100$q$);
select pg_temp.expect_refused('Next number of 0 refused', $q$update public.job_numbers set next_number=0$q$);
select pg_temp.expect_refused('Next number row cannot be removed', $q$delete from public.job_numbers$q$);
select pg_temp.expect_refused('Job types cannot be deleted', $q$delete from public.job_types where id=(select jt from ids)$q$);
select pg_temp.expect_refused('Job type name taken, other case', $q$insert into public.job_types (name) select upper(jt_name) from ids$q$);
select pg_temp.expect_refused('Customer with jobs cannot be deleted', $q$delete from public.customers where id=(select ppd from ids)$q$);
select pg_temp.expect_rows('Office sees no Other Shop jobs', $q$select count(*) from public.jobs where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop job types', $q$select count(*) from public.job_types where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop job numbers or type certs', $q$select (select count(*) from public.job_numbers where client_id='d2000000-0000-4000-8000-000000000000') + (select count(*) from public.job_type_certifications where client_id='d2000000-0000-4000-8000-000000000000')$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop rows in jobs views', $q$select (select count(*) from public.jobs_job_v1 v where v.id=(select other_job from ids)) + (select count(*) from public.jobs_job_type_v1 v where v.id=(select other_jt from ids))$q$, 0);
select pg_temp.expect_rows('Office: update of Other Shop job changes 0 rows', $q$with u as (update public.jobs set description='hacked' where client_id='d2000000-0000-4000-8000-000000000000' returning 1) select count(*) from u$q$, 0);
select pg_temp.expect_refused('Office cannot cancel an Other Shop job', $q$select public.jobs_cancel((select other_job from ids), 'x')$q$);
-- Archive the job type, then it can't be used for a new job.
update public.job_types set archived_at=now() where id=(select jt from ids);
select pg_temp.expect_refused('Archived job type cannot be used', $q$insert into public.jobs (customer_id, site_id, job_type_id, description) select ppd, barn, jt, 'x' from ids$q$);
reset role;

-- ---- As Marcus (tech, Grand River) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select pg_temp.expect_rows('Tech can read Grand River jobs (seed + 2 probe jobs)', $q$select count(*) - (select gr_jobs from ids) from public.jobs$q$, 2);
select pg_temp.expect_refused('Tech cannot create a job', $q$insert into public.jobs (customer_id, site_id, job_type_id, description) select ppd, barn, (select id from public.job_types where archived_at is null limit 1), 'x' from ids$q$);
select pg_temp.expect_refused('Tech cannot edit a job', $q$update public.jobs set description='tech edit' where id=(select sched_job from ids)$q$);
select pg_temp.expect_refused('Tech cannot cancel a job', $q$select public.jobs_cancel((select id from public.jobs where status='open' limit 1), 'x')$q$);
select pg_temp.expect_refused('Tech cannot add a job type', $q$insert into public.job_types (name) values ('Tech type')$q$);
select pg_temp.expect_refused('Tech cannot change the next number', $q$update public.job_numbers set next_number=next_number+10$q$);
reset role;

-- ---- As Olive (owner, Other Shop) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d2000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select pg_temp.expect_rows('Other Shop owner sees exactly its 5 jobs', $q$select count(*) from public.jobs$q$, 5);
select pg_temp.expect_rows('Other Shop owner sees no Grand River jobs in the view', $q$select count(*) - 5 from public.jobs_job_v1$q$, 0);
select pg_temp.expect_refused('Other Shop owner cannot cancel a Grand River job', $q$select public.jobs_cancel((select sched_job from ids), 'x')$q$);
reset role;

-- ---- Anonymous ----
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
-- Refused or 0 rows both pass; any row seen is a failure.
select pg_temp.expect_none('Anonymous sees no jobs', $q$select count(*) from public.jobs$q$);
select pg_temp.expect_refused('Anonymous cannot add a job', $q$insert into public.jobs (customer_id, site_id, job_type_id, description) select ppd, barn, jt, 'x' from ids$q$);
reset role;

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;
