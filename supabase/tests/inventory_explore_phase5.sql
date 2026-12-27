-- Phase 5 exploratory pass (overseer 2026-12-27, explore-phase5 #8 and #21).
--   #8: a count that matches on hand (a change of 0) is saved as a count, needs no reason, and
--       clears the "Count this part" flag at that location. A count that changes stock still needs
--       a reason.
--   #21: a tech without the stock switch gets the switch sentence, "You can't change stock. Ask an
--       admin to turn it on for you.", for Move stock, Receive and Count, as the office does.
-- Everything is rolled back.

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
create function pg_temp.flag(loc text) returns text language sql as $$
  select warning from public.inventory_item_v1 where id = pg_temp.k('qc') and location_id = pg_temp.k(loc)
$$;
create function pg_temp.on_hand(loc text) returns numeric language sql as $$
  select on_hand from public.inventory_item_v1 where id = pg_temp.k('qc') and location_id = pg_temp.k(loc)
$$;

insert into k values ('priya', 'd1000000-0000-4000-8000-000000000002'), ('tom', 'd1000000-0000-4000-8000-000000000005');

-- ---------------------------------------------------------------- setup: a flagged shelf at 18
select pg_temp.sign_in(pg_temp.k('priya'));
with x as (insert into public.inventory_locations (name) values ('X5 shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_locations (name) values ('X5 van') returning id) insert into k select 'van', id from x;
with x as (insert into public.inventory_items (part_number, name, unit) values ('X5-QC', 'Coupler (X5 test)', 'each') returning id)
  insert into k select 'qc', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('qc'), 'receive', 2, pg_temp.k('shelf'));
select public.inventory_move_stock(pg_temp.k('qc'), pg_temp.k('shelf'), pg_temp.k('van'), 5);
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('qc'), 'receive', 21, pg_temp.k('shelf'));
select pg_temp.sign_out();

select is(pg_temp.on_hand('shelf'), 18::numeric, 'setup: 18 on the shelf after going to -3');
select is(pg_temp.flag('shelf'), 'Count this part: stock went below zero.', 'setup: the shelf is still flagged');

-- ---------------------------------------------------------------- #8
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', -1, %L, '') $$, pg_temp.k('qc'), pg_temp.k('shelf')),
  '23514', 'Say why the count changed.', 'a count that changes stock still needs a reason');
select lives_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'count', 0, %L) $$, pg_temp.k('qc'), pg_temp.k('shelf')),
  '#8: a count that matches on hand is saved, no reason needed');
select pg_temp.sign_out();
select is(pg_temp.on_hand('shelf'), 18::numeric, '#8: on hand is unchanged');
select is(pg_temp.flag('shelf'), null, '#8: the matching count cleared the flag');
select is((select count(*) from public.inventory_moves where item_id = pg_temp.k('qc') and kind = 'count' and qty = 0 and reason is null),
  1::bigint, '#8: saved as a count of 0, with no reason');

-- ---------------------------------------------------------------- #21
select pg_temp.sign_in(pg_temp.k('tom'));
select throws_ok(format($$ select public.inventory_move_stock(%L, %L, %L, 1) $$, pg_temp.k('qc'), pg_temp.k('shelf'), pg_temp.k('van')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', '#21: Tom (tech, no stock) gets the switch sentence for Move stock');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L) $$, pg_temp.k('qc'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', '#21: and for Receive');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 1, %L, 'x') $$, pg_temp.k('qc'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', '#21: and for Count');
select pg_temp.sign_out();

select * from finish();
rollback;