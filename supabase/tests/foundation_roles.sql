-- Owner-only rules, the last-owner rule, and the fixed lists (roles, plans, module_versions).
--
-- Makes its own business inside the test; the office check also uses the seed's Dana, Priya and Tom.
-- Everything is rolled back.
--   D = "Roles Test D": d1 owner (active), d2 office, d3 tech, d4 owner (invited), d5 tech (disabled)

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

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- Runs one statement as the current role and says how many rows it changed.
create function pg_temp.rows_changed(stmt text) returns integer language plpgsql as $$
declare n integer;
begin
  execute stmt;
  get diagnostics n = row_count;
  return n;
end $$;

create function pg_temp.make_auth_user(uid uuid, mail text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
$$;

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text, status text)
returns void language sql as $$
  select pg_temp.make_auth_user(uid, mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, status);
$$;

-- ---------------------------------------------------------------- the test business

insert into public.clients (id, name, plan_code) values
  ('d0000000-0000-4000-8000-00000000000d', 'Roles Test D', 'team_5');
select pg_temp.make_user('d0000000-0000-4000-8000-0000000000d1', 'd0000000-0000-4000-8000-00000000000d',
                         'owner@roles-d.test', 'Dee Owner', 'owner', 'active');
select pg_temp.make_user('d0000000-0000-4000-8000-0000000000d2', 'd0000000-0000-4000-8000-00000000000d',
                         'office@roles-d.test', 'Dot Office', 'office', 'active');
select pg_temp.make_user('d0000000-0000-4000-8000-0000000000d3', 'd0000000-0000-4000-8000-00000000000d',
                         'tech@roles-d.test', 'Dan Tech', 'tech', 'active');
select pg_temp.make_user('d0000000-0000-4000-8000-0000000000d4', 'd0000000-0000-4000-8000-00000000000d',
                         'invited@roles-d.test', 'Dora Invited', 'owner', 'invited');
select pg_temp.make_user('d0000000-0000-4000-8000-0000000000d5', 'd0000000-0000-4000-8000-00000000000d',
                         'gone@roles-d.test', 'Del Gone', 'tech', 'disabled');
select pg_temp.make_auth_user('c0000000-0000-4000-8000-0000000000c2', 'nobody@roles.test');

-- ---------------------------------------------------------------- fixed lists

select results_eq('select code from public.roles order by code',
                  $$values ('office'), ('owner'), ('tech')$$,
                  'roles holds owner, office and tech');
select results_eq('select code, price_cents, currency from public.plans order by price_cents',
                  $$values ('solo', 2500, 'CAD'), ('team_5', 5000, 'CAD'), ('team_10', 7500, 'CAD')$$,
                  'plans: solo 2500, team_5 5000, team_10 7500 cents CAD');
select is((select version from public.module_versions where module = 'foundation'), '0.17.2',
          'module_versions: foundation is 0.17.2 (0.1.0 at Phase 0, 0.2.0 foundation_client_today, 0.3.0 audit log for admin and office, 0.4.0 menu per person, 0.5.0 the office check, 0.6.0 the person check, 0.7.0 own only for techs, 0.8.0 one admin check, 0.9.0 roles and switches, 0.10.0 the vendors permission, 0.11.0 the quotes permissions, 0.11.1 the buy permission, 0.12.0 the names view, 0.13.0 over the plan and Cancel invite, 0.14.0 our side from the request, 0.14.1 the overage claim, 0.14.2 audit rows follow permissions, 0.14.3 every change needs a person, 0.14.4 certification audit rows, 0.14.5 saved certification warnings, 0.14.6 add a person words, 0.15.0 the manuals permission, 0.16.0 the stations and manufacturing permissions, 0.17.0 a scan station adds its scans, 0.17.1 audit rules for the Phase 6 tables, 0.17.2 the station keys audit rule)');

-- ---------------------------------------------------------------- foundation_current_client_id

select is(public.foundation_current_client_id(), null, 'nobody signed in: no client');

select pg_temp.sign_in('c0000000-0000-4000-8000-0000000000c2');
select is(public.foundation_current_client_id(), null, 'signed in with no users row: no client');
select pg_temp.sign_out();

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d5');
select is(public.foundation_current_client_id(), null, 'disabled user: no client');
select pg_temp.sign_out();

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d1');
select is(public.foundation_current_client_id(), 'd0000000-0000-4000-8000-00000000000d'::uuid,
          'active owner: their business');
select pg_temp.sign_out();

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d4');
select is(public.foundation_current_client_id(), 'd0000000-0000-4000-8000-00000000000d'::uuid,
          'invited user (signed in from the invite): their business');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the one office check (SPEC, Derek 2026-12-10)

create function pg_temp.office_admin(who text) returns text language sql as $$
  select format('%s: office %s, admin %s', who,
                public.foundation_caller_is_office()::text, public.foundation_caller_is_admin()::text);
$$;

select is(pg_temp.office_admin('nobody'), 'nobody: office false, admin false', 'nobody signed in: not office, not admin');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(pg_temp.office_admin('Dana'), 'Dana: office true, admin true', 'Dana (Grand River admin): office and admin');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is(pg_temp.office_admin('Priya'), 'Priya: office true, admin false', 'Priya (Grand River office): office, not admin');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.office_admin('Tom'), 'Tom: office false, admin false', 'Tom (Grand River tech): neither');
select pg_temp.sign_out();

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d1');
select is(pg_temp.office_admin('D admin'), 'D admin: office true, admin true', 'an active admin: office and admin');
select pg_temp.sign_out();
select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d2');
select is(pg_temp.office_admin('D office'), 'D office: office true, admin false', 'an active office person: office only');
select pg_temp.sign_out();
select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d3');
select is(pg_temp.office_admin('D tech'), 'D tech: office false, admin false', 'an active tech: neither');
select pg_temp.sign_out();
select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d4');
select is(pg_temp.office_admin('D invited admin'), 'D invited admin: office false, admin false',
          'an invited admin (not active yet): neither');
select pg_temp.sign_out();
select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d5');
select is(pg_temp.office_admin('D disabled'), 'D disabled: office false, admin false', 'a disabled person: neither');
select pg_temp.sign_out();
select pg_temp.sign_in('c0000000-0000-4000-8000-0000000000c2');
select is(pg_temp.office_admin('no users row'), 'no users row: office false, admin false',
          'signed in with no users row: neither');
select pg_temp.sign_out();

update public.clients set status = 'suspended' where id = 'd0000000-0000-4000-8000-00000000000d';
select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d1');
select is(pg_temp.office_admin('D admin, suspended'), 'D admin, suspended: office false, admin false',
          'an admin of a business that isn''t active: neither');
select pg_temp.sign_out();
update public.clients set status = 'active' where id = 'd0000000-0000-4000-8000-00000000000d';

select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
select is(pg_temp.office_admin('service key'), 'service key: office false, admin false',
          'the service key (our side): neither (it is not a person in a business)');
select pg_temp.sign_out();
-- ---------------------------------------------------------------- the one person check (SPEC "A person approves", Derek 2026-12-12)

create function pg_temp.as_caller(role text, claims jsonb) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', claims::text, true);
  execute format('set local role %I', role);
end $$;

select pg_temp.as_caller('authenticated', '{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated"}');
select is(public.foundation_caller_is_person(), true, 'Priya signed in (no agent mark): a person');
select pg_temp.sign_out();

select pg_temp.as_caller('authenticated', '{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "hbs_agent": true}');
select is(public.foundation_caller_is_person(), false, 'Priya''s token with the agent mark at the top level: not a person');
select pg_temp.sign_out();

select pg_temp.as_caller('authenticated', '{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "app_metadata": {"hbs_agent": true}}');
select is(public.foundation_caller_is_person(), false, 'Priya''s token with the agent mark in app_metadata: not a person');
select pg_temp.sign_out();

select pg_temp.as_caller('authenticated', '{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "hbs_agent": false, "app_metadata": {"hbs_agent": false}}');
select is(public.foundation_caller_is_person(), true, 'the agent mark set to false: still a person');
select pg_temp.sign_out();

select pg_temp.as_caller('anon', '{"role": "anon"}');
select is(public.foundation_caller_is_person(), false, 'anonymous: not a person');
select pg_temp.sign_out();

select pg_temp.as_caller('authenticated', '{"role": "authenticated"}');
select is(public.foundation_caller_is_person(), false, 'authenticated with no user id: not a person');
select pg_temp.sign_out();

select pg_temp.as_caller('service_role', '{"role": "service_role"}');
select is(public.foundation_caller_is_person(), false, 'the service key (our side): not a person');
select pg_temp.sign_out();

select is(public.foundation_caller_is_person(), false, 'postgres with no token (migrations, our side): not a person');
-- ---------------------------------------------------------------- the fixed lists are read-only

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d1');
select throws_ok($$insert into public.roles values ('boss', 'Boss', 'x')$$, '42501', null,
                 'an owner can''t add a role');
select throws_ok($$update public.plans set price_cents = 1 where code = 'solo'$$, '42501', null,
                 'an owner can''t change a plan price');
select throws_ok($$delete from public.module_versions$$, '42501', null,
                 'an owner can''t change module_versions');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- non-owners are blocked

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d2');  -- office
select throws_ok($$update public.users set role = 'office' where id = 'd0000000-0000-4000-8000-0000000000d3'$$,
                 '42501', 'Only an admin can change this.', 'office can''t change someone''s role');
select throws_ok($$update public.users set status = 'disabled' where id = 'd0000000-0000-4000-8000-0000000000d3'$$,
                 '42501', 'Only an admin can change this.', 'office can''t turn a user off');
select throws_ok($$update public.users set role = 'owner' where id = 'd0000000-0000-4000-8000-0000000000d2'$$,
                 '42501', 'Only an admin can change this.', 'office can''t make themself owner');
select throws_ok($$update public.clients set name = 'Renamed by office'$$,
                 '42501', 'Only an admin can change this.', 'office can''t change business settings');
select throws_ok($$update public.clients set time_zone = 'America/Vancouver'$$,
                 '42501', 'Only an admin can change this.', 'office can''t change the time zone');
select throws_ok($$delete from public.users where id = 'd0000000-0000-4000-8000-0000000000d3'$$,
                 '42501', 'Only an admin can change this.', 'office can''t remove a user');
select pg_temp.sign_out();

-- Before the tech tries: keep a copy of the other two people's rows, read as postgres.
create temp table others_before as
  select * from public.users
  where id in ('d0000000-0000-4000-8000-0000000000d2', 'd0000000-0000-4000-8000-0000000000d5');

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d3');  -- tech
select throws_ok($$update public.users set role = 'owner' where id = 'd0000000-0000-4000-8000-0000000000d3'$$,
                 '42501', 'Only an admin can change this.', 'tech can''t make themself owner');
select is(pg_temp.rows_changed($$update public.users set full_name = 'Someone Else' where id = 'd0000000-0000-4000-8000-0000000000d2'$$),
          0, 'tech can''t change another person''s name: the row is hidden, 0 rows changed (own only, C3)');
select is(pg_temp.rows_changed($$update public.users set status = 'active' where id = 'd0000000-0000-4000-8000-0000000000d5'$$),
          0, 'tech can''t turn a user back on: the row is hidden, 0 rows changed (own only, C3)');
select throws_ok($$update public.clients set currency = 'USD'$$,
                 '42501', 'Only an admin can change this.', 'tech can''t change business settings');
select lives_ok($$update public.users set full_name = 'Daniel Tech' where id = 'd0000000-0000-4000-8000-0000000000d3'$$,
                'tech can fix their own name');
select pg_temp.sign_out();

select results_eq(
  $$select * from public.users
    where id in ('d0000000-0000-4000-8000-0000000000d2', 'd0000000-0000-4000-8000-0000000000d5') order by id$$,
  $$select * from pg_temp.others_before order by id$$,
  'after the tech''s tries, the other people''s rows are unchanged in every field (read as postgres)');
select is((select full_name from public.users where id = 'd0000000-0000-4000-8000-0000000000d3'), 'Daniel Tech',
          'the tech''s own name change was saved');
select is((select role from public.users where id = 'd0000000-0000-4000-8000-0000000000d3'), 'tech',
          'no blocked change was saved');

-- ---------------------------------------------------------------- what an owner can and can't do

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d1');
select lives_ok($$update public.users set role = 'office' where id = 'd0000000-0000-4000-8000-0000000000d3'$$,
                'owner can change a role');
select lives_ok($$update public.users set status = 'active' where id = 'd0000000-0000-4000-8000-0000000000d5'$$,
                'owner can turn a user back on');
select lives_ok($$update public.clients set name = 'Roles Test D Ltd.', time_zone = 'America/Edmonton'$$,
                'owner can change business settings');
select throws_ok($$update public.clients set time_zone = 'Mars/Olympus'$$, '23514', null,
                 'the time zone must be a real zone name');
select throws_ok($$update public.clients set plan_code = 'solo'$$,
                 '42501', 'Only HorseBenchSuite can change this.', 'owner can''t change the plan');
select throws_ok($$update public.clients set status = 'closed'$$,
                 '42501', 'Only HorseBenchSuite can change this.', 'owner can''t change the business status');
select throws_ok($$update public.users set email = 'new@roles-d.test' where id = 'd0000000-0000-4000-8000-0000000000d3'$$,
                 '42501', 'Only HorseBenchSuite can change this.', 'owner can''t change a sign-in email');
select throws_ok($$insert into public.users (id, full_name, email, role, status)
                   values ('c0000000-0000-4000-8000-0000000000c2', 'Nobody', 'nobody@roles.test', 'tech', 'active')$$,
                 '42501', 'New people are added with an invite.', 'owner can''t add a user directly');
select pg_temp.sign_out();

select results_eq(
  $$select role, status from public.users where id in ('d0000000-0000-4000-8000-0000000000d3',
                                                     'd0000000-0000-4000-8000-0000000000d5') order by id$$,
  $$values ('office', 'active'), ('tech', 'active')$$,
  'the owner''s changes were saved');
select is((select name from public.clients where id = 'd0000000-0000-4000-8000-00000000000d'), 'Roles Test D Ltd.',
          'the owner''s settings change was saved');

-- ---------------------------------------------------------------- at least one active owner

-- d1 is the only active owner (d4 is an owner, but only invited).
select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d1');
select throws_ok($$update public.users set status = 'disabled' where id = 'd0000000-0000-4000-8000-0000000000d1'$$,
                 '23514', 'This business needs at least one admin.', 'the last owner can''t turn themself off');
select throws_ok($$update public.users set role = 'office' where id = 'd0000000-0000-4000-8000-0000000000d1'$$,
                 '23514', 'This business needs at least one admin.', 'the last owner can''t step down');
select throws_ok($$delete from public.users where id = 'd0000000-0000-4000-8000-0000000000d1'$$,
                 '23514', 'This business needs at least one admin.', 'the last owner can''t remove themself');
select pg_temp.sign_out();

select throws_ok($$update public.users set status = 'disabled' where id = 'd0000000-0000-4000-8000-0000000000d1'$$,
                 '23514', 'This business needs at least one admin.', 'our side can''t turn off the last owner either');
select throws_ok($$delete from public.users where id = 'd0000000-0000-4000-8000-0000000000d1'$$,
                 '23514', 'This business needs at least one admin.', 'our side can''t remove the last owner either');

-- With a second active owner, the first can step down.
select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d1');
select lives_ok($$update public.users set role = 'owner' where id = 'd0000000-0000-4000-8000-0000000000d2'$$,
                'owner can make office an owner');
select lives_ok($$update public.users set status = 'disabled' where id = 'd0000000-0000-4000-8000-0000000000d1'$$,
                'with another active owner, an owner can turn themself off');
select is(public.foundation_current_client_id(), null, 'the owner who turned themself off now has no client');
select pg_temp.sign_out();

select pg_temp.sign_in('d0000000-0000-4000-8000-0000000000d2');
select throws_ok($$update public.users set status = 'disabled' where id = 'd0000000-0000-4000-8000-0000000000d2'$$,
                 '23514', 'This business needs at least one admin.', 'the new last owner can''t turn themself off');
select pg_temp.sign_out();

select * from finish();
rollback;
