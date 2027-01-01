-- Manufacturing, slice 6.3: every rule in modules/manufacturing/SPEC.md "Rules to enforce", the
-- setup step, the module row and the order numbers. Uses the seed's fake shops (Grand River:
-- Dana admin, Priya office, Tom and Sofia techs; Other Shop: Olive admin), turns Manufacturing on
-- inside the test and adds its own parts. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_in_agent(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- Grand River d1..., Other Shop d2...
-- Dana d1..01 (admin), Priya d1..02 (office), Sofia d1..04 (tech, Welding), Tom d1..05 (tech, no Welding),
-- Olive d2..01 (admin).

-- ---------------------------------------------------------------- the module row, version, setup step

select is((select version from public.module_versions where module = 'manufacturing'), '0.2.0',
          'module_versions: manufacturing 0.2.0 (Phase 6 audit fixes)');
select ok((select built from public.modules where code = 'manufacturing'), 'manufacturing is marked built');
select is((select array[title, screen] from public.setup_steps where module = 'manufacturing'),
          array['Products to make', '/m/manufacturing'], 'the setup step is registered');
select ok((select not required and add_on and after = array['foundation', 'inventory']
           from public.setup_steps where module = 'manufacturing'),
          'not required, an add-on, after foundation and inventory');

-- ---------------------------------------------------------------- our side: the shops and parts

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'inventory');

insert into public.inventory_locations (id, client_id, name) values
  ('e6300000-0000-4000-8000-00000000a001', 'd1000000-0000-4000-8000-000000000000', 'MFG test bay'),
  ('e6300000-0000-4000-8000-00000000b001', 'd2000000-0000-4000-8000-000000000000', 'Other bay');
insert into public.inventory_items (id, client_id, part_number, name, unit) values
  ('e6300000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000000', 'MT-CART',  'Test cart', 'each'),
  ('e6300000-0000-4000-8000-000000000002', 'd1000000-0000-4000-8000-000000000000', 'MT-FRAME', 'Test frame', 'each'),
  ('e6300000-0000-4000-8000-000000000003', 'd1000000-0000-4000-8000-000000000000', 'MT-TUBE',  'Test tube', 'm'),
  ('e6300000-0000-4000-8000-000000000004', 'd1000000-0000-4000-8000-000000000000', 'MT-WHEEL', 'Test wheel', 'each'),
  ('e6300000-0000-4000-8000-000000000005', 'd1000000-0000-4000-8000-000000000000', 'MT-BARE',  'Product with no bill', 'each'),
  ('e6300000-0000-4000-8000-000000000006', 'd1000000-0000-4000-8000-000000000000', 'MT-OLD',   'Archived product', 'each'),
  ('e6300000-0000-4000-8000-000000000011', 'd1000000-0000-4000-8000-000000000000', 'MT-L1', 'Level 1', 'each'),
  ('e6300000-0000-4000-8000-000000000012', 'd1000000-0000-4000-8000-000000000000', 'MT-L2', 'Level 2', 'each'),
  ('e6300000-0000-4000-8000-000000000013', 'd1000000-0000-4000-8000-000000000000', 'MT-L3', 'Level 3', 'each'),
  ('e6300000-0000-4000-8000-000000000014', 'd1000000-0000-4000-8000-000000000000', 'MT-L4', 'Level 4', 'each'),
  ('e6300000-0000-4000-8000-000000000015', 'd1000000-0000-4000-8000-000000000000', 'MT-L5', 'Level 5', 'each'),
  ('e6300000-0000-4000-8000-000000000016', 'd1000000-0000-4000-8000-000000000000', 'MT-L6', 'Level 6', 'each'),
  ('e6300000-0000-4000-8000-000000000017', 'd1000000-0000-4000-8000-000000000000', 'MT-L0', 'Level 0', 'each'),
  ('e6300000-0000-4000-8000-000000000021', 'd2000000-0000-4000-8000-000000000000', 'OS-PART', 'Other Shop part', 'each');
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason) values
  ('d1000000-0000-4000-8000-000000000000', 'e6300000-0000-4000-8000-000000000003', 'receive', 10, 'e6300000-0000-4000-8000-00000000a001', 'test stock'),
  ('d1000000-0000-4000-8000-000000000000', 'e6300000-0000-4000-8000-000000000004', 'receive', 3, 'e6300000-0000-4000-8000-00000000a001', 'test stock');

-- Other Shop's ids, read as our side (signed in, its rows are hidden).
create temporary table other_ids on commit drop as
  select (select id from public.certification_kinds where client_id = 'd2000000-0000-4000-8000-000000000000' and name = 'Welding') as welding,
         (select id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' order by number limit 1) as job;
grant select on other_ids to authenticated;
select isnt((select welding from other_ids), null, 'Other Shop has a Welding certification kind');
select isnt((select job from other_ids), null, 'Other Shop has a job');

-- Order numbers don't depend on the seed's orders: Grand River's new orders follow its highest
-- number so far, and Other Shop's orders are cleared (inside this rollback) to check a first order.
create temporary table order_start on commit drop as
  select coalesce(max(number), 5000) as n from public.mfg_orders where client_id = 'd1000000-0000-4000-8000-000000000000';
grant select on order_start to authenticated;
delete from public.mfg_order_steps where client_id = 'd2000000-0000-4000-8000-000000000000';
delete from public.mfg_orders where client_id = 'd2000000-0000-4000-8000-000000000000';
select is((select count(*) from public.mfg_orders where client_id = 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'Other Shop has no orders');

-- ---------------------------------------------------------------- module on

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok($$insert into public.mfg_products (part_id) values ('e6300000-0000-4000-8000-000000000021')$$,
                 '42501', 'Manufacturing isn''t turned on for your business.',
                 'Other Shop (Manufacturing off): adding a product is refused');
select throws_ok($$select public.mfg_start_order(gen_random_uuid())$$,
                 '42501', 'Manufacturing isn''t turned on for your business.', 'and starting an order');
select results_eq($$select done, missing from public.manufacturing_setup_status()$$,
                  $$values (false, array['Manufacturing isn''t turned on for your business.'])$$,
                  'setup status says why');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- who plans

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$insert into public.mfg_products (part_id) values ('e6300000-0000-4000-8000-000000000001')$$,
                 '42501', 'You can''t plan production. Ask an admin to turn it on for you.',
                 'Tom (tech, switch off by default) can''t add a product');
select pg_temp.sign_out();

select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000001');
select throws_ok($$insert into public.mfg_products (part_id) values ('e6300000-0000-4000-8000-000000000001')$$,
                 '42501', 'A person has to do this.', 'Dana''s agent can''t add a product');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$insert into public.mfg_products (id, part_id) values
                  ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000001'),
                  ('e6300000-0000-4000-8000-0000000000c2', 'e6300000-0000-4000-8000-000000000002')$$,
                'Dana (admin) adds the cart and the frame as products');
select is((select created_by from public.mfg_products where id = 'e6300000-0000-4000-8000-0000000000c1'),
          'd1000000-0000-4000-8000-000000000001'::uuid, 'created_by is Dana');
select throws_ok($$insert into public.mfg_products (part_id) values ('e6300000-0000-4000-8000-000000000001')$$,
                 '23505', 'That part is already a product.', 'one product per part');
select throws_ok($$insert into public.mfg_products (part_id) values ('e6300000-0000-4000-8000-000000000021')$$,
                 '42501', 'That part isn''t in this business.', 'another business''s part: not found');
select throws_ok($$delete from public.mfg_products where id = 'e6300000-0000-4000-8000-0000000000c1'$$,
                 '42501', 'Archive the product instead.', 'a product is archived, not deleted');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into public.mfg_products (id, part_id) values
                  ('e6300000-0000-4000-8000-0000000000c5', 'e6300000-0000-4000-8000-000000000005'),
                  ('e6300000-0000-4000-8000-0000000000c6', 'e6300000-0000-4000-8000-000000000006')$$,
                'Priya (office, switch on by default) adds products');
select pg_temp.sign_out();

-- Tom with his own switch on may plan.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'manufacturing', true);
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select lives_ok($$insert into public.mfg_products (id, part_id) values
                  ('e6300000-0000-4000-8000-0000000000d0', 'e6300000-0000-4000-8000-000000000017')$$,
                'Tom with the manufacturing switch on may add a product');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'manufacturing', null);

-- ---------------------------------------------------------------- quantities

select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000004', 0)$$,
                 '23514', 'Enter a quantity above 0.', 'a line of 0 is refused');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000004', -1)$$,
                 '23514', 'Enter a quantity above 0.', 'a line below 0 is refused');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000003', 1.2345)$$,
                 '23514', 'Enter a quantity above 0.', 'a line with more than 3 decimals is refused');
select lives_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty) values
                  ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000002', 1),
                  ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000004', 4),
                  ('e6300000-0000-4000-8000-0000000000c2', 'e6300000-0000-4000-8000-000000000003', 2.125)$$,
                'the cart: 1 frame and 4 wheels; the frame: 2.125 m of tube');
select is((select array_agg(position order by position) from public.mfg_bom_lines
           where product_id = 'e6300000-0000-4000-8000-0000000000c1'), array[1, 2], 'lines are numbered in order');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000021', 1)$$,
                 '42501', 'That part isn''t in this business.', 'another business''s part in a bill: not found');

-- ---------------------------------------------------------------- no loops

select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000001', 1)$$,
                 '23514', 'A product can''t be part of itself.', 'the cart in its own bill');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000c2', 'e6300000-0000-4000-8000-000000000001', 1)$$,
                 '23514', 'A product can''t be part of itself.', 'the cart in the frame''s bill (a loop one level down)');
select throws_ok($$update public.mfg_bom_lines set part_id = 'e6300000-0000-4000-8000-000000000001'
                   where product_id = 'e6300000-0000-4000-8000-0000000000c2'$$,
                 '23514', 'A product can''t be part of itself.', 'changing a line into a loop is refused too');

-- ---------------------------------------------------------------- levels

insert into public.mfg_products (id, part_id) values
  ('e6300000-0000-4000-8000-0000000000d1', 'e6300000-0000-4000-8000-000000000011'),
  ('e6300000-0000-4000-8000-0000000000d2', 'e6300000-0000-4000-8000-000000000012'),
  ('e6300000-0000-4000-8000-0000000000d3', 'e6300000-0000-4000-8000-000000000013'),
  ('e6300000-0000-4000-8000-0000000000d4', 'e6300000-0000-4000-8000-000000000014'),
  ('e6300000-0000-4000-8000-0000000000d5', 'e6300000-0000-4000-8000-000000000015'),
  ('e6300000-0000-4000-8000-0000000000d6', 'e6300000-0000-4000-8000-000000000016');
select lives_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty) values
                  ('e6300000-0000-4000-8000-0000000000d1', 'e6300000-0000-4000-8000-000000000012', 1),
                  ('e6300000-0000-4000-8000-0000000000d2', 'e6300000-0000-4000-8000-000000000013', 1),
                  ('e6300000-0000-4000-8000-0000000000d3', 'e6300000-0000-4000-8000-000000000014', 1),
                  ('e6300000-0000-4000-8000-0000000000d4', 'e6300000-0000-4000-8000-000000000015', 1),
                  ('e6300000-0000-4000-8000-0000000000d5', 'e6300000-0000-4000-8000-000000000004', 1)$$,
                'a bill 5 levels deep (L1 to L5, then a wheel) is fine');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000d5', 'e6300000-0000-4000-8000-000000000016', 1)$$,
                 '23514', 'Keep a bill to 5 levels or fewer.', 'a 6th level below is refused');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000d0', 'e6300000-0000-4000-8000-000000000011', 1)$$,
                 '23514', 'Keep a bill to 5 levels or fewer.', 'and a 6th level on top');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty)
                   values ('e6300000-0000-4000-8000-0000000000d5', 'e6300000-0000-4000-8000-000000000013', 1)$$,
                 '23514', 'A product can''t be part of itself.', 'a loop three levels down is a loop');

-- ---------------------------------------------------------------- routing

select throws_ok($$insert into public.mfg_routing_steps (product_id, name) values ('e6300000-0000-4000-8000-0000000000c1', '  ')$$,
                 '23514', 'Name the step in 60 characters or fewer.', 'a blank step name');
select throws_ok($$insert into public.mfg_routing_steps (product_id, name) values ('e6300000-0000-4000-8000-0000000000c1', repeat('x', 61))$$,
                 '23514', 'Name the step in 60 characters or fewer.', 'a step name over 60');
select throws_ok($$insert into public.mfg_routing_steps (product_id, name, setup_minutes) values ('e6300000-0000-4000-8000-0000000000c1', 'Cut', -1)$$,
                 '23514', 'Enter minutes of 0 or more.', 'minutes below 0');
select throws_ok(format($$insert into public.mfg_routing_steps (product_id, name, cert_type_id) values ('e6300000-0000-4000-8000-0000000000c1', 'Weld', %L)$$,
                        (select welding from other_ids)),
                 '42501', 'That certification isn''t in this business.', 'another business''s certification');
select lives_ok(format($$insert into public.mfg_routing_steps (id, product_id, name, setup_minutes, run_minutes_each, cert_type_id) values
                         ('e6300000-0000-4000-8000-0000000000e1', 'e6300000-0000-4000-8000-0000000000c1', ' Cut ', 10, 5, null),
                         ('e6300000-0000-4000-8000-0000000000e2', 'e6300000-0000-4000-8000-0000000000c1', 'Weld', 15, 20, %L),
                         ('e6300000-0000-4000-8000-0000000000e3', 'e6300000-0000-4000-8000-0000000000c1', 'Assemble', 0, 12, null)$$,
                       (select id from public.certification_kinds where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Welding')),
                'the cart''s routing: Cut, Weld (Welding), Assemble');
select results_eq($$select name, position from public.mfg_routing_steps where product_id = 'e6300000-0000-4000-8000-0000000000c1' order by position$$,
                  $$values ('Cut', 1), ('Weld', 2), ('Assemble', 3)$$, 'names trimmed, steps numbered in order');

-- ---------------------------------------------------------------- setup status

select results_eq($$select done, missing from public.manufacturing_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Grand River: a product with a bill and steps: done');
select results_eq($$select done from public.foundation_setup_overview() where module = 'manufacturing'$$,
                  $$values (true)$$, 'Grand River: the setup list shows "Products to make" done');

-- ---------------------------------------------------------------- orders

select throws_ok($$insert into public.mfg_orders (product_id, qty) values ('e6300000-0000-4000-8000-0000000000c1', 0)$$,
                 '23514', 'Enter a quantity above 0.', 'an order of 0');
select throws_ok($$insert into public.mfg_orders (product_id, qty) values ('e6300000-0000-4000-8000-0000000000c1', 1.0001)$$,
                 '23514', 'Enter a quantity above 0.', 'an order with more than 3 decimals');
update public.mfg_products set archived_at = now() where id = 'e6300000-0000-4000-8000-0000000000c6';
select throws_ok($$insert into public.mfg_orders (product_id, qty) values ('e6300000-0000-4000-8000-0000000000c6', 1)$$,
                 '23514', 'That product is archived.', 'a new order for an archived product');
select lives_ok($$insert into public.mfg_orders (id, product_id, qty, due_on, job_id, status, number) values
                  ('e6300000-0000-4000-8000-0000000000f1', 'e6300000-0000-4000-8000-0000000000c1', 2, '2027-01-15',
                   (select id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1),
                   'done', 1)$$,
                'Dana opens an order for 2 carts, linked to a job');
select results_eq($$select number, status, created_by from public.mfg_orders where id = 'e6300000-0000-4000-8000-0000000000f1'$$,
                  $$select n + 1, 'planned', 'd1000000-0000-4000-8000-000000000001'::uuid from order_start$$,
                  'a new order gets the highest number so far + 1 and is planned (the app can''t set either)');
insert into public.mfg_orders (id, product_id, qty) values
  ('e6300000-0000-4000-8000-0000000000f2', 'e6300000-0000-4000-8000-0000000000c5', 1),
  ('e6300000-0000-4000-8000-0000000000f3', 'e6300000-0000-4000-8000-0000000000c1', 1);
select is((select number from public.mfg_orders where id = 'e6300000-0000-4000-8000-0000000000f2'), (select n + 2 from order_start), 'the next is one more');
select throws_ok($$insert into public.mfg_orders (product_id, qty, job_id) values ('e6300000-0000-4000-8000-0000000000c1', 1,
                   (select job from other_ids))$$,
                 '42501', 'That job isn''t in this business.', 'another business''s job: not found');
select throws_ok($$update public.mfg_orders set status = 'started' where id = 'e6300000-0000-4000-8000-0000000000f1'$$,
                 '42501', 'Use Start, Finish or Cancel to change an order''s status.', 'status isn''t written directly');
select throws_ok($$delete from public.mfg_orders where id = 'e6300000-0000-4000-8000-0000000000f1'$$,
                 '42501', 'Cancel the order instead.', 'an order is cancelled, not deleted');
select lives_ok($$update public.mfg_orders set qty = 3 where id = 'e6300000-0000-4000-8000-0000000000f1'$$,
                'a planned order''s quantity can change');
update public.mfg_orders set qty = 2 where id = 'e6300000-0000-4000-8000-0000000000f1';

-- Product needs a bill
select throws_ok($$select public.mfg_start_order('e6300000-0000-4000-8000-0000000000f2')$$,
                 '23514', 'Add the parts this product is made of first.', 'starting an order for a product with no bill');
select is((select status from public.mfg_orders where id = 'e6300000-0000-4000-8000-0000000000f2'), 'planned', 'and it stays planned');
select pg_temp.sign_out();

-- Who plans: start and finish
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$select public.mfg_start_order('e6300000-0000-4000-8000-0000000000f1')$$,
                 '42501', 'You can''t plan production. Ask an admin to turn it on for you.', 'Tom can''t start an order');
select throws_ok($$insert into public.mfg_orders (product_id, qty) values ('e6300000-0000-4000-8000-0000000000c1', 1)$$,
                 '42501', 'You can''t plan production. Ask an admin to turn it on for you.', 'or open one');
select pg_temp.sign_out();
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select public.mfg_start_order('e6300000-0000-4000-8000-0000000000f1')$$,
                 '42501', 'A person has to do this.', 'Dana''s agent can''t start an order');
select pg_temp.sign_out();

-- Short parts warn: the cart for 2 needs 8 wheels (3 in stock) and 4.25 m of tube (10 in stock).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.mfg_start_order('e6300000-0000-4000-8000-0000000000f1'),
          array['Short: MT-WHEEL needs 8, 3 in stock.'],
          'starting with a part short is allowed, with one "Short: ..." per short part');
select results_eq($$select status, started_at is not null from public.mfg_orders where id = 'e6300000-0000-4000-8000-0000000000f1'$$,
                  $$values ('started', true)$$, 'the order is started');
select is((select array_agg(s.name order by s.position) from public.mfg_order_steps os
           join public.mfg_routing_steps s on s.id = os.step_id
           where os.order_id = 'e6300000-0000-4000-8000-0000000000f1'),
          array['Cut', 'Weld', 'Assemble'], 'the order has the routing''s steps');
select throws_ok($$select public.mfg_start_order('e6300000-0000-4000-8000-0000000000f1')$$,
                 '23514', 'A done order can''t change.', 'starting twice is refused');
select throws_ok($$select public.mfg_finish_order('e6300000-0000-4000-8000-0000000000f3')$$,
                 '23514', 'A done order can''t change.', 'finishing a planned order is refused (planned -> started -> done)');
select throws_ok($$select public.mfg_finish_order('e6300000-0000-4000-8000-0000000000f1')$$,
                 '23514', 'You can''t finish this: MT-WHEEL is short by 5.', 'finishing while short is refused');
select is((select status from public.mfg_orders where id = 'e6300000-0000-4000-8000-0000000000f1'), 'started', 'and nothing changed');
select throws_ok($$delete from public.mfg_routing_steps where id = 'e6300000-0000-4000-8000-0000000000e1'$$,
                 '23503', 'That step is on a production order, so it can''t be removed.', 'a step on an order stays');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- recording steps; certification warns

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$update public.mfg_order_steps set done_at = now()$$,
                 '42501', 'Steps are recorded with the Done button.', 'steps aren''t written directly');
select is(public.mfg_mark_step_done((select id from public.mfg_order_steps
                                     where step_id = 'e6300000-0000-4000-8000-0000000000e1'
                                       and order_id = 'e6300000-0000-4000-8000-0000000000f1')),
          '{}'::text[], 'Tom (tech) marks Cut done: no certification needed, no warning');
select is(public.mfg_mark_step_done((select id from public.mfg_order_steps
                                     where step_id = 'e6300000-0000-4000-8000-0000000000e2'
                                       and order_id = 'e6300000-0000-4000-8000-0000000000f1')),
          array['Tom isn''t certified for Welding.'], 'Tom marks Weld done: allowed, with his warning');
select results_eq($$select person_id, done_at is not null, warnings from public.mfg_order_steps_v1
                    where step_id = 'e6300000-0000-4000-8000-0000000000e2' and order_id = 'e6300000-0000-4000-8000-0000000000f1'$$,
                  $$values ('d1000000-0000-4000-8000-000000000005'::uuid, true, array['Tom isn''t certified for Welding.'])$$,
                  'the warning is kept on the step, with who and when');
select throws_ok($$select public.mfg_mark_step_done((select id from public.mfg_order_steps
                   where step_id = 'e6300000-0000-4000-8000-0000000000e2' and order_id = 'e6300000-0000-4000-8000-0000000000f1'))$$,
                 '23514', 'That step is already done.', 'a step is done once');
select pg_temp.sign_out();
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000004');
select throws_ok($$select public.mfg_mark_step_done((select id from public.mfg_order_steps
                   where step_id = 'e6300000-0000-4000-8000-0000000000e3' and order_id = 'e6300000-0000-4000-8000-0000000000f1'))$$,
                 '42501', 'A person has to do this.', 'an agent can''t mark a step done');
select pg_temp.sign_out();

-- Sofia holds Welding: a second order's Weld step carries no warning.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.mfg_start_order('e6300000-0000-4000-8000-0000000000f3');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000004');
select is(public.mfg_mark_step_done((select id from public.mfg_order_steps
                                     where step_id = 'e6300000-0000-4000-8000-0000000000e2'
                                       and order_id = 'e6300000-0000-4000-8000-0000000000f3')),
          '{}'::text[], 'Sofia (certified) marks Weld done: no warning');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- cancel

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$select public.mfg_cancel_order('e6300000-0000-4000-8000-0000000000f3')$$,
                 '42501', 'You can''t plan production. Ask an admin to turn it on for you.', 'Tom can''t cancel');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select public.mfg_cancel_order('e6300000-0000-4000-8000-0000000000f3')$$, 'Priya cancels the third order');
select is((select status from public.mfg_orders where id = 'e6300000-0000-4000-8000-0000000000f3'), 'cancelled', 'it is cancelled');
select throws_ok($$select public.mfg_cancel_order('e6300000-0000-4000-8000-0000000000f3')$$,
                 '23514', 'A done order can''t change.', 'a cancelled order can''t be cancelled again');
select throws_ok($$update public.mfg_orders set qty = 5 where id = 'e6300000-0000-4000-8000-0000000000f3'$$,
                 '23514', 'A done order can''t change.', 'or changed');
select throws_ok($$select public.mfg_start_order('e6300000-0000-4000-8000-0000000000f3')$$,
                 '23514', 'A done order can''t change.', 'or started');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- own business only

select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'manufacturing');
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok($$insert into public.mfg_orders (product_id, qty) values ('e6300000-0000-4000-8000-0000000000c1', 1)$$,
                 '42501', 'That product isn''t in this business.', 'Olive: Grand River''s product: not found');
select throws_ok($$insert into public.mfg_bom_lines (product_id, part_id, qty) values ('e6300000-0000-4000-8000-0000000000c1', 'e6300000-0000-4000-8000-000000000021', 1)$$,
                 '42501', 'That product isn''t in this business.', 'Olive can''t add a line to Grand River''s bill');
select throws_ok($$select public.mfg_start_order('e6300000-0000-4000-8000-0000000000f2')$$,
                 '42501', 'That production order isn''t in this business.', 'or start its order');
select throws_ok($$select public.mfg_finish_order('e6300000-0000-4000-8000-0000000000f1')$$,
                 '42501', 'That production order isn''t in this business.', 'or finish it');
select throws_ok($$select public.mfg_cancel_order('e6300000-0000-4000-8000-0000000000f1')$$,
                 '42501', 'That production order isn''t in this business.', 'or cancel it');
select throws_ok($$select * from public.mfg_material_check('e6300000-0000-4000-8000-0000000000f1')$$,
                 '42501', 'That production order isn''t in this business.', 'or check its material');
select throws_ok($$select public.mfg_mark_step_done((select id from public.mfg_order_steps limit 1))$$,
                 '42501', 'That production order isn''t in this business.', 'or mark its steps (she sees none)');
select throws_ok(format($$select public.mfg_mark_step_done(%L)$$,
                        (select id from public.mfg_order_steps where step_id = 'e6300000-0000-4000-8000-0000000000e3'
                           and order_id = 'e6300000-0000-4000-8000-0000000000f1')),
                 '42501', 'That production order isn''t in this business.', 'even naming the step by id');
select lives_ok($$insert into public.mfg_products (id, part_id) values ('e6300000-0000-4000-8000-0000000000b1', 'e6300000-0000-4000-8000-000000000021')$$,
                'Olive adds her own product');
select results_eq($$select done, missing from public.manufacturing_setup_status()$$,
                  $$values (false, array['Add the parts this product is made of first.'])$$,
                  'Other Shop: a product without a bill and steps: not done, says what''s missing');
insert into public.mfg_orders (product_id, qty) values ('e6300000-0000-4000-8000-0000000000b1', 1);
select is((select number from public.mfg_orders), 5001, 'a shop with no orders starts at 5001');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.mfg_mark_step_done((select id from public.mfg_order_steps
                                     where step_id = 'e6300000-0000-4000-8000-0000000000e3'
                                       and order_id = 'e6300000-0000-4000-8000-0000000000f1')),
          '{}'::text[], 'Grand River''s step is untouched by Olive''s tries: Dana can still mark it');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- module off again

select public.foundation_turn_module_off('d2000000-0000-4000-8000-000000000000', 'manufacturing');
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok($$select * from public.mfg_material_check((select id from public.mfg_orders limit 1))$$,
                 '42501', 'Manufacturing isn''t turned on for your business.', 'turned off: the material check is refused');
select throws_ok($$select public.mfg_mark_step_done(gen_random_uuid())$$,
                 '42501', 'Manufacturing isn''t turned on for your business.', 'and marking steps');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- grants

select ok(not has_function_privilege('anon', 'public.mfg_finish_order(uuid)', 'execute'), 'anon can''t finish orders');
select ok(not has_function_privilege('authenticated', 'public.mfg_explode(uuid, uuid, numeric)', 'execute'), 'the explode helper is internal');
select ok(not has_table_privilege('anon', 'public.mfg_orders', 'select'), 'anon reads no orders');

select * from finish();
rollback;
