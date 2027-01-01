-- Manufacturing, slice 6.3: isolation (modules/manufacturing/SPEC.md "Tests"). Other Shop sees
-- none of Grand River's products, bills, routings, orders, order steps or production stock moves,
-- and the reverse; neither can change, delete or add the other's. Both shops get Manufacturing and
-- one finished order each inside the test; everything is rolled back. Foundation's isolation.sql
-- checks every client table again with the seed's rows.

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
select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'inventory');
select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'manufacturing');

-- Each shop: a product made of one part, one step, one finished order. (G = Grand River, O = Other Shop.)
insert into public.inventory_locations (id, client_id, name) values
  ('e6330000-0000-4000-8000-00000000a001', 'd1000000-0000-4000-8000-000000000000', 'ISO bay G'),
  ('e6330000-0000-4000-8000-00000000b001', 'd2000000-0000-4000-8000-000000000000', 'ISO bay O');
insert into public.inventory_items (id, client_id, part_number, name) values
  ('e6330000-0000-4000-8000-0000000000a1', 'd1000000-0000-4000-8000-000000000000', 'ISO-G-MADE', 'G made'),
  ('e6330000-0000-4000-8000-0000000000a2', 'd1000000-0000-4000-8000-000000000000', 'ISO-G-PART', 'G part'),
  ('e6330000-0000-4000-8000-0000000000b1', 'd2000000-0000-4000-8000-000000000000', 'ISO-O-MADE', 'O made'),
  ('e6330000-0000-4000-8000-0000000000b2', 'd2000000-0000-4000-8000-000000000000', 'ISO-O-PART', 'O part');
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason) values
  ('d1000000-0000-4000-8000-000000000000', 'e6330000-0000-4000-8000-0000000000a2', 'receive', 5, 'e6330000-0000-4000-8000-00000000a001', 'test'),
  ('d2000000-0000-4000-8000-000000000000', 'e6330000-0000-4000-8000-0000000000b2', 'receive', 5, 'e6330000-0000-4000-8000-00000000b001', 'test');

create function pg_temp.make_one(person uuid, made uuid, part uuid) returns void language plpgsql as $$
declare
  prod uuid;
  ord  uuid;
begin
  perform pg_temp.sign_in(person);
  insert into public.mfg_products (part_id) values (made) returning id into prod;
  insert into public.mfg_bom_lines (product_id, part_id, qty) values (prod, part, 1);
  insert into public.mfg_routing_steps (product_id, name) values (prod, 'Build');
  insert into public.mfg_orders (product_id, qty) values (prod, 1) returning id into ord;
  perform public.mfg_start_order(ord);
  perform public.mfg_mark_step_done((select id from public.mfg_order_steps where order_id = ord));
  perform public.mfg_finish_order(ord);
  insert into public.mfg_orders (product_id, qty) values (prod, 2);
  perform pg_temp.sign_out();
end $$;
select pg_temp.make_one('d1000000-0000-4000-8000-000000000001', 'e6330000-0000-4000-8000-0000000000a1', 'e6330000-0000-4000-8000-0000000000a2');
select pg_temp.make_one('d2000000-0000-4000-8000-000000000001', 'e6330000-0000-4000-8000-0000000000b1', 'e6330000-0000-4000-8000-0000000000b2');

create temporary table iso_tables (t text) on commit drop;
insert into iso_tables values ('mfg_products'), ('mfg_bom_lines'), ('mfg_routing_steps'), ('mfg_orders'), ('mfg_order_steps');
grant select on iso_tables to authenticated;

create function pg_temp.count_of(tbl text, client uuid) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute format('select count(*) from public.%I where client_id = %L', tbl, client) into n;
  return n;
end $$;
create temporary table before_counts on commit drop as
  select t, pg_temp.count_of(t, 'd1000000-0000-4000-8000-000000000000') as g,
            pg_temp.count_of(t, 'd2000000-0000-4000-8000-000000000000') as o
  from iso_tables;
grant select on before_counts to authenticated;

select ok((select bool_and(g > 0 and o > 0) from before_counts), 'both shops have rows in every manufacturing table');

-- The wall, both ways, for an admin and a tech: read, change, delete none of the other's; can't add.
create function pg_temp.wall(person uuid, own uuid, other uuid, who text) returns setof text language plpgsql as $$
declare
  tbl text;
  n bigint;
begin
  perform pg_temp.sign_in(person);
  for tbl in select t from iso_tables order by t loop
    execute format('select count(*) from public.%I where client_id = %L', tbl, other) into n;
    return next is(n, 0::bigint, format('%s reads none of the other shop''s %s', who, tbl));
    execute format('select count(*) from public.%I where client_id <> %L', tbl, own) into n;
    return next is(n, 0::bigint, format('%s reads only their own shop''s %s', who, tbl));
    execute format('with u as (update public.%I set client_id = client_id where client_id = %L returning 1) select count(*) from u', tbl, other) into n;
    return next is(n, 0::bigint, format('%s changes none of the other shop''s %s', who, tbl));
  end loop;
  -- Deletes on products and orders are refused by their own rule; the rest reach nothing.
  for tbl in select t from iso_tables where t in ('mfg_bom_lines', 'mfg_routing_steps') loop
    execute format('with d as (delete from public.%I where client_id = %L returning 1) select count(*) from d', tbl, other) into n;
    return next is(n, 0::bigint, format('%s deletes none of the other shop''s %s', who, tbl));
  end loop;
  execute format('select count(*) from public.mfg_orders_v1 where id in (select id from public.mfg_orders where client_id = %L)', other) into n;
  return next is((select count(*) from public.mfg_orders_v1), (select count(*) from public.mfg_orders), format('%s: the orders view shows their own orders only', who));
  return next is((select count(*) from public.inventory_move_v1 v
                  where v.production_order_id is not null
                    and v.production_order_id not in (select id from public.mfg_orders)), 0::bigint,
                 format('%s sees no other shop''s production stock moves', who));
  perform pg_temp.sign_out();
end $$;

select * from pg_temp.wall('d1000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000', 'Dana (Grand River admin)');
select * from pg_temp.wall('d1000000-0000-4000-8000-000000000005', 'd1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000', 'Tom (Grand River tech)');
select * from pg_temp.wall('d2000000-0000-4000-8000-000000000001', 'd2000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000000', 'Olive (Other Shop admin)');
select * from pg_temp.wall('d2000000-0000-4000-8000-000000000002', 'd2000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000000', 'Otto (Other Shop tech)');

-- Each shop sees its own rows.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.mfg_orders), (select g from before_counts where t = 'mfg_orders'), 'Tom reads all of Grand River''s orders');
select is((select count(*) from public.inventory_move_v1 where production_order_id is not null), 2::bigint,
          'and Grand River''s own two production moves');
select pg_temp.sign_out();

-- Adding a row naming the other shop is refused by the wall.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok($$insert into public.mfg_products (client_id, part_id) values ('d1000000-0000-4000-8000-000000000000', 'e6330000-0000-4000-8000-0000000000a2')$$,
                 '42501', 'This record belongs to another business.', 'Olive can''t add a product to Grand River');
select throws_ok($$insert into public.mfg_orders (client_id, product_id, qty)
                   select 'd1000000-0000-4000-8000-000000000000', id, 1 from public.mfg_products limit 1$$,
                 '42501', 'This record belongs to another business.', 'or an order');
select pg_temp.sign_out();

-- Nothing of either shop changed.
select results_eq($$select t, pg_temp.count_of(t, 'd1000000-0000-4000-8000-000000000000'),
                              pg_temp.count_of(t, 'd2000000-0000-4000-8000-000000000000') from iso_tables order by t$$,
                  $$select t, g, o from before_counts order by t$$, 'row counts unchanged for both shops');

-- Nobody signed in reads nothing.
set local role authenticated;
select is((select count(*) from public.mfg_orders), 0::bigint, 'nobody signed in reads no orders');
select is((select count(*) from public.mfg_orders_v1), 0::bigint, 'or orders in the view');
reset role;

select * from finish();
rollback;
