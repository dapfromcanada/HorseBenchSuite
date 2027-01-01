-- inventory's setup step "Parts" (modules/inventory/SPEC.md "Setup step"; docs/CONTRACTS.md §9):
-- a brand-new business with the add-on is not done until it has an active location, and
-- allocating or receiving is blocked with "Add a stock location first."; Grand River is done; a
-- business without the add-on is not done (the step isn't in its list). Everything is rolled back.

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
create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, 'active');
$$;

-- ---------------------------------------------------------------- registered

select is((select array[title, screen] from public.setup_steps where module = 'inventory'),
          array['Parts', '/m/inventory/setup'], 'inventory''s setup step "Parts" is registered');
select ok((select required and add_on and after = array['foundation'] from public.setup_steps where module = 'inventory'),
          'required (when on), an add-on, after foundation');
select ok((select not core from public.modules where code = 'inventory'), 'inventory is an add-on, not core');
-- The shop-facing name (Derek, 2026-12-09): the menu says "Parts", never "Inventory".
select is((select name from public.modules where code = 'inventory'), 'Parts', 'the module''s name is "Parts" (the menu word)');
select is((select version from public.module_versions where module = 'inventory'), '0.8.2',
          'module_versions: inventory 0.8.2 (0.1.0 slice k; 0.2.0 part prices, the office check, view barriers; 0.2.1 cost and price limit; 0.2.2 a person changes prices; 0.2.3 Phase 4 words; 0.3.0 permissions; 0.4.0 parts per work order; 0.5.0 to-buy list; 0.6.0 parts past the shelf and Move stock; 0.6.1 audit D9; 0.7.0 a person for every change, audit D3; 0.7.1 explore fixes; 0.7.2 cost kept when hidden; 0.8.0 production stock moves; 0.8.1 made part to the first location by name; 0.8.2 part stock for one business)');

-- ---------------------------------------------------------------- Grand River: done

-- The seed puts Grand River's parts in "Shop" (shell's seed, slice k). Until that seed is in, the
-- step is checked with a location added here; check_seed checks the seed's own "Shop".
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select diag('Grand River has no location in this seed yet: adding "Shop" for this test')
  where not exists (select 1 from public.inventory_locations where not archived);
insert into public.inventory_locations (name)
  select 'Shop' where not exists (select 1 from public.inventory_locations where not archived);
select results_eq($$select done, missing from public.inventory_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Grand River: done');
select ok((select done from public.foundation_setup_overview() where module = 'inventory'),
          'Grand River''s setup list shows Parts done');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Other Shop: off

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select results_eq($$select done, missing from public.inventory_setup_status()$$,
                  $$values (false, array['Parts isn''t turned on for this business.'])$$, 'Other Shop (off): not done, says why');
select is((select count(*) from public.foundation_setup_overview() where module = 'inventory'), 0::bigint,
          'and Parts isn''t in its setup list');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a brand-new business with the add-on

insert into public.clients (id, name, plan_code) values ('c8000000-0000-4000-8000-0000000000c8', 'Parts Setup P', 'team_5');
select public.foundation_turn_module_on('c8000000-0000-4000-8000-0000000000c8', m.code) from public.modules m where m.core;
select public.foundation_turn_module_on('c8000000-0000-4000-8000-0000000000c8', 'inventory');
select pg_temp.make_user('c8000000-0000-4000-8000-0000000008c1', 'c8000000-0000-4000-8000-0000000000c8',
                         'owner@parts-p.test', 'Pat Owner', 'owner');

select pg_temp.sign_in('c8000000-0000-4000-8000-0000000008c1');
select results_eq($$select done, missing from public.inventory_setup_status()$$,
                  $$values (false, array['Add a stock location first.'])$$, 'a brand-new business: not done, says what''s missing');
select results_eq($$select done, required from public.foundation_setup_overview() where module = 'inventory'$$,
                  $$values (false, true)$$, 'the setup list carries it: required, not done');

-- Parts can be added without a location (nothing blocked), but not received.
select lives_ok($$insert into public.inventory_items (part_number, name) values ('P-1', 'First part')$$,
                'a part can be added before any location');
select throws_ok($$insert into public.inventory_moves (item_id, kind, qty) select id, 'receive', 1 from public.inventory_items$$,
                 '23514', 'Add a stock location first.', 'receiving before any location is refused');

-- Allocating needs a job: a customer, a job type, a first job number.
select public.customers_add_customer('Setup Farm', null, null, null, null, 'Barn', null, null, null, null, null);
insert into public.job_types (name) values ('Repair');
insert into public.job_numbers (next_number) values (1);
insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, (select id from public.job_types), 'First job'
  from public.customers c join public.customer_sites s on s.customer_id = c.id;
select throws_ok($$select public.inventory_allocate((select id from public.jobs), (select id from public.inventory_items), 1, null)$$,
                 '23514', 'Add a stock location first.', 'allocating before any location is refused');

select lives_ok($$insert into public.inventory_locations (name) values ('Shop')$$, 'the admin adds "Shop"');
select results_eq($$select done, missing from public.inventory_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'with a location: done');
update public.inventory_locations set archived = true;
select results_eq($$select done, missing from public.inventory_setup_status()$$,
                  $$values (false, array['Add a stock location first.'])$$, 'its only location archived: not done again');
select pg_temp.sign_out();

select is((select count(*) from public.inventory_setup_status()), 0::bigint, 'nobody signed in: no row');

select * from finish();
rollback;
