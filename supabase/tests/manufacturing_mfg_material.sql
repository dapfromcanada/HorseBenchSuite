-- Manufacturing, slice 6.3: explode and check (modules/manufacturing/SPEC.md "Tests"). A 3-level
-- bill gives the right totals for an order of 4, the stock is summed over every location, and the
-- shorts are right. Uses Grand River from the seed; everything is rolled back.
--
--   TOP:   2 x SUB-A, 4 x WHEEL, 0.5 m TUBE
--   SUB-A: 3 x SUB-B, 2 x BOLT
--   SUB-B: 1.25 m TUBE, 1 x PLATE
--   For 4 TOP: 8 SUB-A, 24 SUB-B -> BOLT 16, PLATE 24, TUBE 2 + 30 = 32 m, WHEEL 16.
--   Stock: BOLT 16 (exactly enough), PLATE 20 (4 short), TUBE 40, WHEEL 6 + 4 in two places (6 short).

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

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
insert into public.inventory_locations (id, client_id, name) values
  ('e6310000-0000-4000-8000-00000000a001', 'd1000000-0000-4000-8000-000000000000', 'MFG bay A'),
  ('e6310000-0000-4000-8000-00000000a002', 'd1000000-0000-4000-8000-000000000000', 'MFG bay B');
insert into public.inventory_items (id, client_id, part_number, name, unit) values
  ('e6310000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000000', 'MX-TOP',   'Top', 'each'),
  ('e6310000-0000-4000-8000-000000000002', 'd1000000-0000-4000-8000-000000000000', 'MX-SUBA',  'Sub A', 'each'),
  ('e6310000-0000-4000-8000-000000000003', 'd1000000-0000-4000-8000-000000000000', 'MX-SUBB',  'Sub B', 'each'),
  ('e6310000-0000-4000-8000-000000000004', 'd1000000-0000-4000-8000-000000000000', 'MX-BOLT',  'Bolt', 'each'),
  ('e6310000-0000-4000-8000-000000000005', 'd1000000-0000-4000-8000-000000000000', 'MX-PLATE', 'Plate', 'each'),
  ('e6310000-0000-4000-8000-000000000006', 'd1000000-0000-4000-8000-000000000000', 'MX-TUBE',  'Tube', 'm'),
  ('e6310000-0000-4000-8000-000000000007', 'd1000000-0000-4000-8000-000000000000', 'MX-WHEEL', 'Wheel', 'each');
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason) values
  ('d1000000-0000-4000-8000-000000000000', 'e6310000-0000-4000-8000-000000000004', 'receive', 16, 'e6310000-0000-4000-8000-00000000a001', 'test'),
  ('d1000000-0000-4000-8000-000000000000', 'e6310000-0000-4000-8000-000000000005', 'receive', 20, 'e6310000-0000-4000-8000-00000000a001', 'test'),
  ('d1000000-0000-4000-8000-000000000000', 'e6310000-0000-4000-8000-000000000006', 'receive', 40, 'e6310000-0000-4000-8000-00000000a001', 'test'),
  ('d1000000-0000-4000-8000-000000000000', 'e6310000-0000-4000-8000-000000000007', 'receive', 6,  'e6310000-0000-4000-8000-00000000a001', 'test'),
  ('d1000000-0000-4000-8000-000000000000', 'e6310000-0000-4000-8000-000000000007', 'receive', 4,  'e6310000-0000-4000-8000-00000000a002', 'test'),
  -- A sub-assembly in stock is not taken: it is made from its parts.
  ('d1000000-0000-4000-8000-000000000000', 'e6310000-0000-4000-8000-000000000002', 'receive', 50, 'e6310000-0000-4000-8000-00000000a001', 'test');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into public.mfg_products (id, part_id) values
  ('e6310000-0000-4000-8000-0000000000c1', 'e6310000-0000-4000-8000-000000000001'),
  ('e6310000-0000-4000-8000-0000000000c2', 'e6310000-0000-4000-8000-000000000002'),
  ('e6310000-0000-4000-8000-0000000000c3', 'e6310000-0000-4000-8000-000000000003');
insert into public.mfg_bom_lines (product_id, part_id, qty) values
  ('e6310000-0000-4000-8000-0000000000c1', 'e6310000-0000-4000-8000-000000000002', 2),
  ('e6310000-0000-4000-8000-0000000000c1', 'e6310000-0000-4000-8000-000000000007', 4),
  ('e6310000-0000-4000-8000-0000000000c1', 'e6310000-0000-4000-8000-000000000006', 0.5),
  ('e6310000-0000-4000-8000-0000000000c2', 'e6310000-0000-4000-8000-000000000003', 3),
  ('e6310000-0000-4000-8000-0000000000c2', 'e6310000-0000-4000-8000-000000000004', 2),
  ('e6310000-0000-4000-8000-0000000000c3', 'e6310000-0000-4000-8000-000000000006', 1.25),
  ('e6310000-0000-4000-8000-0000000000c3', 'e6310000-0000-4000-8000-000000000005', 1);
insert into public.mfg_orders (id, product_id, qty) values ('e6310000-0000-4000-8000-0000000000f1', 'e6310000-0000-4000-8000-0000000000c1', 4);

select results_eq($$select part_number, part_name, unit, needed, in_stock, short
                    from public.mfg_material_check('e6310000-0000-4000-8000-0000000000f1')$$,
                  $$values ('MX-BOLT',  'Bolt',  'each', 16::numeric, 16::numeric, 0::numeric),
                           ('MX-PLATE', 'Plate', 'each', 24::numeric, 20::numeric, 4::numeric),
                           ('MX-TUBE',  'Tube',  'm',    32::numeric, 40::numeric, 0::numeric),
                           ('MX-WHEEL', 'Wheel', 'each', 16::numeric, 10::numeric, 6::numeric)$$,
                  'a 3-level bill for 4: the plain parts only, totals through every level, stock over every location, shorts right');
select is((select short_parts from public.mfg_orders_v1 where id = 'e6310000-0000-4000-8000-0000000000f1'), 2,
          'the orders view flags 2 short parts');
select results_eq($$select number, product_part_number, product_name, qty, status from public.mfg_orders_v1
                    where id = 'e6310000-0000-4000-8000-0000000000f1'$$,
                  $$select coalesce(max(o.number), 5000) + 1, 'MX-TOP', 'Top', 4::numeric, 'planned' from public.mfg_orders o
                    where o.id <> 'e6310000-0000-4000-8000-0000000000f1'
                      and o.client_id = (select client_id from public.mfg_orders where id = 'e6310000-0000-4000-8000-0000000000f1')$$,
                  'the orders view: number (the highest before it + 1), product, qty, status');

-- The same part on two lines is added up; a made product with no bill is taken as a part.
insert into public.mfg_products (id, part_id) values ('e6310000-0000-4000-8000-0000000000c4', 'e6310000-0000-4000-8000-000000000005');
insert into public.mfg_bom_lines (product_id, part_id, qty) values
  ('e6310000-0000-4000-8000-0000000000c1', 'e6310000-0000-4000-8000-000000000004', 1);
select results_eq($$select part_number, needed, short from public.mfg_material_check('e6310000-0000-4000-8000-0000000000f1')
                    where part_number in ('MX-BOLT', 'MX-PLATE')$$,
                  $$values ('MX-BOLT', 20::numeric, 4::numeric), ('MX-PLATE', 24::numeric, 4::numeric)$$,
                  'bolts on two levels add up (16 + 4); plate, a product with no bill, is still taken as a part');

-- Tom (tech) may read the check; the start warnings match it.
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.mfg_material_check('e6310000-0000-4000-8000-0000000000f1')), 4::bigint,
          'Tom (tech) reads the material check');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.mfg_start_order('e6310000-0000-4000-8000-0000000000f1'),
          array['Short: MX-BOLT needs 20, 16 in stock.', 'Short: MX-PLATE needs 24, 20 in stock.',
                'Short: MX-WHEEL needs 16, 10 in stock.'],
          'start warns once per short part, by part number');
select pg_temp.sign_out();

select * from finish();
rollback;
