-- Overseer's kept probe of the Phase 4/5 outside audit fixes (audit 2026-12-24, D12): one or more
-- break-it checks for each fixed finding D1, D2, D3, D5, D6, D9, and the "our side" actions a shop
-- caller must never do (the auditor's p10). Built from the auditor's p4 to p10, 2026-12-26.
-- Each check states the answer of the FIXED behaviour; a FAIL means a fix came undone.
-- Decisions behind the answers (docs/DECISIONS.md, Derek 2026-12-24): certifications warn, never
-- block, and the warning is kept; a named warning is read only by an admin, the person named and
-- the certifications permission; every change an AI agent makes needs a person; "Admin is god"
-- (an admin may enter their own certifications). Run on a fresh seed, on a test slot. Everything
-- rolls back.
\set ON_ERROR_STOP off
\pset tuples_only on
\pset format unaligned
begin;

create temp table probe_result (n serial, check_name text, ok boolean, detail text);
grant all on probe_result to authenticated, anon;
grant usage on sequence probe_result_n_seq to authenticated, anon;

-- Refused counts only if the database refused it: a missing function, table or column, or a typo,
-- means the probe is out of date, and fails.
create or replace function pg_temp.expect_refused(label text, sql text) returns void language plpgsql as $$
begin
  begin
    execute sql;
    insert into probe_result (check_name, ok, detail) values (label, false, 'NOT refused');
  exception when undefined_function or undefined_table or undefined_column or syntax_error or ambiguous_function then
    insert into probe_result (check_name, ok, detail) values (label, false, 'probe out of date: ' || sqlerrm);
  when others then
    insert into probe_result (check_name, ok, detail) values (label, true, sqlerrm);
  end;
end $$;
-- Refused with these words (case ignored).
create or replace function pg_temp.expect_error(label text, sql text, words text) returns void language plpgsql as $$
begin
  begin
    execute sql;
    insert into probe_result (check_name, ok, detail) values (label, false, 'NOT refused');
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, position(lower(words) in lower(sqlerrm)) > 0,
      case when position(lower(words) in lower(sqlerrm)) > 0 then sqlerrm else format('refused, but with "%s", want "%s"', sqlerrm, words) end);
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
create or replace function pg_temp.expect_some(label text, sql text) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got > 0, format('got %s, want > 0', got));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
-- A setup step: runs, or is recorded as a FAIL (so one broken step can't stop the whole probe).
create or replace function pg_temp.expect_runs(label text, sql text) returns void language plpgsql as $$
begin
  begin
    execute sql;
    insert into probe_result (check_name, ok, detail) values (label, true, 'ran');
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
end $$;
-- The same person's token with the agent mark (as the AI service sends it).
create or replace function pg_temp.as_agent(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated',
                     'app_metadata', json_build_object('hbs_agent', true))::text, true);
end $$;
-- Our side (postgres, no token), for setup writes.
create or replace function pg_temp.as_us() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '', true);
end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
end $$;

-- People (seed): GR = Grand River d1..00, OS = Other Shop d2..00.
--   Dana d1..01 admin, Priya d1..02 office, Marcus d1..03, Sofia d1..04, Tom d1..05 techs;
--   Olive d2..01 admin, Otto d2..02 tech.

-- Seed things, found by name and number (the seed's own ids are not fixed).
create temp table k (key text primary key, id uuid);
grant all on k to authenticated, anon;
create or replace function pg_temp.k(key text) returns uuid language sql stable as $$ select id from k where k.key = $1 $$;
insert into k
select 'job1347', id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and number = 1347 union all
select 'wo1347_1', w.id from public.work_orders w join public.jobs j on j.id = w.job_id where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347 and w.number = 1 union all
select 'wo1347_2', w.id from public.work_orders w join public.jobs j on j.id = w.job_id where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347 and w.number = 2 union all
select 'job1352', id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and number = 1352 union all
select 'wo1352_2', w.id from public.work_orders w join public.jobs j on j.id = w.job_id where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1352 and w.number = 2 union all
select 'job1354', id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and number = 1354 union all
select 'wo_cancelled', w.id from public.work_orders w join public.jobs j on j.id = w.job_id where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1061 and w.number = 1 and w.status = 'cancelled' union all
select 'shop', id from public.inventory_locations where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Shop' union all
select 'item', (select id from public.inventory_items where client_id = 'd1000000-0000-4000-8000-000000000000' and not archived order by part_number limit 1) union all
select 'lockout', id from public.certification_kinds where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Lockout/tagout' union all
select 'welding', id from public.certification_kinds where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Welding';
create temp table day as select public.foundation_client_today('d1000000-0000-4000-8000-000000000000') as today;
grant select on day to authenticated, anon;
create or replace function pg_temp.today() returns date language sql stable as $$ select today from day $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

select pg_temp.expect_rows('Setup: the 11 seed things are found', $q$select count(id) from k$q$, 11);

-- ================================================================== D3: an agent makes no change
-- (Derek 2026-12-24: "All changes AI makes need to be OK'd by us.") Each is refused with
-- "A person has to do this."

select pg_temp.as_agent('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_rows('D3 setup: Dana''s agent token is not a person', $q$select count(*) where not public.foundation_caller_is_person()$q$, 1);
select pg_temp.expect_error('D3: Dana''s agent can''t let techs see sale prices (role permission)',
  $q$select public.foundation_set_role_permission('tech', 'see_sale_prices', true)$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Dana''s agent can''t give Tom billing',
  $q$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'billing', true)$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Dana''s agent can''t give Tom see_cost',
  $q$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'see_cost', true)$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Dana''s agent can''t make Tom an owner',
  $q$select public.foundation_set_person_role('d1000000-0000-4000-8000-000000000005', 'owner')$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Dana''s agent can''t turn Priya off',
  $q$select public.foundation_set_person_status('d1000000-0000-4000-8000-000000000002', 'disabled')$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Dana''s agent can''t enter Dana''s own certification',
  $q$insert into public.person_certifications (user_id, kind_id, issued_on) values ('d1000000-0000-4000-8000-000000000001', pg_temp.k('welding'), pg_temp.today())$q$,
  'A person has to do this');
reset role;

select pg_temp.as_agent('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_some('D3 setup: Priya''s agent reads quote documents (so the delete below has rows)',
  $q$select count(*) from public.money_quote_documents$q$);
select pg_temp.expect_refused('D3: Priya''s agent can''t delete quote documents',
  $q$do $x$ declare n int; begin delete from public.money_quote_documents; get diagnostics n = row_count;
       if n = 0 then raise exception 'nothing deleted'; end if; end $x$$q$);
select pg_temp.expect_error('D3: Priya''s agent can''t take quote numbers',
  $q$select public.money_take_quote_number('d1000000-0000-4000-8000-000000000000')$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Priya''s agent can''t edit a job',
  $q$update public.jobs set description = 'Agent edit' where id = pg_temp.k('job1352')$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Priya''s agent can''t mark a work order done',
  $q$select public.jobs_mark_work_order_done(pg_temp.k('wo1347_1'))$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Priya''s agent can''t schedule a job',
  $q$select public.scheduling_assign(pg_temp.k('job1347'), 'd1000000-0000-4000-8000-000000000004', pg_temp.today() + 3, null, null)$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Priya''s agent can''t receive stock',
  $q$insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('item'), 'receive', 1, pg_temp.k('shop'))$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Priya''s agent can''t enter Tom''s certification',
  $q$insert into public.person_certifications (user_id, kind_id, issued_on) values ('d1000000-0000-4000-8000-000000000005', pg_temp.k('welding'), pg_temp.today())$q$,
  'A person has to do this');
reset role;

select pg_temp.as_agent('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_error('D3: Tom''s agent can''t check out job 1354 to a tablet',
  $q$select public.jobs_check_out(pg_temp.k('job1354'), 'probe-agent')$q$, 'A person has to do this');
select pg_temp.expect_error('D3: Tom''s agent can''t mark job 1354 done',
  $q$select public.jobs_mark_done(pg_temp.k('job1354'), pg_temp.today(), 30, null)$q$, 'A person has to do this');
reset role;

select pg_temp.expect_rows('D3: after the agents, Tom is still a tech, Priya still active, no permission rows added',
  $q$select count(*) from public.users u where (u.id = 'd1000000-0000-4000-8000-000000000005' and u.role = 'tech')
       or (u.id = 'd1000000-0000-4000-8000-000000000002' and u.status = 'active')$q$, 2);
select pg_temp.expect_rows('D3: no person permission was switched on for Tom',
  $q$select count(*) from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000005' and is_on$q$, 0);

-- A person still can (so the refusals above are about the agent mark).
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_rows('D3: Dana herself (a person) can still switch a permission',
  $q$select count(*) from (select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'billing', false)) x$q$, 1);
reset role;

-- ================================================================== D1 and D5: certification warnings
-- Set up like jobs' cert_saved_warnings test: Priya makes job A (Hydraulic pump rebuild: Hydraulics
-- repair and Lockout/tagout) for Tom today, and job D (Inspection) with a work order "Nobody yet"
-- that needs Lockout/tagout today and has nobody on it. Then Tom's Lockout/tagout ends yesterday.

select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_runs('D1 setup: Priya makes jobs A and D', $q$
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Probe D1 ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  cross join (values ('A', 'Hydraulic pump rebuild'), ('D', 'Inspection')) g (k, type_name)
  join public.job_types t on t.client_id = c.client_id and t.name = g.type_name
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into k select 'job_' || right(description, 1), id from x$q$);
select pg_temp.expect_runs('D1 setup: Priya schedules A and D for Tom today',
  $q$select public.scheduling_assign(pg_temp.k(j), 'd1000000-0000-4000-8000-000000000005', pg_temp.today(), null, null) from (values ('job_A'), ('job_D')) v (j)$q$);
select pg_temp.expect_runs('D1 setup: Priya adds work order "Nobody yet" (Lockout/tagout, today) to D',
  $q$insert into k values ('wo_nobody', public.jobs_save_work_order(null, pg_temp.k('job_D'), 'Nobody yet', pg_temp.today(), null, null, null, array[pg_temp.k('lockout')]))$q$);
reset role;
insert into k select 'wo_A', id from public.work_orders where job_id = pg_temp.k('job_A') and number = 1;
select pg_temp.as_us();
select pg_temp.expect_runs('Setup (our side): Tom''s Lockout/tagout ended yesterday', $q$update public.person_certifications set expires_on = pg_temp.today() - 1
where user_id = 'd1000000-0000-4000-8000-000000000005' and kind_id = pg_temp.k('lockout')$q$);
select pg_temp.expect_rows('D1 setup: jobs A, D, work order A1 and "Nobody yet" made', $q$select count(id) from k where key in ('job_A', 'job_D', 'wo_A', 'wo_nobody')$q$, 4);

-- D1: a work order needing a certification with nobody on it warns (it was silent).
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_some('D1: a work order needing Lockout/tagout with nobody on it warns (today)',
  $q$select cardinality(public.scheduling_work_order_warnings(pg_temp.k('wo_nobody')))$q$);
select pg_temp.expect_some('D1: seed work order 1347/1 (needs Forklift, nobody, no day) warns',
  $q$select cardinality(public.scheduling_work_order_warnings(pg_temp.k('wo1347_1')))$q$);
reset role;

-- D5: the named reason is for an admin, the person, and the certifications permission only.
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_some('D5: Dana (admin) is told Tom''s problem by name on work order A1',
  $q$select count(*) from unnest(public.scheduling_work_order_warnings(pg_temp.k('wo_A'))) x where x like '%Tom Kowalczyk%'$q$);
reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000003');
set local role authenticated;
select pg_temp.expect_rows('D5: Marcus (tech, not on it) is told no name on work order A1',
  $q$select count(*) from unnest(public.scheduling_work_order_warnings(pg_temp.k('wo_A'))) x where x like '%Tom%' or x like '%can''t do this job%'$q$, 0);
select pg_temp.expect_some('D5: ...but Marcus still gets the warning without a name (not nothing)',
  $q$select cardinality(public.scheduling_work_order_warnings(pg_temp.k('wo_A')))$q$);
select pg_temp.expect_rows('D5: Marcus is told no problem by name on any work order he reads',
  $q$select count(*) from public.work_orders w cross join unnest(public.scheduling_work_order_warnings(w.id)) x
     where x like '%can''t do this job%' or x like '%isn''t an active member%'$q$, 0);
select pg_temp.expect_rows('D5: Marcus reads no one else''s certifications',
  $q$select count(*) from public.person_certifications where user_id <> 'd1000000-0000-4000-8000-000000000003'$q$, 0);
select pg_temp.expect_rows('D5: Marcus reads no saved warnings with names (the seed has one)',
  $q$select count(*) from public.job_cert_warnings$q$, 0);
reset role;
select pg_temp.expect_some('D5 setup: the seed has a saved warning with a name at Grand River',
  $q$select count(*) from public.job_cert_warnings where client_id = 'd1000000-0000-4000-8000-000000000000'$q$);

-- D1: Mark done with a missing certification: allowed, and the warning is kept (unnamed on the
-- job, the name in job_cert_warnings).
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_rows('D1: Tom marks job A done with his Lockout/tagout lapsed: allowed (warn, never block)',
  $q$select count(*) from (select public.jobs_mark_done(pg_temp.k('job_A'), pg_temp.today(), 60, null)) x$q$, 1);
reset role;
select pg_temp.expect_some('D1: job A keeps a warning',
  $q$select coalesce(cardinality(done_warnings), 0) from public.jobs where id = pg_temp.k('job_A') and status = 'done'$q$);
select pg_temp.expect_rows('D5: job A''s kept warning names no one',
  $q$select count(*) from public.jobs j cross join unnest(j.done_warnings) x where j.id = pg_temp.k('job_A') and x like '%Tom%'$q$, 0);
select pg_temp.expect_rows('D1: the warning with the name is kept in job_cert_warnings, for Tom',
  $q$select count(*) from public.job_cert_warnings where job_id = pg_temp.k('job_A') and user_id = 'd1000000-0000-4000-8000-000000000005'$q$, 1);
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_rows('D5: Tom (the person with that name) reads it', $q$select count(*) from public.job_cert_warnings where job_id = pg_temp.k('job_A')$q$, 1);
reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000003');
set local role authenticated;
select pg_temp.expect_rows('D5: Marcus does not', $q$select count(*) from public.job_cert_warnings where job_id = pg_temp.k('job_A')$q$, 0);
reset role;
select pg_temp.as_user('d2000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_rows('D5: Olive (Other Shop admin) does not', $q$select count(*) from public.job_cert_warnings where job_id = pg_temp.k('job_A')$q$, 0);
reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_refused('D1: not even an admin can write a saved warning by hand',
  $q$insert into public.job_cert_warnings (client_id, job_id, source, message) values ('d1000000-0000-4000-8000-000000000000', pg_temp.k('job_A'), 'mark_done', 'Made up.')$q$);
reset role;

-- D1: Mark done on the work order with nobody on it: allowed, warning kept on the work order.
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_rows('D1: Priya marks "Nobody yet" done: allowed',
  $q$select count(*) from (select public.jobs_mark_work_order_done(pg_temp.k('wo_nobody'))) x$q$, 1);
reset role;
select pg_temp.expect_some('D1: the "nobody holds Lockout/tagout" warning is kept on the work order',
  $q$select count(*) from public.work_orders w cross join unnest(w.done_warnings) x where w.id = pg_temp.k('wo_nobody') and w.status = 'done' and x like '%Nobody on this work order holds Lockout/tagout%'$q$);

-- ================================================================== D6: permit cost needs see_cost
-- Tom (tech, no see_cost) on work order 2 of job 1347, which needs its Building permit ($185.00).
select pg_temp.expect_rows('D6 setup: job 1347''s permit is for its work order 2',
  $q$select count(*) from public.job_permit_work_orders where work_order_id = pg_temp.k('wo1347_2')$q$, 1);
select pg_temp.as_us();
select pg_temp.expect_runs('D6 setup (our side): Tom put on work order 1347/2 as supervisor', $q$insert into public.work_order_people (client_id, work_order_id, user_id, role)
values ('d1000000-0000-4000-8000-000000000000', pg_temp.k('wo1347_2'), 'd1000000-0000-4000-8000-000000000005', 'supervisor')$q$);
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_some('D6 setup: Tom, on job 1347''s work order, reads its permit', $q$select count(*) from public.job_permits where job_id = pg_temp.k('job1347')$q$);
select pg_temp.expect_rows('D6: Tom reads no cost on any permit', $q$select count(cost_cents) from public.job_permits$q$, 0);
select pg_temp.expect_rows('D6: Tom reads no permit costs', $q$select count(*) from public.job_permit_costs$q$, 0);
reset role;
-- The auditor's p4: jobs or schedule on for Tom opened the permit cost.
select pg_temp.as_us();
select pg_temp.expect_runs('D6 setup (our side): jobs and schedule on for Tom', $q$insert into public.person_permissions (client_id, user_id, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'jobs', true),
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'schedule', true)$q$);
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_rows('D6: Tom with jobs and schedule on, no see_cost: still no permit cost',
  $q$select (select count(*) from public.job_permit_costs) + (select count(cost_cents) from public.job_permits)$q$, 0);
reset role;
select pg_temp.as_us();
select pg_temp.expect_runs('D6 setup (our side): Tom back to defaults', $q$delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000005'$q$);
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_rows('D6: Priya (see_cost) reads the $185.00', $q$select count(*) from public.job_permit_costs where cost_cents = 18500$q$, 1);
reset role;
select pg_temp.as_us();
select pg_temp.expect_runs('D6 setup (our side): see_cost off for Priya', $q$insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'see_cost', false)
on conflict (client_id, user_id, permission) do update set is_on = false$q$);
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_rows('D6: Priya with see_cost off reads no permit cost', $q$select count(*) from public.job_permit_costs$q$, 0);
reset role;
select pg_temp.as_us();
select pg_temp.expect_runs('D6 setup (our side): Priya back to defaults', $q$delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002' and permission = 'see_cost'$q$);

-- ================================================================== D9: smaller blocks
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_error('D9: Priya can''t put work order 2 of job 1352 on a past day (direct update)',
  $q$update public.work_orders set work_on = pg_temp.today() - 7 where id = pg_temp.k('wo1352_2')$q$, 'Choose today or a later day');
select pg_temp.expect_error('D9: nor make a new work order on a past day',
  $q$select public.jobs_save_work_order(null, pg_temp.k('job1352'), 'Probe past', pg_temp.today() - 1, null, null, null, '{}')$q$, 'Choose today or a later day');
select pg_temp.expect_error('D9: nor schedule a job to a past day',
  $q$select public.scheduling_assign(pg_temp.k('job1347'), 'd1000000-0000-4000-8000-000000000004', pg_temp.today() - 7, null, null)$q$, 'Choose today or a later day');
select pg_temp.expect_error('D9: Priya can''t use parts on a cancelled work order',
  $q$select public.inventory_use_work_order(pg_temp.k('wo_cancelled'), jsonb_build_array(jsonb_build_object('item_id', pg_temp.k('item'), 'qty', 1, 'location_id', pg_temp.k('shop'))))$q$,
  'cancelled');
select pg_temp.expect_error('D9: Priya (office) can''t enter her own certification',
  $q$insert into public.person_certifications (user_id, kind_id, issued_on) values ('d1000000-0000-4000-8000-000000000002', pg_temp.k('welding'), pg_temp.today())$q$,
  'your own certification');
reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_refused('D9: Tom (tech) can''t enter his own certification',
  $q$insert into public.person_certifications (user_id, kind_id, issued_on) values ('d1000000-0000-4000-8000-000000000005', pg_temp.k('welding'), pg_temp.today())$q$);
reset role;
-- "Admin is god" (Derek 2026-12-24): an admin may enter their own, while others are active.
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_rows('D9: Dana (admin) enters her own certification: allowed, and it is audited',
  $q$with i as (insert into public.person_certifications (user_id, kind_id, issued_on) values ('d1000000-0000-4000-8000-000000000001', pg_temp.k('welding'), pg_temp.today()) returning id)
     select count(*) from i$q$, 1);
reset role;
select pg_temp.expect_some('D9: Dana''s own certification is in the audit log under Dana',
  $q$select count(*) from public.audit_log a join public.person_certifications c on c.id::text = a.row_id
     where a.table_name = 'person_certifications' and a.actor_user_id = 'd1000000-0000-4000-8000-000000000001'
       and c.user_id = 'd1000000-0000-4000-8000-000000000001' and c.kind_id = pg_temp.k('welding')$q$);

-- ================================================================== our side only (the auditor's p10)
-- Things only HorseBenchSuite does. Every shop caller is refused: anon, Tom (tech), Dana (admin),
-- Priya's agent token. An update or delete that changes nothing counts as refused only because the
-- check raises on 0 rows. Left out on purpose: ai_suggest_context and ai_approve_all, which an
-- admin may call (the auditor's run: allowed for Dana, as intended).
select pg_temp.as_us();
select pg_temp.expect_runs('Our side setup: one plan overage row to try to read', $q$insert into public.foundation_plan_overages (client_id, people_count, plan_max_people)
values ('d1000000-0000-4000-8000-000000000000', 11, 10)$q$);
-- admin_may: an admin may do it in the app anyway (Dana skips it; the others are still refused).
create temp table ours (n serial, what text, q text, admin_may boolean default false);
grant select on ours to authenticated, anon;
insert into ours (what, q) values
  ('foundation_create_client_rows', $s$select public.foundation_create_client_rows('X', 'America/Toronto', 'starter', gen_random_uuid(), 'x@x.test', 'X')$s$),
  ('foundation_add_invited_user', $s$select public.foundation_add_invited_user('d1000000-0000-4000-8000-000000000000', gen_random_uuid(), 'y@x.test', 'Y', 'owner')$s$),
  ('foundation_turn_module_on (Other Shop)', $s$select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'inventory')$s$),
  ('foundation_turn_module_off', $s$select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory')$s$),
  ('backoffice_directory_write', $s$select public.backoffice_directory_write('add_login', '{"email":"z@x.test"}'::jsonb)$s$),
  ('client_modules update', $s$do $x$ declare n int; begin update public.client_modules set is_on = not is_on; get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('client_modules insert', $s$insert into public.client_modules (client_id, module, is_on) values ('d1000000-0000-4000-8000-000000000000', 'manuals', true)$s$),
  ('clients: change the plan', $s$do $x$ declare n int; begin update public.clients c set plan_code = (select p.code from public.plans p where p.code <> c.plan_code order by p.code limit 1); get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('clients: change the status', $s$do $x$ declare n int; begin update public.clients set status = 'inactive'; get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('plan overages: read', $s$do $x$ begin if (select count(*) from public.foundation_plan_overages) = 0 then raise exception 'sees 0 rows'; end if; end $x$ $s$),
  ('plan overages: insert', $s$insert into public.foundation_plan_overages (client_id, people_count, plan_max_people) values ('d1000000-0000-4000-8000-000000000000', 11, 10)$s$),
  ('foundation_record_plan_overage', $s$select public.foundation_record_plan_overage('d1000000-0000-4000-8000-000000000000', null, null)$s$),
  ('foundation_claim_overages', $s$select public.foundation_claim_overages(5)$s$),
  ('foundation_plan_over_sentence (Other Shop)', $s$select public.foundation_plan_over_sentence('d2000000-0000-4000-8000-000000000000')$s$),
  ('foundation_cancel_invite_refusal', $s$select public.foundation_cancel_invite_refusal('d1000000-0000-4000-8000-000000000000', gen_random_uuid())$s$),
  ('foundation_person_in_business', $s$select public.foundation_person_in_business('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001')$s$),
  ('audit_log insert', $s$insert into public.audit_log (client_id, table_name, action, changes) values ('d1000000-0000-4000-8000-000000000000', 'x', 'INSERT', '{}')$s$),
  ('audit_log delete', $s$do $x$ declare n int; begin delete from public.audit_log; get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('ai_settings: raise the allowance', $s$do $x$ declare n int; begin update public.ai_settings set monthly_allowance_cents = 99999999; get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('agent_log insert', $s$insert into public.agent_log (client_id, user_id, question, kind, status) values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'x', 'ask', 'answered')$s$),
  ('ai_suggestions: approve directly', $s$do $x$ declare n int; begin update public.ai_suggestions set status = 'approved', decided_by = 'd1000000-0000-4000-8000-000000000001', decided_at = now(); get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('ai_hold_query', $s$select public.ai_hold_query('d1000000-0000-4000-8000-000000000001', 'select 1')$s$),
  ('ai_log_question', $s$select public.ai_log_question('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'q', 'answered', null, null, null, null, null, 0, 0)$s$),
  ('ai_catalog read', $s$select * from public.ai_catalog$s$),
  ('person_permissions: direct insert', $s$insert into public.person_permissions (client_id, user_id, permission, is_on) values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'billing', true)$s$),
  ('users: make Tom an owner directly', $s$do $x$ declare n int; begin update public.users set role = 'owner' where id = 'd1000000-0000-4000-8000-000000000005'; get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('users: change own email directly', $s$do $x$ declare n int; begin update public.users set email = 'new@x.test' where id = auth.uid(); get diagnostics n = row_count; if n = 0 then raise exception '0 rows'; end if; end $x$ $s$),
  ('ai_private.query_tickets read', $s$select * from ai_private.query_tickets$s$),
  ('directory.logins read', $s$select * from directory.logins$s$);

-- An admin changes roles (Permissions page); the auditor's run let Dana do this one, as intended.
update ours set admin_may = true where what = 'users: make Tom an owner directly';

-- Every one of them exists (as postgres), so "refused" below can't come from a missing name.
select pg_temp.expect_rows('Our side setup: every function listed exists',
  $q$select count(*) from unnest(array['foundation_create_client_rows', 'foundation_add_invited_user', 'foundation_turn_module_on',
       'foundation_turn_module_off', 'backoffice_directory_write', 'foundation_record_plan_overage', 'foundation_claim_overages',
       'foundation_plan_over_sentence', 'foundation_cancel_invite_refusal', 'foundation_person_in_business', 'ai_hold_query',
       'ai_log_question']) f where not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f)$q$, 0);
select pg_temp.expect_rows('Our side setup: every table listed exists',
  $q$select count(*) from unnest(array['public.client_modules', 'public.clients', 'public.foundation_plan_overages', 'public.audit_log',
       'public.ai_settings', 'public.agent_log', 'public.ai_suggestions', 'public.ai_catalog', 'public.person_permissions', 'public.users',
       'ai_private.query_tickets', 'directory.logins']) t where to_regclass(t) is null$q$, 0);

create or replace function pg_temp.ours(who text) returns void language plpgsql as $f$
declare r record;
begin
  for r in select * from ours where not (admin_may and who = 'Dana') order by n loop
    perform pg_temp.expect_refused('Our side: ' || who || ' refused: ' || r.what, r.q);
  end loop;
end $f$;
grant execute on all functions in schema pg_temp to authenticated, anon;

select pg_temp.as_anon();
set local role anon; select pg_temp.ours('anon'); reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated; select pg_temp.ours('Tom'); reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated; select pg_temp.ours('Dana'); reset role;
select pg_temp.as_agent('d1000000-0000-4000-8000-000000000002');
set local role authenticated; select pg_temp.ours('Priya agent'); reset role;

-- ================================================================== D2: audit rows follow the switches
-- Last, as it switches Priya's money and cost permissions off.
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_some('D2 setup: Priya (office, defaults) reads invoice audit rows',
  $q$select count(*) from public.audit_log where table_name = 'money_invoices'$q$);
select pg_temp.expect_some('D2 setup: and part cost audit rows',
  $q$select count(*) from public.audit_log where table_name = 'inventory_items'$q$);
reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_runs('D2 setup: Dana switches Priya''s billing, quotes, see_cost, see_sale_prices, vendors off',
  $q$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000002', p, false)
     from unnest(array['see_cost', 'see_sale_prices', 'billing', 'quotes', 'vendors']) p$q$);
reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_rows('D2: Priya with billing, quotes, see_cost, see_sale_prices, vendors off: no invoices, payments, quotes',
  $q$select (select count(*) from public.money_invoices) + (select count(*) from public.money_payments) + (select count(*) from public.money_quotes)$q$, 0);
select pg_temp.expect_rows('D2: ...and no audit rows of invoices, payments, quotes, change orders, parts, vendors, vendor costs or permits',
  $q$select count(*) from public.audit_log where table_name in ('money_invoices', 'money_invoice_lines', 'money_payments', 'money_quotes',
       'money_quote_lines', 'money_change_orders', 'money_outside_billing', 'money_outside_costs', 'inventory_items', 'vendors',
       'work_order_vendor_costs', 'job_permits', 'job_permit_costs')$q$, 0);
select pg_temp.expect_rows('D2: ...and no audit row she reads holds a cost, price, amount or total',
  $q$select count(*) from public.audit_log where changes::text ~ '"(cost_cents|actual_cost_cents|price_cents|unit_price_cents|amount_cents|total_cents)": [0-9]'$q$, 0);
select pg_temp.expect_some('D2: ...but still the job and customer audit rows',
  $q$select count(*) from public.audit_log where table_name in ('jobs', 'customers')$q$);
reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_rows('D2: Tom (tech) reads no audit rows at all', $q$select count(*) from public.audit_log$q$, 0);
reset role;
-- The log keeps "(hidden)" or "(hidden, changed)" in place of an account number, never the number.
select pg_temp.expect_some('D2 setup: Grand River has a vendor with an account number',
  $q$select count(*) from public.vendors where client_id = 'd1000000-0000-4000-8000-000000000000' and account_number is not null$q$);
select pg_temp.expect_rows('D2: no audit row keeps a vendor account number (only "(hidden)")',
  $q$select count(*) from public.audit_log where table_name = 'vendors' and changes::text ~ '"account_number": "(?!\(hidden)'$q$, 0);
select pg_temp.expect_rows('D2: no audit row holds any vendor''s actual account number',
  $q$select count(*) from public.audit_log a join public.vendors v on v.id::text = a.row_id
     where a.table_name = 'vendors' and v.account_number is not null and position(v.account_number in a.changes::text) > 0$q$, 0);

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;
