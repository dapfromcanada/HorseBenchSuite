-- Foundation's setup step: business details, the setup list, and the views
-- (modules/foundation/SPEC.md, "Setup step", "Rules", "Functions offered"; docs/CONTRACTS.md §9).
--
-- Uses the fake shops from the seed (both "setup done") and makes its own business,
-- "Setup Test S", for the brand-new case. Everything is rolled back.
--
-- UNTIL THE SEED HAS THEM: the fake shops' business details are filled in at the top of this
-- file (only where still empty), marked below. Once the seed has them, those lines change nothing.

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

create function pg_temp.done() returns boolean language sql as $$
  select done from public.foundation_setup_status()
$$;

create function pg_temp.missing() returns text[] language sql as $$
  select missing from public.foundation_setup_status()
$$;

-- ---------------------------------------------------------------- the fake shops
-- UNTIL THE SEED HAS THEM: the fake shops' business details (SPEC "The fake test shop").
update public.clients set legal_name = 'Grand River Machine & Repair Ltd.', street = '120 Riverbend Rd',
       city = 'Cambridge', province = 'ON', postal_code = 'N1R 0A1', phone = '519-555-0142',
       tax_number = '123456789RT0001', tax_registered = true
where id = 'd1000000-0000-4000-8000-000000000000' and legal_name is null;
update public.clients set legal_name = 'Other Shop Inc.', street = '8 Sample Ave',
       city = 'Red Deer', province = 'AB', postal_code = 'T4N 0A1', phone = '403-555-0199',
       tax_number = '987654321RT0001', tax_registered = true
where id = 'd2000000-0000-4000-8000-000000000000' and legal_name is null;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select ok(pg_temp.done(), 'Grand River''s foundation_setup_status() says done');
select is(pg_temp.missing(), '{}'::text[], 'Grand River: nothing missing');
select pg_temp.sign_out();
select ok((select setup_done_at is not null from public.clients where id = 'd1000000-0000-4000-8000-000000000000'),
          'Grand River: setup_done_at is set');

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select ok(pg_temp.done(), 'Other Shop''s foundation_setup_status() says done (asked by its tech)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a brand-new business

insert into public.clients (id, name, plan_code) values
  ('5e000000-0000-4000-8000-00000000005e', 'Setup Test S', 'team_5');
select pg_temp.make_user('5e000000-0000-4000-8000-0000000005e1', '5e000000-0000-4000-8000-00000000005e',
                         'owner@setup-s.test', 'Sam Owner', 'owner', 'active');
select pg_temp.make_user('5e000000-0000-4000-8000-0000000005e2', '5e000000-0000-4000-8000-00000000005e',
                         'office@setup-s.test', 'Sid Office', 'office', 'active');
select pg_temp.make_user('5e000000-0000-4000-8000-0000000005e3', '5e000000-0000-4000-8000-00000000005e',
                         'tech@setup-s.test', 'Sue Tech', 'tech', 'active');

select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
select ok(not pg_temp.done(), 'a brand-new business''s foundation_setup_status() says not done');
select is(pg_temp.missing(),
          array['Add your legal business name.', 'Add your street address.', 'Add your city.',
                'Choose your province or territory.', 'Add your postal code.', 'Add your phone number.',
                'Add your GST/HST number, or tick ''Not registered for GST/HST''.'],
          'a brand-new business: every missing field is listed, in the screen''s order');

-- Each bad value is refused with its message, and nothing is saved.
select throws_ok(
  $$update public.clients set province = 'XX'$$,
  '23514', 'Province must be a Canadian province or territory.', 'a province that isn''t Canadian is refused');
select throws_ok(
  $$update public.clients set province = 'NY'$$,
  '23514', 'Province must be a Canadian province or territory.', 'a US state is refused');
select throws_ok(
  $$update public.clients set postal_code = '12345'$$,
  '23514', 'Postal code looks like A1A 1A1.', 'a postal code not in A1A 1A1 form is refused');
select throws_ok(
  $$update public.clients set postal_code = 'D1A 1A1'$$,
  '23514', 'Postal code looks like A1A 1A1.', 'a postal code with a letter Canada never uses first (D) is refused');
select throws_ok(
  $$update public.clients set tax_number = '12345RT0001', tax_registered = true$$,
  '23514', 'GST/HST number looks like 123456789RT0001.', 'a GST/HST number not in 123456789RT0001 form is refused');
select throws_ok(
  $$update public.clients set tax_registered = true, tax_number = null$$,
  '23514', 'Enter your GST/HST number, or tick ''Not registered for GST/HST''.',
  '"registered" with no number is refused');
select throws_ok(
  $$update public.clients set tax_registered = true, tax_number = '   '$$,
  '23514', 'Enter your GST/HST number, or tick ''Not registered for GST/HST''.',
  '"registered" with a blank number is refused');
select throws_ok(
  $$update public.clients set tax_registered = false, tax_number = '123456789RT0001'$$,
  '23514', 'Leave the GST/HST number empty when you''re not registered for GST/HST.',
  '"not registered" with a number is refused');
select pg_temp.sign_out();
select ok((select province is null and postal_code is null and tax_number is null and tax_registered is null
           from public.clients where id = '5e000000-0000-4000-8000-00000000005e'),
          'nothing was saved by the refused tries');

-- Only an admin saves business details.
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e2');
select throws_ok($$update public.clients set legal_name = 'Office Was Here Ltd.'$$,
                 '42501', 'Only an admin can change this.', 'the office user can''t save business details');
select pg_temp.sign_out();
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e3');
select throws_ok($$update public.clients set phone = '555-0000'$$,
                 '42501', 'Only an admin can change this.', 'a tech can''t save business details');
select pg_temp.sign_out();

-- Another business's details: not even seen, so nothing changes.
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
update public.clients set legal_name = 'Hijacked Ltd.' where id = 'd2000000-0000-4000-8000-000000000000';
select pg_temp.sign_out();
select is((select legal_name from public.clients where id = 'd2000000-0000-4000-8000-000000000000'),
          'Other Shop Inc.', 'an admin can''t save another business''s details (0 rows changed)');

-- Part done: still not done, the rest listed.
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
select lives_ok(
  $$update public.clients set legal_name = '  Setup Test S Ltd. ', street = '1 Main St', city = 'Guelph',
           province = 'on', postal_code = 'n1h2a1'$$,
  'the admin saves part of the details');
select ok(not pg_temp.done(), 'part done is not done');
select is(pg_temp.missing(),
          array['Add your phone number.', 'Add your GST/HST number, or tick ''Not registered for GST/HST''.'],
          'part done: only what''s still missing is listed');
select pg_temp.sign_out();
select is((select array[legal_name, province, postal_code] from public.clients
           where id = '5e000000-0000-4000-8000-00000000005e'),
          array['Setup Test S Ltd.', 'ON', 'N1H 2A1'],
          'saved values are tidied: spaces trimmed, province and postal code in capitals, the postal code space added');
select ok((select setup_done_at is null from public.clients where id = '5e000000-0000-4000-8000-00000000005e'),
          'part done: setup_done_at stays empty');

-- Not registered: done without a number.
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
select lives_ok($$update public.clients set phone = '519-555-0100', tax_registered = false$$,
                'the admin finishes with "Not registered for GST/HST"');
select ok(pg_temp.done(), 'all filled in and not registered: done');
select is(pg_temp.missing(), '{}'::text[], 'done: nothing missing');
-- The app can't fake "done": setup_done_at is the database's.
update public.clients set setup_done_at = '2000-01-01';
select pg_temp.sign_out();
select ok((select setup_done_at > '2001-01-01' from public.clients where id = '5e000000-0000-4000-8000-00000000005e'),
          'setup_done_at is set by the database when the details are done, not by the app');

-- The same screen changes them later: registering with a number keeps it done.
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
select lives_ok($$update public.clients set tax_registered = true, tax_number = '111222333 rt 0001'$$,
                'the admin changes to registered, with a number');
select ok(pg_temp.done(), 'still done after the change');
select pg_temp.sign_out();
select is((select tax_number from public.clients where id = '5e000000-0000-4000-8000-00000000005e'),
          '111222333RT0001', 'the GST/HST number is saved in capitals with no spaces');

-- Clearing a required field makes it not done again.
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
update public.clients set phone = '';
select ok(not pg_temp.done(), 'clearing the phone number makes setup not done again');
select pg_temp.sign_out();
select ok((select setup_done_at is null and phone is null from public.clients where id = '5e000000-0000-4000-8000-00000000005e'),
          'cleared: phone saved as empty and setup_done_at emptied');

-- ---------------------------------------------------------------- setup_steps: migrations only

select is((select array[title, screen] from public.setup_steps where module = 'foundation'),
          array['Business details', '/setup/business-details'],
          'foundation''s setup step is registered: "Business details" and its screen');
select ok((select required and not add_on and after = '{}' from public.setup_steps where module = 'foundation'),
          'foundation''s step is required, not an add-on, and comes first (no after)');

select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
select throws_ok(
  $$select public.foundation_register_setup_step('foundation', 'Sneaky', false, '{}', '/x', false)$$,
  '42501', null, 'an admin can''t call foundation_register_setup_step');
select throws_ok(
  $$insert into public.setup_steps (module, title, required, after, screen, add_on) values ('ai', 'x', false, '{}', '/x', true)$$,
  '42501', null, 'an admin can''t add a setup_steps row');
select throws_ok(
  $$update public.setup_steps set required = false where module = 'foundation'$$,
  '42501', null, 'an admin can''t change a setup_steps row');
select throws_ok(
  $$delete from public.setup_steps where module = 'foundation'$$,
  '42501', null, 'an admin can''t delete a setup_steps row');
select pg_temp.sign_out();
select pg_temp.sign_in_service();
select throws_ok(
  $$select public.foundation_register_setup_step('foundation', 'Sneaky', false, '{}', '/x', false)$$,
  '42501', null, 'the service key can''t register a setup step either (migrations only)');
select pg_temp.sign_out();
select is((select title from public.setup_steps where module = 'foundation'), 'Business details',
          'foundation''s step is unchanged after every refused try');

-- ---------------------------------------------------------------- the setup list (overview)

-- A test step for an add-on that needs foundation's step first (as a migration would add it).
select lives_ok(
  $$select public.foundation_register_setup_step('inventory', 'Stock locations', true, array['foundation'], '/setup/stock', true)$$,
  'a migration (postgres) registers a setup step');
select throws_ok(
  $$select public.foundation_register_setup_step('no_such_module', 'x', true, '{}', '/x', false)$$,
  '23503', null, 'a setup step for a module that doesn''t exist is refused');

insert into public.clients (id, name, plan_code) values
  ('5f000000-0000-4000-8000-00000000005f', 'Setup Test T', 'team_5');
select pg_temp.make_user('5f000000-0000-4000-8000-0000000005f1', '5f000000-0000-4000-8000-00000000005f',
                         'owner@setup-t.test', 'Tia Owner', 'owner', 'active');
select public.foundation_turn_module_on('5f000000-0000-4000-8000-00000000005f', 'inventory');

select pg_temp.sign_in('5f000000-0000-4000-8000-0000000005f1');
select is((select array_agg(module order by step_no) from public.foundation_setup_overview()),
          array['foundation', 'inventory'], 'the setup list: foundation first, then the inventory step');
select ok((select can_start and not done from public.foundation_setup_overview() where module = 'foundation'),
          'foundation''s step can start right away and isn''t done');
select ok((select not can_start from public.foundation_setup_overview() where module = 'inventory'),
          'the inventory step can''t start before foundation''s step is done');
select is((select missing from public.foundation_setup_overview() where module = 'foundation'),
          (select missing from public.foundation_setup_status()),
          'each step carries its module''s own setup_status() result');
update public.clients set legal_name = 'T Ltd.', street = '2 Main St', city = 'Guelph', province = 'ON',
       postal_code = 'N1H 2A2', phone = '519-555-0101', tax_registered = false;
select ok((select done from public.foundation_setup_overview() where module = 'foundation'),
          'after the details are saved, foundation''s step is done');
select ok((select can_start from public.foundation_setup_overview() where module = 'inventory'),
          'and the inventory step can start');
select pg_temp.sign_out();

-- A business with inventory off doesn't get the inventory step.
select pg_temp.sign_in('5e000000-0000-4000-8000-0000000005e1');
select is((select array_agg(module order by step_no) from public.foundation_setup_overview()),
          array['foundation'], 'a module that''s off has no step in the setup list');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the views

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select results_eq(
  $$select id, name, time_zone, currency, status from public.foundation_client_v1$$,
  $$values ('d2000000-0000-4000-8000-000000000000'::uuid, 'Other Shop'::text, 'America/Edmonton'::text, 'CAD'::text, 'active'::text)$$,
  'foundation_client_v1: only the signed-in person''s own business');
select results_eq(
  $$select legal_name, province, postal_code, tax_registered from public.foundation_business_v1$$,
  $$values ('Other Shop Inc.'::text, 'AB'::text, 'T4N 0A1'::text, true)$$,
  'foundation_business_v1: only the own business''s details');
select is((select count(*) from public.foundation_user_v1
           where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'foundation_user_v1: no one from another business');
select ok((select count(*) from public.foundation_user_v1) >= 2, 'foundation_user_v1: the own business''s people');
select throws_ok($$update public.foundation_business_v1 set legal_name = 'x'$$, '42501', null,
                 'the views are read-only');
select pg_temp.sign_out();

select * from finish();
rollback;
