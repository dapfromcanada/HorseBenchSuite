-- Slice 6.3 (overseer 2026-12-31, modules/manufacturing/SPEC.md): inventory's stock moves for one
-- production order, for manufacturing's mfg_finish_order only.
--   inventory_production_finish(order_id, order_no, lines, made_item_id, made_qty, to_location_id)
--   takes every line's part out (make_out, from the locations holding the most first) and adds the
--   made part in (make_in), all or nothing, each row logged with the order's id and number.
--   Refused: called by the app itself (only another module's function may call it); Parts off; an
--   agent; another business's part or location; a bad amount; any part short ("You can't finish
--   this: <part> is short by <n>.", nothing changes); the same order twice ("A done order can't
--   change.").
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in_claims(claims jsonb) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', claims::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_in(uid uuid) returns void language sql as $$
  select pg_temp.sign_in_claims(jsonb_build_object('sub', uid, 'role', 'authenticated'))
$$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create temp table k (name text primary key, id uuid);
grant select, insert on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
grant execute on function pg_temp.k(text) to public;

-- Stands in for manufacturing's mfg_finish_order: a security definer function of ours (owned
-- like every migration's), which is the only kind of caller inventory_production_finish allows.
create function pg_temp.finish(order_id uuid, order_no integer, lines jsonb, made uuid, made_qty numeric, to_loc uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.inventory_production_finish(order_id, order_no, lines, made, made_qty, to_loc);
end $$;
grant execute on function pg_temp.finish(uuid, integer, jsonb, uuid, numeric, uuid) to public;

create function pg_temp.on_hand(part text, loc text) returns numeric language sql as $$
  select coalesce((select on_hand from public.inventory_item_v1 where id = pg_temp.k(part) and location_id = pg_temp.k(loc)), 0)
$$;
grant execute on function pg_temp.on_hand(text, text) to public;
create function pg_temp.order_moves(o uuid) returns bigint language sql as $$
  select count(*) from public.inventory_moves where production_order_id = o
$$;
create function pg_temp.lines(a text, aq numeric, b text default null, bq numeric default null) returns jsonb language sql as $$
  select jsonb_build_array(jsonb_build_object('item_id', pg_temp.k(a), 'qty', aq))
         || case when b is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object('item_id', pg_temp.k(b), 'qty', bq)) end
$$;
grant execute on function pg_temp.lines(text, numeric, text, numeric) to public;

insert into k values ('priya', 'd1000000-0000-4000-8000-000000000002'), ('olive', 'd2000000-0000-4000-8000-000000000001'),
                     ('o1', 'f6300000-0000-4000-8000-000000000001'), ('o2', 'f6300000-0000-4000-8000-000000000002');

-- ---------------------------------------------------------------- setup
-- Grand River: P1 (each) 3 on the shelf and 2 in the van; P2 (L) 10.5 on the shelf; M, the made part.
select pg_temp.sign_in(pg_temp.k('priya'));
with x as (insert into public.inventory_locations (name) values ('X6 shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_locations (name) values ('X6 van') returning id) insert into k select 'van', id from x;
with x as (insert into public.inventory_items (part_number, name, unit) values ('X6-P1', 'Bracket (X6 test)', 'each') returning id) insert into k select 'p1', id from x;
with x as (insert into public.inventory_items (part_number, name, unit) values ('X6-P2', 'Paint (X6 test)', 'L') returning id) insert into k select 'p2', id from x;
with x as (insert into public.inventory_items (part_number, name, unit) values ('X6-M', 'Cart (X6 test)', 'each') returning id) insert into k select 'm', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values
  (pg_temp.k('p1'), 'receive', 3, pg_temp.k('shelf')), (pg_temp.k('p1'), 'receive', 2, pg_temp.k('van')),
  (pg_temp.k('p2'), 'receive', 10.5, pg_temp.k('shelf'));
select pg_temp.sign_out();
-- Other Shop (Parts off in the seed): a part of its own, made by our side as addon.sql does.
with x as (insert into public.inventory_items (client_id, part_number, name, unit)
           values ('d2000000-0000-4000-8000-000000000000', 'X6-OS', 'Other Shop part (X6 test)', 'each') returning id)
  insert into k select 'os', id from x;

-- ---------------------------------------------------------------- only another module's function
select ok(not has_function_privilege('authenticated', 'public.inventory_production_finish(uuid, integer, jsonb, uuid, numeric, uuid)', 'execute'),
  'the app can''t call inventory_production_finish itself');
select ok(not has_function_privilege('anon', 'public.inventory_production_finish(uuid, integer, jsonb, uuid, numeric, uuid)', 'execute'),
  'nor anyone signed out');
select ok(not has_function_privilege('service_role', 'public.inventory_production_finish(uuid, integer, jsonb, uuid, numeric, uuid)', 'execute'),
  'nor the service role');
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ select public.inventory_production_finish(%L, 5001, %L, %L, 1) $$, pg_temp.k('o1'), pg_temp.lines('p1', 1), pg_temp.k('m')),
  '42501', null, 'Priya calling it straight from the app is refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- refusals change nothing
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 2, %L) $$, pg_temp.k('o1'), pg_temp.lines('p1', 6, 'p2', 2.5), pg_temp.k('m'), pg_temp.k('shelf')),
  '23514', 'You can''t finish this: X6-P1 is short by 1.', 'a short part refuses the whole order, with the part and how many');
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 2, %L) $$, pg_temp.k('o1'), pg_temp.lines('p1', 4, 'p2', 11), pg_temp.k('m'), pg_temp.k('shelf')),
  '23514', 'You can''t finish this: X6-P2 is short by 0.5.', 'any line short, in its own unit');
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 2, %L) $$, pg_temp.k('o1'), pg_temp.lines('p1', 4, 'os', 1), pg_temp.k('m'), pg_temp.k('shelf')),
  '42501', 'That part isn''t in this business.', 'another business''s part is refused');
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 2, %L) $$, pg_temp.k('o1'), pg_temp.lines('p1', 4), pg_temp.k('os'), pg_temp.k('shelf')),
  '42501', 'That part isn''t in this business.', 'and as the made part');
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 2) $$, pg_temp.k('o1'), pg_temp.lines('p1', 0), pg_temp.k('m')),
  '23514', 'Enter more than 0.', 'a line of 0 is refused');
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 0) $$, pg_temp.k('o1'), pg_temp.lines('p1', 1), pg_temp.k('m')),
  '23514', 'Enter more than 0.', 'making 0 is refused');
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 1) $$, pg_temp.k('o1'), pg_temp.lines('p1', 1.5), pg_temp.k('m')),
  '23514', 'X6-P1 is counted in whole units.', 'a part counted in whole units can''t be taken in halves');
select pg_temp.sign_out();
select pg_temp.sign_in_claims(jsonb_build_object('sub', pg_temp.k('priya'), 'role', 'authenticated', 'hbs_agent', true));
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 1) $$, pg_temp.k('o1'), pg_temp.lines('p1', 1), pg_temp.k('m')),
  '42501', 'A person has to do this.', 'an agent token is refused');
select pg_temp.sign_out();
select is(pg_temp.order_moves(pg_temp.k('o1')), 0::bigint, 'none of the refusals wrote a move');
select is(pg_temp.on_hand('p1', 'shelf') + pg_temp.on_hand('p1', 'van'), 5::numeric, 'X6-P1 still 5 in all');

-- ---------------------------------------------------------------- finishing
select pg_temp.sign_in(pg_temp.k('priya'));
select lives_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 2, %L) $$, pg_temp.k('o1'), pg_temp.lines('p1', 4, 'p2', 2.5), pg_temp.k('m'), pg_temp.k('shelf')),
  'order 5001 finishes: 4 X6-P1 and 2.5 L X6-P2 out, 2 X6-M in');
select pg_temp.sign_out();
select is(pg_temp.on_hand('p1', 'shelf'), 0::numeric, 'X6-P1 comes from the location holding the most first: the shelf''s 3');
select is(pg_temp.on_hand('p1', 'van'), 1::numeric, 'then 1 from the van');
select is(pg_temp.on_hand('p2', 'shelf'), 8::numeric, 'X6-P2: 10.5 - 2.5 = 8 L');
select is(pg_temp.on_hand('m', 'shelf'), 2::numeric, 'X6-M: 2 made, into the location named');
select is((select count(*) from public.inventory_moves where production_order_id = pg_temp.k('o1') and kind = 'make_out'), 3::bigint,
  'three rows out (X6-P1 shelf and van, X6-P2 shelf)');
select is((select count(*) from public.inventory_moves where production_order_id = pg_temp.k('o1') and kind = 'make_in'), 1::bigint, 'one row in');
select is((select count(*) from public.inventory_moves where production_order_id = pg_temp.k('o1')
             and production_order_no = 5001 and by_user_id = pg_temp.k('priya') and reason = 'Production order 5001'), 4::bigint,
  'every row carries the order''s id and number, and who finished it');
select is((select count(*) from public.inventory_item_v1 where id in (pg_temp.k('p1'), pg_temp.k('p2'), pg_temp.k('m')) and warning is not null), 0::bigint,
  'nothing went below zero, so nothing is flagged');

-- ---------------------------------------------------------------- exactly once
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ select pg_temp.finish(%L, 5001, %L, %L, 2, %L) $$, pg_temp.k('o1'), pg_temp.lines('p1', 1), pg_temp.k('m'), pg_temp.k('shelf')),
  '23514', 'A done order can''t change.', 'the same order can''t take stock twice');
select pg_temp.sign_out();
select is(pg_temp.order_moves(pg_temp.k('o1')), 4::bigint, 'still four rows');

-- ---------------------------------------------------------------- no location named
-- The made part goes to the business's first location that isn't archived (Grand River's Shop).
select pg_temp.sign_in(pg_temp.k('priya'));
select lives_ok(format($$ select pg_temp.finish(%L, 5002, %L, %L, 1) $$, pg_temp.k('o2'), pg_temp.lines('p1', 1), pg_temp.k('m')),
  'order 5002 finishes with no location named');
select pg_temp.sign_out();
select is((select l.name from public.inventory_moves m join public.inventory_locations l on l.id = m.location_id
           where m.production_order_id = pg_temp.k('o2') and m.kind = 'make_in'),
          (select l.name from public.inventory_locations l where l.client_id = 'd1000000-0000-4000-8000-000000000000' and not l.archived
           order by l.created_at, l.id limit 1),
  'the made part went to the business''s first location');

-- ---------------------------------------------------------------- the history view, and isolation
select pg_temp.sign_in(pg_temp.k('priya'));
select is((select count(*) from public.inventory_move_v1 where production_order_id = pg_temp.k('o1') and production_order_no = 5001), 4::bigint,
  'inventory_move_v1 shows the order on each row');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('olive'));
select is((select count(*) from public.inventory_move_v1 where production_order_id in (pg_temp.k('o1'), pg_temp.k('o2'))), 0::bigint,
  'Other Shop sees none of Grand River''s production moves');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the app can't write them
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'make_in', 1, %L) $$, pg_temp.k('m'), pg_temp.k('shelf')),
  '42501', 'Only the office can change stock.', 'the app can''t write a production move directly');
select pg_temp.sign_out();

select * from finish();
rollback;