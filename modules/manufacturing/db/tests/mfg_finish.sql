-- Manufacturing, slice 6.3: finishing (modules/manufacturing/SPEC.md "Tests"). Finishing moves
-- stock exactly once, all or nothing, through inventory's inventory_production_finish; a short part
-- changes nothing. Uses Grand River from the seed; everything is rolled back.
--
--   FIN-TOP: 2 x FIN-SUB, 1 x FIN-A;  FIN-SUB: 3 x FIN-B.  Order for 2: FIN-A 2, FIN-B 12.
--   Stock: FIN-A 5 (bay A); FIN-B 7 (bay A) + 4 (bay B) = 11, 1 short.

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
-- On hand of one part over all locations, as our side sees it.
create function pg_temp.have(part uuid) returns numeric language sql as $$
  select coalesce(sum(v.on_hand), 0) from public.inventory_item_v1 v where v.id = part
$$;
create function pg_temp.moves() returns bigint language sql as $$
  select count(*) from public.inventory_moves where production_order_id = 'e6320000-0000-4000-8000-0000000000f1'
$$;

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
insert into public.inventory_locations (id, client_id, name) values
  ('e6320000-0000-4000-8000-00000000a001', 'd1000000-0000-4000-8000-000000000000', 'FIN bay A'),
  ('e6320000-0000-4000-8000-00000000a002', 'd1000000-0000-4000-8000-000000000000', 'FIN bay B');
insert into public.inventory_items (id, client_id, part_number, name, unit) values
  ('e6320000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000000', 'FIN-TOP', 'Top', 'each'),
  ('e6320000-0000-4000-8000-000000000002', 'd1000000-0000-4000-8000-000000000000', 'FIN-SUB', 'Sub', 'each'),
  ('e6320000-0000-4000-8000-000000000003', 'd1000000-0000-4000-8000-000000000000', 'FIN-A',   'Part A', 'each'),
  ('e6320000-0000-4000-8000-000000000004', 'd1000000-0000-4000-8000-000000000000', 'FIN-B',   'Part B', 'each');
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason) values
  ('d1000000-0000-4000-8000-000000000000', 'e6320000-0000-4000-8000-000000000003', 'receive', 5, 'e6320000-0000-4000-8000-00000000a001', 'test'),
  ('d1000000-0000-4000-8000-000000000000', 'e6320000-0000-4000-8000-000000000004', 'receive', 7, 'e6320000-0000-4000-8000-00000000a001', 'test'),
  ('d1000000-0000-4000-8000-000000000000', 'e6320000-0000-4000-8000-000000000004', 'receive', 4, 'e6320000-0000-4000-8000-00000000a002', 'test');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
insert into public.mfg_products (id, part_id) values
  ('e6320000-0000-4000-8000-0000000000c1', 'e6320000-0000-4000-8000-000000000001'),
  ('e6320000-0000-4000-8000-0000000000c2', 'e6320000-0000-4000-8000-000000000002');
insert into public.mfg_bom_lines (product_id, part_id, qty) values
  ('e6320000-0000-4000-8000-0000000000c1', 'e6320000-0000-4000-8000-000000000002', 2),
  ('e6320000-0000-4000-8000-0000000000c1', 'e6320000-0000-4000-8000-000000000003', 1),
  ('e6320000-0000-4000-8000-0000000000c2', 'e6320000-0000-4000-8000-000000000004', 3);
insert into public.mfg_orders (id, product_id, qty) values ('e6320000-0000-4000-8000-0000000000f1', 'e6320000-0000-4000-8000-0000000000c1', 2);
select is(public.mfg_start_order('e6320000-0000-4000-8000-0000000000f1'), array['Short: FIN-B needs 12, 11 in stock.'],
          'started with FIN-B short');

-- Short: refused, nothing changes.
select throws_ok($$select public.mfg_finish_order('e6320000-0000-4000-8000-0000000000f1')$$,
                 '23514', 'You can''t finish this: FIN-B is short by 1.', 'finishing while FIN-B is short is refused');
select pg_temp.sign_out();
select is(pg_temp.moves(), 0::bigint, 'no stock moved');
select results_eq($$select pg_temp.have('e6320000-0000-4000-8000-000000000003'), pg_temp.have('e6320000-0000-4000-8000-000000000004'),
                           pg_temp.have('e6320000-0000-4000-8000-000000000001')$$,
                  $$values (5::numeric, 11::numeric, 0::numeric)$$, 'stock as it was');
select is((select status from public.mfg_orders where id = 'e6320000-0000-4000-8000-0000000000f1'), 'started', 'the order is still started');

-- Who may finish.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$select public.mfg_finish_order('e6320000-0000-4000-8000-0000000000f1')$$,
                 '42501', 'You can''t plan production. Ask an admin to turn it on for you.', 'Tom (tech) can''t finish');
select pg_temp.sign_out();
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select public.mfg_finish_order('e6320000-0000-4000-8000-0000000000f1')$$,
                 '42501', 'A person has to do this.', 'Dana''s agent can''t finish');
select pg_temp.sign_out();
select is(pg_temp.moves(), 0::bigint, 'still no stock moved');

-- One more FIN-B, then it finishes.
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason) values
  ('d1000000-0000-4000-8000-000000000000', 'e6320000-0000-4000-8000-000000000004', 'receive', 1, 'e6320000-0000-4000-8000-00000000a002', 'test');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select public.mfg_finish_order('e6320000-0000-4000-8000-0000000000f1')$$, 'Priya (office) finishes it');
select results_eq($$select status, done_at is not null, done_by from public.mfg_orders where id = 'e6320000-0000-4000-8000-0000000000f1'$$,
                  $$values ('done', true, 'd1000000-0000-4000-8000-000000000002'::uuid)$$, 'done, when and by Priya');
select pg_temp.sign_out();

select results_eq($$select i.part_number, m.kind, sum(m.qty) from public.inventory_moves m join public.inventory_items i on i.id = m.item_id
                    where m.production_order_id = 'e6320000-0000-4000-8000-0000000000f1'
                    group by 1, 2 order by 1$$,
                  $$values ('FIN-A', 'make_out', 2::numeric), ('FIN-B', 'make_out', 12::numeric), ('FIN-TOP', 'make_in', 2::numeric)$$,
                  'parts out (FIN-A 2, FIN-B 12) and the made part in (2); the sub-assembly isn''t touched');
select ok((select bool_and(m.production_order_no = o.number and m.reason = 'Production order ' || o.number
                           and m.by_user_id = 'd1000000-0000-4000-8000-000000000002')
           from public.inventory_moves m join public.mfg_orders o on o.id = m.production_order_id
           where m.production_order_id = 'e6320000-0000-4000-8000-0000000000f1'),
          'every move carries the order''s number and Priya');
select results_eq($$select pg_temp.have('e6320000-0000-4000-8000-000000000003'), pg_temp.have('e6320000-0000-4000-8000-000000000004'),
                           pg_temp.have('e6320000-0000-4000-8000-000000000001'), pg_temp.have('e6320000-0000-4000-8000-000000000002')$$,
                  $$values (3::numeric, 0::numeric, 2::numeric, 0::numeric)$$, 'stock went down and up by the right amounts');

-- Exactly once.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select public.mfg_finish_order('e6320000-0000-4000-8000-0000000000f1')$$,
                 '23514', 'A done order can''t change.', 'finishing again is refused');
select throws_ok($$select public.mfg_cancel_order('e6320000-0000-4000-8000-0000000000f1')$$,
                 '23514', 'A done order can''t change.', 'a done order can''t be cancelled');
select throws_ok($$update public.mfg_orders set due_on = '2027-02-01' where id = 'e6320000-0000-4000-8000-0000000000f1'$$,
                 '23514', 'A done order can''t change.', 'or changed');
select pg_temp.sign_out();
select is(pg_temp.moves(), 4::bigint, 'still the same moves (FIN-A, FIN-B from two bays, FIN-TOP)');
select is((select short_parts from public.mfg_orders_v1 where id = 'e6320000-0000-4000-8000-0000000000f1'), null::integer,
          'a done order has no short-parts flag');

select * from finish();
rollback;
