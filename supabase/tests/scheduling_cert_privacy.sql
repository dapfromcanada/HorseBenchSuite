-- Derek, 2026-12-24 (outside audit D1, D3, D5; DECISIONS): certifications warn, never block.
--  D1 A work order that needs a certification and has nobody on it warns: "Nobody on this work
--     order holds X on <day>.", or without the day while it has none. Not outside or client work:
--     nobody can stand on it.
--  D5 A named problem ("Jordan Price can't do this job on ...") is for an admin, the person
--     themself, and people with the certifications permission; everyone else gets the unnamed
--     sentence, so the warning itself never disappears.
--  D3 Every function of scheduling's that an app user can call and that changes data refuses an
--     agent, "A person has to do this.". The list is read from the database: a new one that
--     isn't covered here fails.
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

create function pg_temp.named() returns text[] language sql as $$
  select array[format('Warning: Jordan Price can''t do this job on %s: missing Hydraulics repair and Lockout/tagout.', pg_temp.words(pg_temp.today() + 3))] $$;
create function pg_temp.unnamed() returns text[] language sql as $$
  select array[format('Warning: Nobody on this work order holds Hydraulics repair and Lockout/tagout on %s.', pg_temp.words(pg_temp.today() + 3))] $$;
create function pg_temp.fn(k text) returns text[] language sql as $$ select public.scheduling_work_order_warnings(pg_temp.v(k)) $$;
create function pg_temp.jobs_view(k text) returns text[] language sql as $$
  select coalesce(array_agg('Warning: ' || message order by position), '{}') from public.jobs_work_order_warnings_v1
  where work_order_id = pg_temp.v(k) and kind = 'certification' $$;

-- A test job of a type that needs nothing; its work orders 2 to 5 say what they need.
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Certification privacy test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
create temp table need as select array(select k.id from public.certification_kinds k
  where k.client_id = 'd1000000-0000-4000-8000-000000000000' and k.name in ('Hydraulics repair', 'Lockout/tagout')) as ids;
insert into t select 'dated', public.jobs_save_work_order(null, pg_temp.v('job'), 'Needs two, has a day', pg_temp.today() + 3, null, null, null, (select ids from need));
insert into t select 'undated', public.jobs_save_work_order(null, pg_temp.v('job'), 'Needs two, no day', null, null, null, null, (select ids from need));
insert into t select 'nothing', public.jobs_save_work_order(null, pg_temp.v('job'), 'Needs nothing', pg_temp.today() + 3, null, null, null, '{}');
insert into t select 'outside', public.jobs_save_work_order(null, pg_temp.v('job'), 'A vendor does it', pg_temp.today() + 3, null, null, null, (select ids from need));
select public.jobs_set_work_order_kind(pg_temp.v('outside'), 'outside');

-- ---------------------------------------------------------------- D1: nobody on it

select is(pg_temp.fn('dated'), pg_temp.unnamed(), 'nobody on it, with a day: warned');
select is(pg_temp.warnings(pg_temp.v('dated')), pg_temp.unnamed(), 'scheduling''s view says the same');
select is(pg_temp.jobs_view('dated'), pg_temp.unnamed(), 'and jobs'' warnings view');
select is(pg_temp.fn('undated'), array['Warning: Nobody on this work order holds Hydraulics repair and Lockout/tagout.'],
  'nobody on it and no day yet: warned, without a day');
select is(pg_temp.fn('nothing'), '{}'::text[], 'needs nothing: no warning');
select is(pg_temp.fn('outside'), '{}'::text[], 'outside work: nobody can be on it, no warning');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.fn('dated'), pg_temp.unnamed(), 'a tech sees it too: it names no one');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- D5: who sees a named problem

select pg_temp.sign_in(pg_temp.priya());
select is((select public.scheduling_set_supervisor(pg_temp.v('dated'), pg_temp.jordan())), pg_temp.named(),
  'Priya (certifications permission) puts Jordan on it: saved, and she sees his problem');
select is(pg_temp.warnings(pg_temp.v('dated')), pg_temp.named(), 'Priya: named on the view');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
select is(pg_temp.fn('dated'), pg_temp.named(), 'Dana, an admin: named');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.jordan());
select is(pg_temp.fn('dated'), pg_temp.named(), 'Jordan himself: named');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.fn('dated'), pg_temp.unnamed(), 'Marcus, another tech: the unnamed warning, not nothing');
select is(pg_temp.warnings(pg_temp.v('dated')), pg_temp.unnamed(), 'Marcus: unnamed on scheduling''s view');
select is(pg_temp.jobs_view('dated'), pg_temp.unnamed(), 'Marcus: unnamed on jobs'' view');
select is((select count(*) from public.scheduling_work_order_v1 w cross join unnest(w.warnings) x
           where x like '%can''t do this job%' and not (w.supervisor_id = pg_temp.marcus() or pg_temp.marcus() = any (w.crew_ids))), 0::bigint,
  'Marcus: no named problem on any work order he isn''t on');
select pg_temp.sign_out();

-- The certifications permission decides, not the role.
select pg_temp.sign_in(pg_temp.dana());
select public.foundation_set_person_permission(pg_temp.priya(), 'certifications', false);
select public.foundation_set_person_permission(pg_temp.marcus(), 'certifications', true);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.fn('dated'), pg_temp.unnamed(), 'Priya, certifications off: unnamed');
select is((select count(*) from public.scheduling_assignment_v1 where cardinality(problems) > 0 and user_id <> pg_temp.priya()), 0::bigint,
  'and no one else''s problems on the assignment view');
select is((select count(*) from public.scheduling_assignment_v2 where cardinality(problems) > 0 and user_id <> pg_temp.priya()), 0::bigint,
  'nor on v2');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.fn('dated'), pg_temp.named(), 'Marcus, certifications on: named');
select is((select count(*) from public.scheduling_assignment_v1 where cardinality(problems) > 0 and user_id <> pg_temp.marcus()), 0::bigint,
  'but no false "missing" on the assignment view (people''s row rule still hides the rows from him)');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
select public.foundation_set_person_permission(pg_temp.priya(), 'certifications', null);
select public.foundation_set_person_permission(pg_temp.marcus(), 'certifications', null);
select pg_temp.sign_out();

-- Someone on it was turned off: named for whoever plans the work, never for another tech.
update public.users set status = 'disabled' where id = pg_temp.jordan();
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.fn('dated'), array['Warning: Jordan Price isn''t an active member of this business.'] || pg_temp.unnamed(),
  'Jordan turned off: Priya is told, and that nobody active holds what it needs');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.fn('dated'), pg_temp.unnamed(), 'Marcus: only the unnamed one');
select pg_temp.sign_out();
update public.users set status = 'active' where id = pg_temp.jordan();

select pg_temp.sign_in(pg_temp.olive());
select is(pg_temp.fn('dated'), '{}'::text[], 'Olive (Other Shop): nothing');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the full check, for our side only (jobs keeps it)

select ok(not has_function_privilege('authenticated', 'public.scheduling_work_order_cert_warnings(uuid, date, boolean)', 'execute')
      and not has_function_privilege('anon', 'public.scheduling_work_order_cert_warnings(uuid, date, boolean)', 'execute'),
  'app users can''t ask for the full check');
update public.work_orders set status = 'done' where id = pg_temp.v('dated');
select set_config('request.jwt.claims', json_build_object('sub', pg_temp.marcus(), 'role', 'authenticated')::text, true);
select is(pg_temp.fn('dated'), '{}'::text[], 'done: no live warning, as before');
select is(public.scheduling_work_order_cert_warnings(pg_temp.v('dated'), pg_temp.today() + 3, true), pg_temp.named(),
  'our side: the full check still answers for a done work order, named');
select is(public.scheduling_work_order_cert_warnings(pg_temp.v('dated'), pg_temp.today() + 4, false),
  array[format('Warning: Nobody on this work order holds Hydraulics repair and Lockout/tagout on %s.', pg_temp.words(pg_temp.today() + 4))],
  'for the day asked, and unnamed when asked');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- D3: every writer refuses an agent

create temp table writers (name text primary key, call text);
grant select on writers to public;
insert into writers values
  ('scheduling_assign',             format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.tom(), pg_temp.today())),
  ('scheduling_unassign',           format('select public.scheduling_unassign(%L)', pg_temp.v('job'))),
  ('scheduling_cancel_job',         format('select public.scheduling_cancel_job(%L, %L)', pg_temp.v('job'), 'agent')),
  ('scheduling_recall',             format('select public.scheduling_recall(%L, %L)', pg_temp.v('job'), 'agent')),
  ('scheduling_recall_work_order',  format('select public.scheduling_recall_work_order(%L, %L)', pg_temp.v('undated'), 'agent')),
  ('scheduling_set_supervisor',     pg_temp.call('scheduling_set_supervisor', pg_temp.v('undated'), pg_temp.tom())),
  ('scheduling_add_crew',           pg_temp.call('scheduling_add_crew', pg_temp.v('undated'), pg_temp.tom())),
  ('scheduling_remove_person',      pg_temp.call('scheduling_remove_person', pg_temp.v('undated'), pg_temp.tom()));
select set_eq(
  $$select p.proname::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'scheduling\_%'
      and p.provolatile = 'v' and has_function_privilege('authenticated', p.oid, 'execute')$$,
  'select name from writers', 'these are all of scheduling''s functions that can change data');
select pg_temp.sign_in(pg_temp.dana(), true);
select throws_ok(call, '42501', 'A person has to do this.', name || ': an admin''s agent is refused') from writers order by name;
select pg_temp.sign_out();
select is(pg_temp.people(pg_temp.v('undated')), 'nobody', 'and nothing changed');

select is((select version from public.module_versions where module = 'scheduling'), '0.9.0', 'scheduling is version 0.9.0');

select * from finish();
rollback;