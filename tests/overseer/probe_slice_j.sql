-- Overseer's own probes of slice (j): tablet state view and seeded out jobs. Everything rolls back.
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

-- ==== slice (j) probes: jobs_my_checkout_state_v1, seeded out jobs ====
create temp table oj as
select j.number, j.id as job_id, j.client_id, c.id as checkout_id, c.user_id
from public.jobs j join public.job_checkouts c on c.job_id = j.id and c.state = 'out'
where (j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number in (1350, 1351))
   or (j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.number = 1004);
grant select on oj to authenticated, anon;

select pg_temp.expect_rows('seed: 3 jobs out (1350, 1351, 1004)', $q$select count(*) from oj$q$, 3);
select pg_temp.expect_rows('seed: out jobs have status checked_out', $q$select count(*) from public.jobs where id in (select job_id from oj) and status = 'checked_out'$q$, 3);
select pg_temp.expect_rows('seed: 1350 and 1351 are out to two different people', $q$select count(distinct user_id) from oj where number in (1350,1351)$q$, 2);

-- each person's expected count of own checkouts, all states
create temp table mine as select user_id, count(*) as n from public.job_checkouts group by user_id;
grant select on mine to authenticated, anon;

-- ---- Aaron (1350's tech) ----
select set_config('probe.aaron', (select user_id::text from oj where number = 1350), false);
select set_config('probe.sofia', (select user_id::text from oj where number = 1351), false);
select set_config('probe.otto', (select user_id::text from oj where number = 1004), false);

set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.aaron'), 'role', 'authenticated')::text, true);
select pg_temp.expect_rows('Aaron sees exactly his own check-outs', $q$select count(*) from public.jobs_my_checkout_state_v1$q$, (select n from mine where user_id = current_setting('probe.aaron')::uuid));
select pg_temp.expect_rows('Aaron sees 1350 as out', $q$select count(*) from public.jobs_my_checkout_state_v1 where checkout_id = (select checkout_id from oj where number=1350) and state='out'$q$, 1);
select pg_temp.expect_rows('Aaron does not see Sofia''s 1351', $q$select count(*) from public.jobs_my_checkout_state_v1 where checkout_id = (select checkout_id from oj where number=1351)$q$, 0);
select pg_temp.expect_rows('Aaron does not see Other Shop''s 1004', $q$select count(*) from public.jobs_my_checkout_state_v1 where checkout_id = (select checkout_id from oj where number=1004)$q$, 0);
select pg_temp.expect_refused('Aaron cannot write to the state view', $q$update public.jobs_my_checkout_state_v1 set state='checked_in'$q$);
select pg_temp.expect_refused('Aaron cannot recall (office only)', $q$select public.scheduling_recall((select job_id from oj where number=1350), 'probe')$q$);
reset role;

-- ---- Priya (office) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_rows('Priya''s state view has only her own check-outs', $q$select count(*) from public.jobs_my_checkout_state_v1$q$, coalesce((select n from mine where user_id='d1000000-0000-4000-8000-000000000002'), 0));
select pg_temp.expect_refused('seeded out job 1351 is frozen: unassign refused', $q$select public.scheduling_unassign((select job_id from oj where number=1351))$q$);
select pg_temp.expect_refused('seeded out job 1351: blank recall refused', $q$select public.scheduling_recall((select job_id from oj where number=1351), '  ')$q$);
select pg_temp.expect_refused('Priya cannot recall Other Shop''s 1004', $q$select public.scheduling_recall((select job_id from oj where number=1004), 'probe')$q$);
select public.scheduling_recall((select job_id from oj where number=1350), 'Customer moved the visit');
select pg_temp.expect_text('after recall, 1350 is scheduled again', $q$select status::text from public.jobs where id=(select job_id from oj where number=1350)$q$, 'scheduled');
reset role;

-- ---- Aaron sees the recall ----
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.aaron'), 'role', 'authenticated')::text, true);
select pg_temp.expect_text('Aaron''s tablet learns of the recall', $q$select state || '|' || recall_reason from public.jobs_my_checkout_state_v1 where checkout_id=(select checkout_id from oj where number=1350)$q$, 'recalled|Customer moved the visit');
select pg_temp.expect_text('recalled_on is the shop''s own date', $q$select (recalled_on = (select today from ids))::text from public.jobs_my_checkout_state_v1 where checkout_id=(select checkout_id from oj where number=1350)$q$, 'true');
reset role;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.sofia'), 'role', 'authenticated')::text, true);
select pg_temp.expect_rows('Sofia does not see Aaron''s recalled 1350', $q$select count(*) from public.jobs_my_checkout_state_v1 where checkout_id=(select checkout_id from oj where number=1350)$q$, 0);
reset role;

-- ---- Other Shop ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d2000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select pg_temp.expect_rows('Olive sees no Grand River check-out states', $q$select count(*) from public.jobs_my_checkout_state_v1 where job_id in (select job_id from oj where number in (1350,1351))$q$, 0);
select pg_temp.expect_refused('Olive cannot recall Grand River''s 1351', $q$select public.scheduling_recall((select job_id from oj where number=1351), 'probe')$q$);
reset role;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', current_setting('probe.otto'), 'role', 'authenticated')::text, true);
select pg_temp.expect_rows('Otto sees his own 1004 as out', $q$select count(*) from public.jobs_my_checkout_state_v1 where checkout_id=(select checkout_id from oj where number=1004) and state='out'$q$, 1);
select pg_temp.expect_rows('Otto sees nothing of Grand River', $q$select count(*) from public.jobs_my_checkout_state_v1 where job_id in (select job_id from oj where number in (1350,1351))$q$, 0);
reset role;

-- ---- Anonymous ----
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.expect_none('Anonymous sees no check-out states', $q$select count(*) from public.jobs_my_checkout_state_v1$q$);
reset role;

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;
