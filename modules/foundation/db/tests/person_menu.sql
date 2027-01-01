-- Menu per person (Derek, 2026-12-10; SPEC "Menu per person").
--
-- The menu is tidiness, not a lock: these tests check in_menu and the admin's functions only.
-- Role defaults: admin and office see every module that is on and built; a tech sees all but
-- Money. An admin's menu can't be changed. A module that's off for the business, or not built yet
-- (Reports today), is never in anyone's menu. Foundation has no menu item.
--
-- Uses the seed: Grand River (Dana admin, Priya office, Marcus and Tom tech; core + Parts,
-- Reports and AI, set here whatever the seed turns on) and Other Shop (Olive admin, Otto tech; core
-- only, its add-on rows deleted here). The last two sections turn Manufacturing on, then Manuals (both
-- shops) and Stations. Everything is rolled back at the end.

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

-- The signed-in person's menu: the codes with in_menu true, sorted.
create function pg_temp.menu() returns text[] language sql as $$
  select coalesce(array_agg(code order by code), '{}') from public.foundation_my_modules() where in_menu;
$$;

-- The menu of one person, worked out by signing in as them.
create function pg_temp.menu_of(uid uuid) returns text[] language plpgsql as $$
declare m text[];
begin
  perform pg_temp.sign_out();
  perform pg_temp.sign_in(uid);
  m := pg_temp.menu();
  perform pg_temp.sign_out();
  return m;
end $$;

-- Stored choices (as postgres, which sees every row).
create function pg_temp.choices(uid uuid) returns text[] language sql as $$
  select coalesce(array_agg(module_code || '=' || shown order by module_code), '{}')
  from public.person_menu where user_id = uid;
$$;

-- The people (seed ids).
create temp table who (name text primary key, id uuid);
insert into who values
  ('dana',   'd1000000-0000-4000-8000-000000000001'),
  ('priya',  'd1000000-0000-4000-8000-000000000002'),
  ('marcus', 'd1000000-0000-4000-8000-000000000003'),
  ('tom',    'd1000000-0000-4000-8000-000000000005'),
  ('olive',  'd2000000-0000-4000-8000-000000000001'),
  ('otto',   'd2000000-0000-4000-8000-000000000002');
grant select on who to public;
create function pg_temp.id(n text) returns uuid language sql as $$ select id from who where name = n $$;

-- The seed's own choices are not part of these tests: start from role defaults for everyone.
delete from public.person_menu where user_id in (select id from who);
-- Nor are its add-ons: Grand River has Parts, Reports and AI on, the rest off.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', m)
from unnest(array['manuals', 'stations', 'manufacturing']) m;
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', m)
from unnest(array['inventory', 'reports', 'ai']) m;
-- Other Shop has no add-on rows at all.
delete from public.client_modules
where client_id = 'd2000000-0000-4000-8000-000000000000'
  and module in (select code from public.modules where not core);

-- ---------------------------------------------------------------- the table and the functions

select has_table('public', 'person_menu', 'person_menu exists');
select columns_are('public', 'person_menu', array['client_id', 'user_id', 'module_code', 'shown'],
                   'person_menu holds client_id, user_id, module_code, shown');
select col_is_pk('public', 'person_menu', array['client_id', 'user_id', 'module_code'],
                 'one choice per person and module');
select ok((select relrowsecurity and relforcerowsecurity from pg_class where oid = 'public.person_menu'::regclass),
          'person_menu has row rules on and forced');
select ok(exists (select 1 from pg_trigger where tgrelid = 'public.person_menu'::regclass
                  and tgfoid = 'public.foundation_audit'::regproc),
          'person_menu changes are audited');
select has_function('public', 'foundation_set_person_menu', array['uuid', 'text', 'boolean'],
                    'foundation_set_person_menu(user_id, module_code, shown) exists');
select has_function('public', 'foundation_reset_person_menu', array['uuid'],
                    'foundation_reset_person_menu(user_id) exists');
select has_function('public', 'foundation_person_menu', array['uuid'],
                    'foundation_person_menu(user_id) exists');
select ok(exists (select 1 from pg_proc p where p.proname = 'foundation_my_modules'
                  and 'in_menu' = any (p.proargnames)),
          'foundation_my_modules() has in_menu');

-- ---------------------------------------------------------------- role defaults

select is(pg_temp.menu_of(pg_temp.id('dana')),
          array['ai', 'customers', 'inventory', 'jobs', 'money', 'people', 'scheduling'],
          'Grand River''s admin: every module that is on and built (no Foundation, no Reports)');
select is(pg_temp.menu_of(pg_temp.id('priya')),
          array['ai', 'customers', 'inventory', 'jobs', 'money', 'people', 'scheduling'],
          'Grand River''s office: the same as the admin by default');
select is(pg_temp.menu_of(pg_temp.id('tom')),
          array['ai', 'customers', 'inventory', 'jobs', 'people', 'scheduling'],
          'Grand River''s tech: everything but Money by default');
select is(pg_temp.menu_of(pg_temp.id('olive')),
          array['customers', 'jobs', 'money', 'people', 'scheduling'],
          'Other Shop''s admin: core modules only (Parts is off for Other Shop)');
select is(pg_temp.menu_of(pg_temp.id('otto')),
          array['customers', 'jobs', 'people', 'scheduling'],
          'Other Shop''s tech: core modules but Money');

select pg_temp.sign_in(pg_temp.id('dana'));
select is((select in_menu from public.foundation_my_modules() where code = 'reports'), false,
          'Reports is on for Grand River but not built: in no one''s menu');
select is((select in_menu from public.foundation_my_modules() where code = 'foundation'), false,
          'Foundation has no menu item');
select is((select count(*) from public.foundation_my_modules()), 9::bigint,
          'foundation_my_modules() still lists every module that is on (9 for Grand River)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- one person's choice

select pg_temp.sign_in(pg_temp.id('dana'));
select lives_ok($$select public.foundation_set_person_menu(
                    (select id from who where name = 'tom'), 'scheduling', false)$$,
                'the admin hides Scheduling for Tom');
select pg_temp.sign_out();
select is(pg_temp.menu_of(pg_temp.id('tom')),
          array['ai', 'customers', 'inventory', 'jobs', 'people'],
          'Tom''s menu has no Scheduling');
select is(pg_temp.menu_of(pg_temp.id('marcus')),
          array['ai', 'customers', 'inventory', 'jobs', 'people', 'scheduling'],
          'another tech (Marcus) is unchanged');
select is(pg_temp.menu_of(pg_temp.id('priya')),
          array['ai', 'customers', 'inventory', 'jobs', 'money', 'people', 'scheduling'],
          'the office is unchanged');
select is(pg_temp.choices(pg_temp.id('tom')), array['scheduling=false'],
          'only the difference from the role default is stored');
select ok(exists (select 1 from public.audit_log where table_name = 'person_menu'
                  and client_id = 'd1000000-0000-4000-8000-000000000000'),
          'the choice is in the audit log');

select pg_temp.sign_in(pg_temp.id('dana'));
select lives_ok($$select public.foundation_set_person_menu(
                    (select id from who where name = 'tom'), 'scheduling', true)$$,
                'the admin shows Scheduling for Tom again');
select pg_temp.sign_out();
select is(pg_temp.choices(pg_temp.id('tom')), '{}'::text[],
          'a choice equal to the role default stores nothing');
select is(pg_temp.menu_of(pg_temp.id('tom')),
          array['ai', 'customers', 'inventory', 'jobs', 'people', 'scheduling'],
          'Tom''s Scheduling is back');

select pg_temp.sign_in(pg_temp.id('dana'));
select lives_ok($$select public.foundation_set_person_menu(
                    (select id from who where name = 'priya'), 'money', false)$$,
                'the admin hides Money for the office');
select pg_temp.sign_out();
select is(pg_temp.menu_of(pg_temp.id('priya')),
          array['ai', 'customers', 'inventory', 'jobs', 'people', 'scheduling'],
          'Priya''s menu has no Money');

-- A choice for a module that isn't built yet is kept, but the module still never shows.
select pg_temp.sign_in(pg_temp.id('dana'));
select lives_ok($$select public.foundation_set_person_menu(
                    (select id from who where name = 'tom'), 'reports', false)$$,
                'a choice for a module not built yet is accepted');
select pg_temp.sign_out();
select is(pg_temp.menu_of(pg_temp.id('tom')),
          array['ai', 'customers', 'inventory', 'jobs', 'people', 'scheduling'],
          'Reports stays out of Tom''s menu');

-- ---------------------------------------------------------------- back to role defaults

select pg_temp.sign_in(pg_temp.id('dana'));
select public.foundation_set_person_menu(pg_temp.id('tom'), 'jobs', false);
select public.foundation_set_person_menu(pg_temp.id('tom'), 'customers', false);
select lives_ok($$select public.foundation_reset_person_menu((select id from who where name = 'tom'))$$,
                'the admin puts Tom back to role defaults');
select pg_temp.sign_out();
select is(pg_temp.choices(pg_temp.id('tom')), '{}'::text[], 'back to role defaults clears every choice');
select is(pg_temp.menu_of(pg_temp.id('tom')),
          array['ai', 'customers', 'inventory', 'jobs', 'people', 'scheduling'],
          'Tom''s menu is the tech default again');
select is(pg_temp.choices(pg_temp.id('priya')), array['money=false'],
          'putting Tom back leaves Priya''s choice alone');

-- ---------------------------------------------------------------- the admin screen's list

select pg_temp.sign_in(pg_temp.id('dana'));
select results_eq(
  $$select module_code, role_default, choice, shown, changeable, reason
    from public.foundation_person_menu((select id from who where name = 'priya')) order by module_code$$,
  $$values ('ai',        true, null::boolean, true, true, null::text),
           ('customers', true, null, true, true, null),
           ('inventory', true, null, true, true, null),
           ('jobs',      true, null, true, true, null),
           ('money',     true, false, false, true, null),
           ('people',    true, null, true, true, null),
           ('scheduling', true, null, true, true, null)$$,
  'foundation_person_menu(Priya): each module that is on and built, its default and her choice');
select results_eq(
  $$select module_code, role_default, shown, changeable, reason
    from public.foundation_person_menu((select id from who where name = 'tom')) where module_code = 'money'$$,
  $$values ('money', false, false, false, 'Money is only for the office.')$$,
  'foundation_person_menu(Tom): Money is listed but not changeable, with the reason');
select ok((select bool_and(not changeable and shown and reason = 'An admin always sees everything.')
           from public.foundation_person_menu((select id from who where name = 'dana'))),
          'foundation_person_menu(an admin): every row shown, none changeable, with the reason');
select ok(not exists (select 1 from public.foundation_person_menu((select id from who where name = 'tom'))
                      where module_code in ('foundation', 'reports')),
          'foundation_person_menu lists no Foundation and no module that isn''t built');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the four refusals

select pg_temp.sign_in(pg_temp.id('priya'));
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'tom'), 'jobs', false)$$,
                 '42501', 'Only an admin can change this.', 'the office can''t set someone''s menu');
select throws_ok($$select public.foundation_reset_person_menu((select id from who where name = 'tom'))$$,
                 '42501', 'Only an admin can change this.', 'the office can''t reset someone''s menu');
select throws_ok($$select * from public.foundation_person_menu((select id from who where name = 'tom'))$$,
                 '42501', 'Only an admin can change this.', 'the office can''t read the admin screen''s list');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.id('tom'));
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'tom'), 'money', true)$$,
                 '42501', 'Only an admin can change this.', 'a tech can''t set their own menu');
select throws_ok($$insert into public.person_menu (user_id, module_code, shown)
                   values ((select id from who where name = 'tom'), 'jobs', false)$$,
                 '42501', 'Only an admin can change this.', 'a tech can''t write person_menu directly');
select pg_temp.sign_out();

select pg_temp.sign_in_anon();
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'tom'), 'jobs', false)$$,
                 '42501', 'Only an admin can change this.', 'nobody signed in can set a menu');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.id('dana'));
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'dana'), 'jobs', false)$$,
                 '23514', 'An admin always sees everything.', 'an admin''s own menu stays whole');
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'tom'), 'money', true)$$,
                 '23514', 'Money is only for the office.', 'Money isn''t offered to a tech');
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'otto'), 'jobs', false)$$,
                 '42501', 'That person isn''t in this business.', 'the admin can''t set another business''s person');
select throws_ok($$select public.foundation_reset_person_menu((select id from who where name = 'otto'))$$,
                 '42501', 'That person isn''t in this business.', 'the admin can''t reset another business''s person');
select throws_ok($$select * from public.foundation_person_menu((select id from who where name = 'otto'))$$,
                 '42501', 'That person isn''t in this business.', 'the admin can''t read another business''s person''s menu');
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'tom'), 'nope', false)$$,
                 'P0002', 'There is no such module.', 'an unknown module is refused');
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'tom'), 'foundation', false)$$,
                 'P0002', 'There is no such module.', 'Foundation has no menu item to choose');
select throws_ok($$insert into public.person_menu (user_id, module_code, shown)
                   values ((select id from who where name = 'tom'), 'jobs', false)$$,
                 '42501', 'Only an admin can change this.',
                 'even the admin writes person_menu only through the functions');
select pg_temp.sign_out();

-- The table's own rules hold for our side too (no function in between).
select throws_ok($$insert into public.person_menu (client_id, user_id, module_code, shown)
                   values ('d1000000-0000-4000-8000-000000000000', (select id from who where name = 'dana'), 'jobs', false)$$,
                 '23514', 'An admin always sees everything.', 'our side can''t store a choice for an admin');
select throws_ok($$insert into public.person_menu (client_id, user_id, module_code, shown)
                   values ('d1000000-0000-4000-8000-000000000000', (select id from who where name = 'tom'), 'money', true)$$,
                 '23514', 'Money is only for the office.', 'our side can''t show Money to a tech');
select throws_ok($$insert into public.person_menu (client_id, user_id, module_code, shown)
                   values ('d1000000-0000-4000-8000-000000000000', (select id from who where name = 'otto'), 'jobs', false)$$,
                 '42501', 'That person isn''t in this business.', 'our side can''t file a person under another business');

-- ---------------------------------------------------------------- Other Shop against Grand River

select pg_temp.sign_in(pg_temp.id('dana'));
select public.foundation_set_person_menu(pg_temp.id('tom'), 'jobs', false);
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.id('olive'));
select is((select count(*) from public.person_menu where client_id = 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'Other Shop''s admin reads none of Grand River''s choices');
select throws_ok($$select public.foundation_set_person_menu((select id from who where name = 'tom'), 'jobs', true)$$,
                 '42501', 'That person isn''t in this business.', 'Other Shop''s admin can''t set Grand River''s tech');
select throws_ok($$select public.foundation_reset_person_menu((select id from who where name = 'tom'))$$,
                 '42501', 'That person isn''t in this business.', 'Other Shop''s admin can''t reset Grand River''s tech');
select lives_ok($$select public.foundation_set_person_menu((select id from who where name = 'otto'), 'customers', false)$$,
                'Other Shop''s admin sets her own tech');
select pg_temp.sign_out();

select is(pg_temp.choices(pg_temp.id('tom')), array['jobs=false'], 'Grand River''s choice for Tom is untouched');
select is(pg_temp.menu_of(pg_temp.id('otto')), array['jobs', 'people', 'scheduling'],
          'Otto''s menu follows his own admin''s choice');

-- ---------------------------------------------------------------- an add-on turned on: Manufacturing

-- Marked built here, so this holds before and after the module's own migration does it.
select public.foundation_mark_module_built('manufacturing');
select is(pg_temp.menu_of(pg_temp.id('dana')),
          array['ai', 'customers', 'inventory', 'jobs', 'money', 'people', 'scheduling'],
          'Manufacturing built but off: not in the admin''s menu');
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
delete from public.person_menu where user_id in (select id from who);
select is(pg_temp.menu_of(pg_temp.id('dana')),
          array['ai', 'customers', 'inventory', 'jobs', 'manufacturing', 'money', 'people', 'scheduling'],
          'Manufacturing on: the admin''s menu gains it');
select is(pg_temp.menu_of(pg_temp.id('priya')),
          array['ai', 'customers', 'inventory', 'jobs', 'manufacturing', 'money', 'people', 'scheduling'],
          'Manufacturing on: the office''s menu gains it');
select is(pg_temp.menu_of(pg_temp.id('tom')),
          array['ai', 'customers', 'inventory', 'jobs', 'manufacturing', 'people', 'scheduling'],
          'Manufacturing on: a tech''s menu gains it, still no Money');
select is(pg_temp.menu_of(pg_temp.id('olive')),
          array['customers', 'jobs', 'money', 'people', 'scheduling'],
          'Other Shop''s menu is unchanged');
select pg_temp.sign_in(pg_temp.id('dana'));
select is((select count(*) from public.foundation_my_modules()), 10::bigint,
          'foundation_my_modules() lists one more (10 for Grand River)');
select results_eq(
  $$select module_code, role_default, choice, shown, changeable, reason
    from public.foundation_person_menu((select id from who where name = 'priya')) where module_code = 'manufacturing'$$,
  $$values ('manufacturing', true, null::boolean, true, true, null::text)$$,
  'foundation_person_menu(Priya) gains a Manufacturing row');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Manuals on for both shops, Stations for Grand River

-- Marked built here too, for the same reason.
select public.foundation_mark_module_built('manuals');
select public.foundation_mark_module_built('stations');
select is(pg_temp.menu_of(pg_temp.id('dana')),
          array['ai', 'customers', 'inventory', 'jobs', 'manufacturing', 'money', 'people', 'scheduling'],
          'Manuals and Stations built but off: not in the admin''s menu');
select public.foundation_turn_module_on(c, 'manuals')
from unnest(array['d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000']::uuid[]) c;
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'stations');
select is(pg_temp.menu_of(pg_temp.id('dana')),
          array['ai', 'customers', 'inventory', 'jobs', 'manuals', 'manufacturing', 'money', 'people', 'scheduling', 'stations'],
          'Manuals and Stations on: the admin''s menu gains both');
select is(pg_temp.menu_of(pg_temp.id('priya')),
          array['ai', 'customers', 'inventory', 'jobs', 'manuals', 'manufacturing', 'money', 'people', 'scheduling', 'stations'],
          'Manuals and Stations on: the office''s menu gains both');
select is(pg_temp.menu_of(pg_temp.id('tom')),
          array['ai', 'customers', 'inventory', 'jobs', 'manuals', 'manufacturing', 'people', 'scheduling', 'stations'],
          'Manuals and Stations on: a tech''s menu gains both, still no Money');
select is(pg_temp.menu_of(pg_temp.id('olive')),
          array['customers', 'jobs', 'manuals', 'money', 'people', 'scheduling'],
          'Other Shop''s admin gains Manuals, and not Grand River''s Stations or Manufacturing');
select is(pg_temp.menu_of(pg_temp.id('otto')),
          array['customers', 'jobs', 'manuals', 'people', 'scheduling'],
          'Other Shop''s tech gains Manuals, still no Money');
select pg_temp.sign_in(pg_temp.id('dana'));
select is((select count(*) from public.foundation_my_modules()), 12::bigint,
          'foundation_my_modules() lists two more (12 for Grand River)');
select results_eq(
  $$select module_code, role_default, choice, shown, changeable, reason
    from public.foundation_person_menu((select id from who where name = 'priya'))
    where module_code in ('manuals', 'stations') order by module_code$$,
  $$values ('manuals',  true, null::boolean, true, true, null::text),
           ('stations', true, null, true, true, null)$$,
  'foundation_person_menu(Priya) gains a Manuals row and a Stations row');
select pg_temp.sign_out();

select * from finish();
rollback;
