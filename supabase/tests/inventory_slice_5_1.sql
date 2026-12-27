-- Phase 5 slice 5.1: roles and switches (SPEC "Phase 5, slice 5.1", Derek 2026-12-19).
-- Receiving, counting and putting parts on any job ask foundation_caller_can('stock'); sale
-- prices ask see_sale_prices; cost asks see_cost. Each both ways: Tom (tech) switched on is
-- allowed; Priya (office) switched off is refused at the database with a plain sentence (stock),
-- or gets no number at all (prices and cost: they are hidden, never an error). A tech with
-- nothing switched (Aaron) keeps today's words. "Techs can see part prices" is the shop default
-- for see_sale_prices for techs, both ways. Everything is rolled back.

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

create temp table k (name text primary key, id uuid);
grant select, insert on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
grant execute on function pg_temp.k(text) to public;

-- Rows of the part in the item view that carry a price / a cost (0 = none reached the caller).
create function pg_temp.seen(col text) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute format('select count(%I) from public.inventory_item_v1 where part_number = ''SW-1''', col) into n;
  return n;
end $$;
grant execute on function pg_temp.seen(text) to public;

-- Priya (office, everything by default) sets up: a shelf, a priced part with 10 on hand, two jobs.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (insert into public.inventory_locations (name) values ('Switch shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents)
  values ('SW-1', 'Switch test part', 'each', 3100, 6450) returning id) insert into k select 'part', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('part'), 'receive', 10, pg_temp.k('shelf'));
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Switch test job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
select pg_temp.sign_out();

-- Dana (admin) switches: Tom on for all three, Priya off for all three.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', p, true)
from unnest(array['stock', 'see_sale_prices', 'see_cost']) p;
select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000002', p, false)
from unnest(array['stock', 'see_sale_prices', 'see_cost']) p;
select pg_temp.sign_out();

-- ---------------------------------------------------------------- stock: Tom (tech) switched on

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select lives_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 3, %L) $$,
  pg_temp.k('part'), pg_temp.k('shelf')), 'stock on: Tom receives');
select lives_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 12, %L, 'Shelf count') $$,
  pg_temp.k('part'), pg_temp.k('shelf')), 'stock on: Tom counts');
select lives_ok(format($$ select public.inventory_allocate(%L, %L, 2, %L) $$, pg_temp.k('job'), pg_temp.k('part'), pg_temp.k('shelf')),
  'stock on: Tom puts a part on a job that isn''t his');
select lives_ok(format($$ select public.inventory_return(%L, %L, 1) $$, pg_temp.k('job'), pg_temp.k('part')),
  'stock on: Tom takes one back off');
select lives_ok(format($$ select public.inventory_use(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1))) $$,
  pg_temp.k('job'), pg_temp.k('part')), 'stock on: Tom marks one used');
-- What stays office: adding a part (not named in the SPEC).
select throws_ok($$ insert into public.inventory_items (part_number, name, unit) values ('SW-2', 'Tom''s part', 'each') $$,
  '42501', null, 'stock on: Tom still can''t add a part (that stays office)');

-- ---------------------------------------------------------------- prices: Tom switched on

select is(pg_temp.seen('price_cents'), 1::bigint, 'see_sale_prices on: Tom gets the sale price');
select is(pg_temp.seen('cost_cents'), 1::bigint, 'see_cost on: Tom gets the cost');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- stock: Priya (office) switched off

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 3, %L) $$,
  pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'stock off: Priya can''t receive');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 9, %L, 'Shelf count') $$,
  pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'stock off: Priya can''t count');
select throws_ok(format($$ select public.inventory_allocate(%L, %L, 1, %L) $$, pg_temp.k('job'), pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'stock off: Priya can''t put a part on a job');
select throws_ok(format($$ select public.inventory_return(%L, %L, 1) $$, pg_temp.k('job'), pg_temp.k('part')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'stock off: Priya can''t take one back');
select throws_ok(format($$ select public.inventory_use(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1))) $$,
  pg_temp.k('job'), pg_temp.k('part')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'stock off: Priya can''t mark one used');
-- What stays office: she still edits the part.
select lives_ok(format($$ update public.inventory_items set name = 'Switch test part (renamed)' where id = %L $$, pg_temp.k('part')),
  'stock off: Priya still edits a part (that stays office)');

-- ---------------------------------------------------------------- prices: Priya switched off

select is(pg_temp.seen('price_cents'), 0::bigint, 'see_sale_prices off: Priya gets no sale price');
select is(pg_temp.seen('cost_cents'), 0::bigint, 'see_cost off: Priya gets no cost');
select throws_ok('select price_cents from public.inventory_items', '42501', null, 'and the table still gives her none');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Aaron (tech, nothing switched): as before

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000006');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 3, %L) $$,
  pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech by default: the switch sentence (explore #21)');
select throws_ok(format($$ select public.inventory_allocate(%L, %L, 1, %L) $$, pg_temp.k('job'), pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech by default can''t put a part on a job');
select is(pg_temp.seen('price_cents'), 0::bigint, 'a tech by default: no sale price (the shop default is off)');
select is(pg_temp.seen('cost_cents'), 0::bigint, 'a tech by default: no cost');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the shop default for techs

-- Dana turns "Techs can see part prices" on in Parts setup: it is the shop default for techs.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.inventory_set_techs_see_prices(true), true, 'Dana turns Techs can see part prices on');
select is((select crp.is_on from public.client_role_permissions crp
           where crp.role = 'tech' and crp.permission = 'see_sale_prices'),
  true, 'it is the shop default for techs in Settings, Permissions');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000006');
select is(pg_temp.seen('price_cents'), 1::bigint, 'shop default on: Aaron gets the sale price');
select is(pg_temp.seen('cost_cents'), 0::bigint, 'never the cost');
select pg_temp.sign_out();

-- And the other way: Dana turns the techs' default off in Settings, Permissions; Parts setup says off.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.foundation_set_role_permission('tech', 'see_sale_prices', false);
select is(public.inventory_techs_see_prices(), false, 'Parts setup''s switch follows Settings, Permissions');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000006');
select is(pg_temp.seen('price_cents'), 0::bigint, 'shop default off: Aaron gets no sale price');
select pg_temp.sign_out();

-- Tom's own switch beats the shop default.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.seen('price_cents'), 1::bigint, 'Tom''s own switch (on) beats the shop default (off)');
select pg_temp.sign_out();

select * from finish();
rollback;
