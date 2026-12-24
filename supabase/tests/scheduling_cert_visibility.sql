-- Slice 5.9 meets jobs (overseer, 2026-12-23): a person who can't read someone's certifications
-- gets no certification problems for them from scheduling's views. people's rule (C3): a tech
-- reads only their own certifications and user row; admin and office read everyone's. For anyone
-- else, people_missing_certifications says "missing" or "not an active member" on purpose (never
-- "certified"), so a tech saw a red Problem on other people's jobs (Tom on Aaron's job 1353).
-- Now scheduling_assignment_v1 and v2 give problems only where the viewer may read them; the office
-- still gets them, and so does the person themselves. The checks that block or send work to review
-- (scheduling_check_assignment, scheduling_assign) don't change. Rolled back.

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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.p1(job uuid) returns text[] language sql as $$
  select problems from public.scheduling_assignment_v1 where job_id = job $$;
create function pg_temp.p2(job uuid) returns text[] language sql as $$
  select problems from public.scheduling_assignment_v2 where job_id = job $$;

-- Setup: Aaron holds no certifications (rolled back), and Priya puts him on a new Hydraulic pump
-- rebuild job (needs Hydraulics repair and Lockout/tagout) in two days. Certifications warn, so it saves.
delete from public.person_certifications where user_id = pg_temp.aaron();
insert into t select 'j1353', id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and number = 1353;
select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Cert visibility test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Main barn'
  join public.job_types ty on ty.client_id = c.client_id and ty.name = 'Hydraulic pump rebuild'
  where c.name = 'Paris Plains Dairy' returning id)
insert into t select 'hyd', j.id from j;
select lives_ok(format('select public.scheduling_assign(job_id => %L, user_id => %L, work_on => %L, start_time => null, expected_minutes => null)',
                       pg_temp.v('hyd'), pg_temp.aaron(), pg_temp.today() + 2),
                'setup: Priya puts Aaron on the Hydraulic pump rebuild job (a warning, not a block)');

-- 1. The office gets Aaron's problems, on both views.
select ok('missing Hydraulics repair' = any(pg_temp.p1(pg_temp.v('hyd'))), 'Priya: v1 shows Aaron''s missing Hydraulics repair');
select ok('missing Hydraulics repair' = any(pg_temp.p2(pg_temp.v('hyd'))), 'Priya: v2 shows Aaron''s missing Hydraulics repair');
-- The check that blocks or sends work to review is unchanged.
select ok(exists (select 1 from public.scheduling_check_assignment(pg_temp.v('hyd'), pg_temp.today() + 2) where problem = 'missing'),
          'Priya: scheduling_check_assignment still finds Aaron''s missing certifications');
select pg_temp.sign_out();

-- 2. Tom, a tech, can't read Aaron's certifications: no problems for him.
select pg_temp.sign_in(pg_temp.tom());
select is(pg_temp.p1(pg_temp.v('hyd')), '{}'::text[], 'Tom: v1 gives no problems for Aaron''s job');
select is(pg_temp.p2(pg_temp.v('hyd')), '{}'::text[], 'Tom: v2 gives no problems for Aaron''s job');
select is(pg_temp.p1(pg_temp.v('j1353')), '{}'::text[], 'Tom: no problems on Aaron''s job 1353 (the red Problem badge)');
select is((select count(*) from public.scheduling_assignment_v2 where user_id <> pg_temp.tom() and cardinality(problems) > 0),
          0::bigint, 'Tom: no problems on anyone else''s row');
select pg_temp.sign_out();

-- 3. Marcus, another tech, the same.
select pg_temp.sign_in(pg_temp.marcus());
select is((select count(*) from public.scheduling_assignment_v1 where user_id <> pg_temp.marcus() and cardinality(problems) > 0),
          0::bigint, 'Marcus: no problems on anyone else''s row');
select pg_temp.sign_out();

-- 4. Aaron reads his own certifications, so he still sees his own problems.
select pg_temp.sign_in(pg_temp.aaron());
select ok('missing Hydraulics repair' = any(pg_temp.p1(pg_temp.v('hyd'))), 'Aaron: sees his own missing Hydraulics repair');
select pg_temp.sign_out();

-- 5. Another shop sees none of it.
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.scheduling_assignment_v1 where job_id = pg_temp.v('hyd')), 0::bigint, 'Olive: no Grand River row');
select pg_temp.sign_out();

-- 6. Version.
select is((select version from public.module_versions where module = 'scheduling'), '0.8.2', 'version: scheduling 0.8.2');

select * from finish();
rollback;