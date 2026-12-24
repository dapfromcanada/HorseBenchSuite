-- The Schedule form's part of D5 (Derek, 2026-12-24): who can do a job, without saying why.
-- An office person who may schedule but has the certifications permission off gets the same people
-- as an admin, with no reason; the permission shows the reason; a person always sees their own;
-- nobody is ever wrongly "missing". Goes with people's read rule (20261224150500).
-- Dates are the shop's own. Everything is rolled back.
begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when agent then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
         else json_build_object('sub', uid, 'role', 'authenticated') end::text, true);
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
create function pg_temp.words(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

create function pg_temp.dana()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.otto()   returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000002'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert, update on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.warnings(wo uuid) returns text[] language sql as $$
  select warnings from public.scheduling_work_order_v1 where work_order_id = wo $$;
create function pg_temp.people(wo uuid) returns text language sql as $$
  select coalesce(string_agg(p.role || ':' || u.full_name, ', ' order by p.role desc, u.full_name), 'nobody')
  from public.work_order_people p join public.users u on u.id = p.user_id where p.work_order_id = wo $$;
create function pg_temp.call(f text, wo uuid, who uuid) returns text language sql as $$
  select format('select public.%s(%L, %L)', f, wo, who) $$;

create temp table lists (viewer text, who text, can_do boolean, reason text);
grant select, insert on lists to public;
create function pg_temp.list(viewer text) returns table (who text, can_do boolean, reason text) language sql as $$
  select l.who, l.can_do, l.reason from lists l where l.viewer = $1 $$;
create function pg_temp.look(viewer text) returns void language sql as $$
  insert into lists select viewer, person_name, can_do, reason from public.scheduling_people_for_job(pg_temp.v('job'), pg_temp.today() + 2) $$;
create function pg_temp.problems(k text) returns text[] language sql as $$
  select problems from public.scheduling_assignment_v1 where job_id = pg_temp.v(k) $$;

-- Setup: a job that needs Hydraulics repair and Lockout/tagout; Jordan holds neither; Aaron is off.
update public.users set status = 'disabled' where id = pg_temp.aaron();
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Who can do it test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
select public.scheduling_assign(pg_temp.v('job'), pg_temp.jordan(), pg_temp.today() + 2);
select pg_temp.look('priya on');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
select pg_temp.look('dana');
select public.foundation_set_person_permission(pg_temp.priya(), 'certifications', false);
select public.foundation_set_person_permission(pg_temp.marcus(), 'certifications', true);
select pg_temp.sign_out();

-- With the permission (the default for office): as before, with the reason.
select results_eq($$select can_do, reason from pg_temp.list('priya on') where who = 'Jordan Price'$$,
  $$values (false, 'missing Hydraulics repair; missing Lockout/tagout')$$, 'Priya, permission on: Jordan can''t, and why');
select ok((select can_do from pg_temp.list('priya on') where who = 'Tom Kowalczyk'), 'and Tom can');
select set_eq($$select who, can_do, reason from pg_temp.list('priya on')$$, $$select who, can_do, reason from pg_temp.list('dana')$$,
  'Dana, an admin, sees exactly the same');

-- Off: the same people can and can't, but not why.
select pg_temp.sign_in(pg_temp.priya());
select pg_temp.look('priya off');
select set_eq($$select who, can_do from pg_temp.list('priya off')$$, $$select who, can_do from pg_temp.list('dana')$$,
  'Priya, permission off: the same people can and can''t (no false "missing")');
select is((select count(*) from pg_temp.list('priya off') where reason is not null and who not in ('Aaron Little', 'Priya Raman')), 0::bigint,
  'no reason for anyone else');
select is((select reason from pg_temp.list('priya off') where who = 'Priya Raman'), (select reason from pg_temp.list('dana') where who = 'Priya Raman'),
  'her own reason still shows');
select isnt((select reason from pg_temp.list('priya off') where who = 'Priya Raman'), null, 'and there is one');
select is((select reason from pg_temp.list('priya off') where who = 'Aaron Little'), 'not an active member of this business',
  'a turned-off person: still said, it is no certification');
select set_eq(format('select person_name from public.scheduling_who_can_do(%L, %L)', pg_temp.v('job'), pg_temp.today() + 2),
  $$select who from pg_temp.list('dana') where can_do$$, 'scheduling_who_can_do (the form, Suggest techs): the true list');
select is(pg_temp.problems('job'), '{}'::text[], 'the assignment view names no problem of Jordan''s');
select pg_temp.sign_out();

-- May schedule is off as well: only herself.
select pg_temp.sign_in(pg_temp.dana());
select public.foundation_set_person_permission(pg_temp.priya(), 'schedule', false);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select results_eq(format('select user_id from public.scheduling_people_for_job(%L, %L)', pg_temp.v('job'), pg_temp.today() + 2),
  array[pg_temp.priya()], 'Priya, schedule and certifications off: only herself');
select pg_temp.sign_out();

-- Techs: only themself; with the certifications permission, true problems on the views.
select pg_temp.sign_in(pg_temp.tom());
select results_eq(format('select user_id, can_do from public.scheduling_people_for_job(%L, %L)', pg_temp.v('job'), pg_temp.today() + 2),
  format('values (%L::uuid, true)', pg_temp.tom()), 'Tom, a tech: only himself');
select is(pg_temp.problems('job'), '{}'::text[], 'Tom: no problem of Jordan''s on the view');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select results_eq(format('select user_id from public.scheduling_people_for_job(%L, %L)', pg_temp.v('job'), pg_temp.today() + 2),
  array[pg_temp.marcus()], 'Marcus, certifications on but not schedule: only himself');
select set_eq($$select unnest(pg_temp.problems('job'))$$, array['missing Hydraulics repair', 'missing Lockout/tagout'],
  'but the assignment view shows him Jordan''s problems, as the permission says');
select is((select problems from public.scheduling_assignment_v2 where job_id = pg_temp.v('job')), pg_temp.problems('job'), 'v2 the same');
select pg_temp.sign_out();

-- Another business.
select pg_temp.sign_in(pg_temp.olive());
select throws_ok(format('select * from public.scheduling_people_for_job(%L, %L)', pg_temp.v('job'), pg_temp.today() + 2), '42501',
  'This record belongs to another business.', 'Olive (Other Shop): refused');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'scheduling'), '0.9.1', 'scheduling is version 0.9.1');

select * from finish();
rollback;