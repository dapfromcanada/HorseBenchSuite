-- Modules per business (modules/foundation/SPEC.md, "Modules turned on per business").
--
-- Uses the fake shops from the seed: Grand River (its add-ons are set here: inventory, reports and
-- AI on, the rest off, then Manufacturing on for its own checks) and Other Shop (its add-on rows are
-- deleted here: core only). Makes one more business of its own ("Modules Test M") for turning modules
-- on and off. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_in_service() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;

create function pg_temp.sign_in_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text, status text)
returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, status);
$$;

create function pg_temp.my_codes() returns text[] language sql as $$
  select coalesce(array_agg(code order by code), '{}') from public.foundation_my_modules()
$$;

-- ---------------------------------------------------------------- the module list

select set_eq(
  $$select code from public.modules where core$$,
  array['foundation', 'customers', 'people', 'jobs', 'scheduling', 'money'],
  'the core modules are exactly foundation, customers, people, jobs, scheduling, money');
select set_eq(
  $$select code from public.modules where not core$$,
  array['inventory', 'reports', 'ai', 'manuals', 'stations', 'manufacturing'],
  'the add-ons are inventory, reports, ai, manuals, stations, manufacturing');
select is((select requires from public.modules where code = 'manufacturing'), array['inventory'],
          'manufacturing requires inventory');
select is((select count(*) from public.modules where code = 'backoffice'), 0::bigint,
          'backoffice is our side only: not a module a business can have');

-- ---------------------------------------------------------------- the seed shops

-- Grand River's add-ons are set here, whatever the seed turns on.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', m)
from unnest(array['manuals', 'stations', 'manufacturing']) m;
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', m)
from unnest(array['inventory', 'reports', 'ai']) m;
-- Other Shop starts with no add-on rows at all, whatever the seed turns on.
delete from public.client_modules
where client_id = 'd2000000-0000-4000-8000-000000000000'
  and module in (select code from public.modules where not core);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(pg_temp.my_codes(),
          array['ai', 'customers', 'foundation', 'inventory', 'jobs', 'money', 'people', 'reports', 'scheduling'],
          'Grand River''s foundation_my_modules(): the six core modules plus inventory, reports and AI');
select ok((select bool_and(name is not null and name <> '') from public.foundation_my_modules()),
          'foundation_my_modules() gives each module''s name');
select ok(public.foundation_module_is_on('inventory'), 'Grand River: inventory is on');
select ok(public.foundation_module_is_on('jobs'), 'Grand River: a core module is on');
select ok(not public.foundation_module_is_on('manufacturing'), 'Grand River: manufacturing (off) is not on');
select ok(not public.foundation_module_is_on('no_such_module'), 'an unknown module is not on');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is(pg_temp.my_codes(),
          array['ai', 'customers', 'foundation', 'inventory', 'jobs', 'money', 'people', 'reports', 'scheduling'],
          'a Grand River tech gets the same modules as the admin');
select pg_temp.sign_out();

-- Manufacturing on: the same lists, plus Manufacturing.
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(pg_temp.my_codes(),
          array['ai', 'customers', 'foundation', 'inventory', 'jobs', 'manufacturing', 'money', 'people', 'reports', 'scheduling'],
          'Manufacturing on: the admin''s list gains manufacturing and nothing else');
select ok(public.foundation_module_is_on('manufacturing'), 'Manufacturing on: foundation_module_is_on says so');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is(pg_temp.my_codes(),
          array['ai', 'customers', 'foundation', 'inventory', 'jobs', 'manufacturing', 'money', 'people', 'reports', 'scheduling'],
          'Manufacturing on: a tech''s list gains it too');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.my_codes(),
          array['customers', 'foundation', 'jobs', 'money', 'people', 'scheduling'],
          'Other Shop''s foundation_my_modules(): the core modules only');
select ok(not public.foundation_module_is_on('inventory'),
          'Other Shop: foundation_module_is_on is false for an add-on that''s off');
select ok(public.foundation_module_is_on('money'), 'Other Shop: a core module is on');
select is((select count(*) from public.client_modules where client_id <> 'd2000000-0000-4000-8000-000000000000'),
          0::bigint, 'Other Shop''s admin reads none of Grand River''s module rows');
select pg_temp.sign_out();

select pg_temp.sign_in_anon();
select is(pg_temp.my_codes(), '{}'::text[], 'nobody signed in: no modules');
select ok(not public.foundation_module_is_on('jobs'), 'nobody signed in: not even a core module is on');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- app users can't turn modules on or off

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok(
  $$select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'inventory')$$,
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
  'an admin can''t turn on an add-on for their own business');
select throws_ok(
  $$select public.foundation_turn_module_off('d2000000-0000-4000-8000-000000000000', 'jobs')$$,
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
  'an admin can''t turn a module off');
select throws_ok(
  $$insert into public.client_modules (module, is_on) values ('inventory', true)$$,
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
  'an admin can''t write client_modules directly (add a row)');
select throws_ok(
  $$insert into public.client_modules (client_id, module, is_on) values ('d1000000-0000-4000-8000-000000000000', 'ai', true)$$,
  '42501', 'This record belongs to another business.',
  'an admin can''t add a module row for another business');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok(
  $$update public.client_modules set is_on = false where module = 'inventory'$$,
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
  'an admin can''t change a client_modules row');
select throws_ok(
  $$delete from public.client_modules where module = 'inventory'$$,
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
  'an admin can''t delete a client_modules row');
select throws_ok(
  $$select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'ai')$$,
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
  'an admin can''t turn on an add-on for another business');
select throws_ok(
  $$select public.foundation_register_module('sneaky', 'Sneaky', false, '{}')$$,
  '42501', null, 'an app user can''t register a module');
select throws_ok(
  $$insert into public.modules (code, name, core, requires) values ('sneaky', 'Sneaky', false, '{}')$$,
  '42501', null, 'an app user can''t write modules directly');
select throws_ok(
  $$update public.modules set core = false where code = 'jobs'$$,
  '42501', null, 'an app user can''t change a module row');
select pg_temp.sign_out();

select pg_temp.sign_in_anon();
select throws_ok(
  $$select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'inventory')$$,
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
  'nobody signed in can''t turn on an add-on');
select pg_temp.sign_out();

-- Still the same after every refusal.
select is((select count(*) from public.client_modules
           where client_id = 'd2000000-0000-4000-8000-000000000000' and module not in
             (select code from public.modules where core)),
          0::bigint, 'Other Shop still has no add-on rows after every refused try');
select is((select count(*) from public.modules where code = 'sneaky'), 0::bigint, 'no module was registered');

-- ---------------------------------------------------------------- our side: on, off, requires, core

insert into public.clients (id, name, plan_code) values
  ('e0000000-0000-4000-8000-00000000000e', 'Modules Test M', 'team_5');
select pg_temp.make_user('e0000000-0000-4000-8000-0000000000e1', 'e0000000-0000-4000-8000-00000000000e',
                         'owner@modules-m.test', 'Mo Owner', 'owner', 'active');

select pg_temp.sign_in_service();
select throws_ok(
  $$select public.foundation_turn_module_on('e0000000-0000-4000-8000-00000000000e', 'manufacturing')$$,
  '23514', 'Turn on Parts first.',
  'turning on manufacturing while inventory is off is refused, naming it by its shop-facing name, Parts');
select lives_ok(
  $$select public.foundation_turn_module_on('e0000000-0000-4000-8000-00000000000e', 'inventory')$$,
  'our side (service key) turns on inventory');
select lives_ok(
  $$select public.foundation_turn_module_on('e0000000-0000-4000-8000-00000000000e', 'manufacturing')$$,
  'with inventory on, manufacturing turns on');
select throws_ok(
  $$select public.foundation_turn_module_off('e0000000-0000-4000-8000-00000000000e', 'inventory')$$,
  '23514', 'Turn off Manufacturing first.',
  'inventory can''t be turned off while manufacturing (which needs it) is on');
select throws_ok(
  $$select public.foundation_turn_module_off('e0000000-0000-4000-8000-00000000000e', 'jobs')$$,
  '23514', 'Core modules can''t be turned off.',
  'a core module can''t be turned off');
select throws_ok(
  $$insert into public.client_modules (client_id, module, is_on) values ('e0000000-0000-4000-8000-00000000000e', 'money', false)$$,
  '23514', 'Core modules can''t be turned off.',
  'a core module can''t be written as off directly, our side included');
select throws_ok(
  $$select public.foundation_turn_module_on('e0000000-0000-4000-8000-00000000000e', 'no_such_module')$$,
  'P0002', 'There is no such module.',
  'an unknown module is refused');
select throws_ok(
  $$select public.foundation_turn_module_on('e0000000-0000-4000-8000-0000000000ff', 'ai')$$,
  'P0002', 'There is no such business.',
  'an unknown business is refused');
select pg_temp.sign_out();

-- Postgres (migrations, the seed, the test runner) is our side too.
select throws_ok(
  $$update public.client_modules set is_on = false
    where client_id = 'e0000000-0000-4000-8000-00000000000e' and module = 'inventory'$$,
  '23514', 'Turn off Manufacturing first.',
  'writing client_modules directly checks the same rules (our side included)');

-- A turned-off module's rows stay. A scratch table plays a module's data here.
create table public.modules_probe (
  id        bigint generated always as identity primary key,
  client_id uuid not null references public.clients (id),
  note      text
);
select public.foundation_protect_table('public.modules_probe');
insert into public.modules_probe (client_id, note) values
  ('e0000000-0000-4000-8000-00000000000e', 'manufacturing work 1'),
  ('e0000000-0000-4000-8000-00000000000e', 'manufacturing work 2');

select lives_ok(
  $$select public.foundation_turn_module_off('e0000000-0000-4000-8000-00000000000e', 'manufacturing')$$,
  'our side turns manufacturing off');
select pg_temp.sign_in('e0000000-0000-4000-8000-0000000000e1');
select ok(not public.foundation_module_is_on('manufacturing'), 'manufacturing is off for M');
select ok(not ('manufacturing' = any(pg_temp.my_codes())), 'a module that''s off isn''t in the menu list');
select is((select count(*) from public.modules_probe), 2::bigint, 'turning it off deleted nothing: both rows are still there');
select pg_temp.sign_out();
select ok((select turned_off_at is not null and not is_on from public.client_modules
           where client_id = 'e0000000-0000-4000-8000-00000000000e' and module = 'manufacturing'),
          'the module row says off, with the time it was turned off');

select lives_ok(
  $$select public.foundation_turn_module_on('e0000000-0000-4000-8000-00000000000e', 'manufacturing')$$,
  'our side turns manufacturing back on');
select pg_temp.sign_in('e0000000-0000-4000-8000-0000000000e1');
select ok(public.foundation_module_is_on('manufacturing'), 'manufacturing is on again for M');
select is((select count(*) from public.modules_probe), 2::bigint, 'turned back on, the old rows are all there');
select pg_temp.sign_out();
select ok((select is_on and turned_off_at is null and turned_on_at is not null from public.client_modules
           where client_id = 'e0000000-0000-4000-8000-00000000000e' and module = 'manufacturing'),
          'the module row says on again');

select lives_ok(
  $$select public.foundation_turn_module_on('e0000000-0000-4000-8000-00000000000e', 'manufacturing')$$,
  'turning on a module that is already on is fine (nothing changes)');

-- ---------------------------------------------------------------- a new business gets the core modules

select pg_temp.sign_out();
insert into auth.users (id, instance_id, aud, role, email)
values ('e0000000-0000-4000-8000-0000000000e9', '00000000-0000-0000-0000-000000000000',
        'authenticated', 'authenticated', 'new-owner@modules-n.test');
create temp table new_biz as
select public.foundation_create_client_rows('Modules Test N', 'America/Toronto', 'solo',
       'e0000000-0000-4000-8000-0000000000e9', 'new-owner@modules-n.test', 'Nia New') as id;
select set_eq(
  $$select module from public.client_modules where is_on and client_id = (select id from new_biz)$$,
  array['foundation', 'customers', 'people', 'jobs', 'scheduling', 'money'],
  'foundation_create_client_rows turns on exactly the six core modules');
select lives_ok($$select public.foundation_undo_create_client((select id from new_biz))$$,
                'the create-client undo still works with the module rows');
select is((select count(*) from public.client_modules where client_id = (select id from new_biz)),
          0::bigint, 'the undo removes the new business''s module rows too');

-- Our side deleting a business (test clean-up, closing an account) isn't held up by its switches.
insert into public.clients (id, name, plan_code) values
  ('e0000000-0000-4000-8000-0000000000ed', 'Modules Test D', 'solo');
select public.foundation_turn_module_on('e0000000-0000-4000-8000-0000000000ed', 'inventory');
select public.foundation_turn_module_on('e0000000-0000-4000-8000-0000000000ed', 'jobs');
select lives_ok($$delete from public.clients where id = 'e0000000-0000-4000-8000-0000000000ed'$$,
                'our side can delete a business that has modules on');
select is((select count(*) from public.client_modules where client_id = 'e0000000-0000-4000-8000-0000000000ed'),
          0::bigint, 'its module switches went with it');

-- ---------------------------------------------------------------- register_module: migrations only

select pg_temp.sign_in_service();
select throws_ok(
  $$select public.foundation_register_module('sneaky', 'Sneaky', false, '{}')$$,
  '42501', null, 'the service key can''t register a module (migrations only)');
select pg_temp.sign_out();
select lives_ok(
  $$select public.foundation_register_module('reports', 'Reports', false, '{}')$$,
  'a migration (postgres) can update its module row');
select throws_ok(
  $$select public.foundation_register_module('widgets', 'Widgets', false, array['no_such_module'])$$,
  '23503', null, 'a module can''t require a module that doesn''t exist');

select * from finish();
rollback;
