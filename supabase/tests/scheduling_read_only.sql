-- Explore #3 (Derek, 2026-12-28): an office person with "Assign people" off still sees the whole shop
-- schedule, read only, as with it on. The screen part is tests/e2e/scheduling-read-only.spec.ts;
-- here: every row and warning the Schedule reads is the same either way, techs get no more than
-- before, and the database still refuses the change. Rolled back.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
create function pg_temp.dana()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.switch(permission text, is_on boolean) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(pg_temp.dana());
  perform public.foundation_set_person_permission(pg_temp.priya(), permission, is_on);
  perform pg_temp.sign_out();
end $$;

-- Jordan, turned off later, is on a work order that needs no certification: only "isn't an active
-- member" warns about it.
create temp table t (k text primary key, id uuid);
grant select, insert on t to public;
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Read only' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
insert into t select 'wo', public.jobs_save_work_order(null, (select id from t where k = 'job'), 'Needs nothing', null, null, null, null, '{}');
select public.scheduling_add_crew((select id from t where k = 'wo'), pg_temp.jordan());
select pg_temp.sign_out();
update public.users set status = 'disabled' where id = pg_temp.jordan();
create function pg_temp.gone() returns text[] language sql as $$
  select warnings from public.scheduling_work_order_v1 where work_order_id = (select id from t where k = 'wo') $$;

-- What the Schedule reads, as Priya sees it now.
create temp table seen (k text, source text, id uuid, line jsonb);
grant select, insert on seen to public;
create function pg_temp.look(as_k text) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(pg_temp.priya());
  insert into seen select as_k, 'work orders', v.work_order_id, to_jsonb(v) from public.scheduling_work_order_v1 v;
  insert into seen select as_k, 'assignments', v.job_id, to_jsonb(v) from public.scheduling_assignment_v2 v;
  perform pg_temp.sign_out();
end $$;
create function pg_temp.differ(a text, b text) returns bigint language sql as $$
  select count(*) from (select * from seen where k = a) x full join (select * from seen where k = b) y
    on y.source = x.source and y.id = x.id
  where x.line is distinct from y.line $$;

select pg_temp.look('on');
select pg_temp.switch('schedule', false);
select pg_temp.look('off');
select ok((select count(*) from seen where k = 'off' and source = 'work orders') > 100, 'switch off: Priya reads the shop''s work orders');
select ok((select count(*) from seen where k = 'off' and source = 'assignments') > 10, 'switch off: and its assignments');
select is(pg_temp.differ('on', 'off'), 0::bigint, 'switch off: every row and warning is the same as with it on');

-- With the certifications permission off as well: the same as with that one off and Assign people on.
select pg_temp.switch('certifications', false);
select pg_temp.look('off, no certs');
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.gone(), array['Warning: Jordan Price isn''t an active member of this business.'],
  'both off: she still sees that Jordan, on it, was turned off');
select pg_temp.sign_out();
select pg_temp.switch('schedule', true);
select pg_temp.look('on, no certs');
select is(pg_temp.differ('on, no certs', 'off, no certs'), 0::bigint, 'certifications off: Assign people on or off, the same rows and warnings');

-- Techs are unchanged: no one is named to them.
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.gone(), '{}'::text[], 'Marcus (tech): not told about Jordan, as before');
select pg_temp.sign_out();

-- Read only: the database still refuses her.
select pg_temp.switch('schedule', false);
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format('select public.scheduling_assign(%L, %L, public.foundation_client_today(), null, null)', (select id from t where k = 'job'), pg_temp.marcus()),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'switch off: assigning is refused');
select throws_ok(format('select public.scheduling_add_crew(%L, %L)', (select id from t where k = 'wo'), pg_temp.marcus()),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'switch off: adding to a crew is refused');
select throws_ok(format('select public.scheduling_remove_person(%L, %L)', (select id from t where k = 'wo'), pg_temp.jordan()),
  '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'switch off: removing someone is refused');
select pg_temp.sign_out();
select is((select count(*) from public.assignments where job_id = (select id from t where k = 'job')), 0::bigint, 'nothing was assigned');
select is((select count(*) from public.work_order_people where work_order_id = (select id from t where k = 'wo')), 1::bigint, 'and the crew is as it was');

select * from finish();
rollback;
