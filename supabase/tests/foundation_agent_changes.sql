-- Every change needs a person (outside audit 2026-12-24, D3; Derek: "All changes AI makes need to
-- be OK'd by us").
--
-- A token marked as an agent's (hbs_agent, at the top level or in app_metadata), an admin's
-- included, changes nothing foundation owns: roles, permissions, status, menus, business details,
-- names. The same calls from a person still work. Reading is not affected.
--
-- Uses the seed (Grand River: Dana admin, Priya office, Tom tech). Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, extra jsonb default '{}') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', (jsonb_build_object('sub', uid, 'role', 'authenticated') || extra)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- Every change an admin's app makes in foundation. "again" ones ask for what is already so: an agent
-- is refused even when nothing would change.
create temp table changes (n int, what text, stmt text);
insert into changes values
  (1, 'a role''s permission', $$select public.foundation_set_role_permission('tech', 'see_sale_prices', true)$$),
  (2, 'a role''s permission, back to the default', $$select public.foundation_set_role_permission('office', 'jobs', null)$$),
  (3, 'a person''s permission', $$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'billing', true)$$),
  (4, 'a person''s permission, back to the default', $$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'jobs', null)$$),
  (5, 'a person''s role', $$select public.foundation_set_person_role('d1000000-0000-4000-8000-000000000005', 'owner')$$),
  (6, 'a person''s role, again', $$select public.foundation_set_person_role('d1000000-0000-4000-8000-000000000005', 'tech')$$),
  (7, 'turn a person off', $$select public.foundation_set_person_status('d1000000-0000-4000-8000-000000000002', 'disabled')$$),
  (8, 'turn a person on, again', $$select public.foundation_set_person_status('d1000000-0000-4000-8000-000000000002', 'active')$$),
  (9, 'a person''s menu', $$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000005', 'jobs', false)$$),
  (10, 'a person''s menu, back to the defaults', $$select public.foundation_reset_person_menu('d1000000-0000-4000-8000-000000000005')$$),
  (11, 'the business''s own details', $$update public.clients set name = 'Agent Renamed' where id = 'd1000000-0000-4000-8000-000000000000'$$),
  (12, 'one''s own name', $$update public.users set full_name = 'Agent Renamed' where id = 'd1000000-0000-4000-8000-000000000001'$$),
  (13, 'another person''s name', $$update public.users set full_name = 'Agent Renamed' where id = 'd1000000-0000-4000-8000-000000000005'$$);
grant select on changes to authenticated;

-- Runs one and undoes it: 'ok', or "sqlstate message".
create function pg_temp.try(stmt text) returns text language plpgsql as $$
begin
  begin
    execute stmt;
    raise exception 'undo' using errcode = 'HB000';
  exception
    when sqlstate 'HB000' then return 'ok';
    when others then return sqlstate || ' ' || sqlerrm;
  end;
end $$;

-- ================================================================ an agent with an admin's token

create temp table before as
select (select jsonb_agg(to_jsonb(u) order by u.id) from public.users u) as users,
       (select jsonb_agg(to_jsonb(c) order by c.id) from public.clients c) as clients,
       (select jsonb_agg(to_jsonb(p) order by p.user_id, p.permission) from public.person_permissions p) as person_permissions,
       (select jsonb_agg(to_jsonb(r) order by r.client_id, r.role, r.permission) from public.client_role_permissions r) as role_permissions,
       (select jsonb_agg(to_jsonb(m) order by m.user_id, m.module_code) from public.person_menu m) as person_menu;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', '{"hbs_agent": true}');
select is(pg_temp.try(stmt), '42501 A person has to do this.', 'Dana''s token, agent mark: refused: ' || what)
from changes order by n;
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', '{"app_metadata": {"hbs_agent": true}}');
select is(pg_temp.try(stmt), '42501 A person has to do this.', 'Dana''s token, agent mark in app_metadata: refused: ' || what)
from changes order by n;
select pg_temp.sign_out();

select results_eq(
  $$select (select jsonb_agg(to_jsonb(u) order by u.id) from public.users u),
           (select jsonb_agg(to_jsonb(c) order by c.id) from public.clients c),
           (select jsonb_agg(to_jsonb(p) order by p.user_id, p.permission) from public.person_permissions p),
           (select jsonb_agg(to_jsonb(r) order by r.client_id, r.role, r.permission) from public.client_role_permissions r),
           (select jsonb_agg(to_jsonb(m) order by m.user_id, m.module_code) from public.person_menu m)$$,
  $$select * from before$$, 'and nothing changed');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005', '{"hbs_agent": true}');
select is(pg_temp.try($$update public.users set full_name = 'Agent Tom' where id = 'd1000000-0000-4000-8000-000000000005'$$),
          '42501 A person has to do this.', 'Tom''s agent-marked token can''t change his own name');
select is(pg_temp.try($$select public.foundation_set_person_role('d1000000-0000-4000-8000-000000000005', 'owner')$$),
          '42501 Only an admin can change this.', 'a tech''s agent is told what a tech is told');
select pg_temp.sign_out();

-- ================================================================ a person: as before

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(pg_temp.try(stmt), 'ok', 'Dana herself: goes through: ' || what) from changes order by n;
select pg_temp.sign_out();

-- ================================================================ an agent may still read

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', '{"hbs_agent": true}');
select lives_ok($$select * from public.foundation_person_menu('d1000000-0000-4000-8000-000000000005')$$,
                'an admin''s agent may read a person''s menu');
select lives_ok($$select * from public.foundation_person_permissions('d1000000-0000-4000-8000-000000000005')$$,
                'and a person''s permissions');
select lives_ok($$select public.foundation_plan_over_sentence()$$, 'and the plan sentence');
select pg_temp.sign_out();

-- ================================================================ our side: as before

set local role service_role;
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
select lives_ok($$update public.users set full_name = 'Tom B' where id = 'd1000000-0000-4000-8000-000000000005'$$,
                'our side (service key) still changes a person');
select pg_temp.sign_out();

-- ================================================================ nothing is forgotten

-- Every function that changes data and that a signed-in person can run must be tested here. The last
-- four are our side's: they refuse every app user, person or agent, in their own words.
select set_eq(
  $$select p.proname::text from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname like 'foundation\_%'
      and p.provolatile = 'v' and p.prorettype <> 'trigger'::regtype
      and has_function_privilege('authenticated', p.oid, 'execute')$$,
  array['foundation_set_role_permission', 'foundation_set_person_permission', 'foundation_set_person_role',
        'foundation_set_person_status', 'foundation_set_person_menu', 'foundation_reset_person_menu',
        'foundation_turn_module_on', 'foundation_turn_module_off',
        'foundation_create_client_rows', 'foundation_add_invited_user'],
  'the changing functions signed-in people can run: all of them are tested here');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', '{"hbs_agent": true}');
select is(pg_temp.try($$select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'jobs')$$),
          '42501 Add-ons are turned on by HorseBenchSuite. Ask us to add it.', 'an agent can''t turn a module on');
select is(pg_temp.try($$select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory')$$),
          '42501 Add-ons are turned on by HorseBenchSuite. Ask us to add it.', 'or off');
select is(pg_temp.try($$select public.foundation_create_client_rows('Agent Shop', 'America/Toronto', 'x',
            '75d30000-0000-4000-8000-000000000001', 'agent@agent.test', 'Agent')$$),
          '42501 New businesses are set up by HorseBenchSuite.', 'or add a business');
select is(pg_temp.try($$select public.foundation_add_invited_user('d1000000-0000-4000-8000-000000000000',
            '75d30000-0000-4000-8000-000000000001', 'agent@agent.test', 'Agent', 'owner')$$),
          '42501 Only an admin can add people, by sending an invite.', 'or add a person directly');
select pg_temp.sign_out();
select is_empty(
  $$select c.relname from pg_class c
    where c.relnamespace = 'public'::regnamespace
      and c.relname in ('clients', 'users', 'client_modules', 'person_menu', 'person_permissions', 'client_role_permissions')
      and not exists (select 1 from pg_trigger t where t.tgrelid = c.oid and t.tgname = 'foundation_z_person_only' and t.tgenabled = 'O')$$,
  'every foundation table an app request could change has the person check');

select * from finish();
rollback;