-- Slice 5.8 (oversight/SPEC_DRAFT_5_8_shelf_and_move_stock.md): parts past the shelf, and Move stock.
--   - Move stock: two rows, one transfer_id, out of one location and into the other; the shop's
--     total is the same; history shows one move;
--   - moving or allocating more than a location holds: saved, below zero, flagged, with the
--     sentence "Saved. Count this part: <location> now shows -2 of <part>.";
--   - the flag stays until a count of that part at that location (receiving doesn't clear it);
--   - who may move: `stock`, both ways; an agent can't; another shop's part or location can't;
--     the same location, 0, half a unit and an archived part are refused;
--   - a half move is refused at commit, even from our side;
--   - Other Shop sees none of it.
-- Grand River (Parts on). Everything is made here and rolled back.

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

create temp table k (name text primary key, id uuid);
grant select, insert, update on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
create function pg_temp.on_hand(part text, loc text) returns numeric language sql as $$
  select coalesce((select on_hand from public.inventory_item_v1 where part_number = part and location_name = loc), 0)
$$;
create function pg_temp.flag(part text, loc text) returns text language sql as $$
  select warning from public.inventory_item_v1 where part_number = part and location_name = loc
$$;
create function pg_temp.total(part text) returns numeric language sql as $$
  select coalesce(sum(on_hand), 0) from public.inventory_item_v1 where part_number = part
$$;
create function pg_temp.move(item uuid, a uuid, b uuid, q numeric) returns text language sql as $$
  select public.inventory_move_stock(item, a, b, q, null)
$$;

insert into k values
  ('dana',  'd1000000-0000-4000-8000-000000000001'),
  ('priya', 'd1000000-0000-4000-8000-000000000002'),
  ('marcus','d1000000-0000-4000-8000-000000000003'),
  ('tom',   'd1000000-0000-4000-8000-000000000005'),
  ('olive', 'd2000000-0000-4000-8000-000000000001');

-- Priya (office, stock) sets up: a shop shelf, a truck, a spare room; a part with 5 on the shelf;
-- an archived part; a job.
select pg_temp.sign_in(pg_temp.k('priya'));
with x as (insert into public.inventory_locations (name) values ('Move shop (test)') returning id) insert into k select 'shop', id from x;
with x as (insert into public.inventory_locations (name) values ('Truck 9 (test)') returning id) insert into k select 'truck', id from x;
with x as (insert into public.inventory_locations (name) values ('Spare room (test)') returning id) insert into k select 'spare', id from x;
with x as (insert into public.inventory_items (part_number, name, unit) values ('MV-220', 'Seal kit (move test)', 'each') returning id)
  insert into k select 'part', id from x;
with x as (insert into public.inventory_items (part_number, name, unit) values ('MV-OLD', 'Old part (move test)', 'each') returning id)
  insert into k select 'old', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('part'), 'receive', 5, pg_temp.k('shop'));
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('old'), 'receive', 2, pg_temp.k('shop'));
update public.inventory_items set archived = true where id = pg_temp.k('old');
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Move test job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;

-- Our side: Other Shop's own location (a stranger location).
select pg_temp.sign_out();
with x as (insert into public.inventory_locations (client_id, name) values ('d2000000-0000-4000-8000-000000000000', 'Other shelf (move test)') returning id)
  insert into k select 'other_loc', id from x;
select pg_temp.sign_in(pg_temp.k('priya'));

-- ---------------------------------------------------------------- Move stock
select is(pg_temp.move(pg_temp.k('part'), pg_temp.k('shop'), pg_temp.k('truck'), 4), null::text,
  'move 4 from the shop to the truck: saved, nothing to count');
select is(pg_temp.on_hand('MV-220', 'Move shop (test)'), 1::numeric, 'the shop: 5 - 4 = 1');
select is(pg_temp.on_hand('MV-220', 'Truck 9 (test)'), 4::numeric, 'the truck: 4');
select is(pg_temp.total('MV-220'), 5::numeric, 'the shop''s total is the same: 5');
select results_eq($$ select kind, qty from public.inventory_move_v1
                     where item_id = pg_temp.k('part') and transfer_id is not null order by kind $$,
  $$ values ('move_in'::text, 4::numeric), ('move_out'::text, 4::numeric) $$, 'two rows: out of one, into the other');
select is((select count(distinct transfer_id) from public.inventory_move_v1 where item_id = pg_temp.k('part') and transfer_id is not null),
  1::bigint, 'with one move id');
select is((select count(*) from public.inventory_move_v1 where item_id = pg_temp.k('part') and transfer_id is not null
             and by_user_id = pg_temp.k('priya')), 2::bigint, 'both name who moved them');
select is(pg_temp.flag('MV-220', 'Move shop (test)'), null::text, 'no flag: nothing went below zero');

-- A note is kept on both rows.
select is(public.inventory_move_stock(pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('spare'), 1, '  For the Brant job  '), null::text,
  'move 1 from the truck to the spare room, with a note');
select is((select count(*) from public.inventory_move_v1 where item_id = pg_temp.k('part') and reason = 'For the Brant job'),
  2::bigint, 'the note (trimmed) is on both rows');

-- More than the "from" location holds: saved and flagged.
select is(pg_temp.move(pg_temp.k('part'), pg_temp.k('shop'), pg_temp.k('truck'), 3),
  'Saved. Count this part: Move shop (test) now shows -2 of MV-220.', 'move 3 when the shop has 1: saved, with the sentence');
select is(pg_temp.on_hand('MV-220', 'Move shop (test)'), -2::numeric, 'the shop shows -2');
select is(pg_temp.on_hand('MV-220', 'Truck 9 (test)'), 6::numeric, 'the truck: 4 - 1 + 3 = 6');
select is(pg_temp.total('MV-220'), 5::numeric, 'the total is still 5');
select is(pg_temp.flag('MV-220', 'Move shop (test)'), 'Count this part: stock went below zero.', 'the shop is flagged');
select is(pg_temp.flag('MV-220', 'Truck 9 (test)'), null::text, 'the truck isn''t');
select is(public.inventory_shelf_words(pg_temp.k('part'), pg_temp.k('shop')),
  'Saved. Count this part: Move shop (test) now shows -2 of MV-220.', 'the screens'' sentence for the shop');
select is(public.inventory_shelf_words(pg_temp.k('part'), pg_temp.k('truck')), null::text, 'none for the truck');
select is(public.inventory_shelf_words(pg_temp.k('part')),
  'Saved. Count this part: Move shop (test) now shows -2 of MV-220.', 'no location named: every location below zero');

-- Receiving brings it back above zero; the flag stays until a count.
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('part'), 'receive', 5, pg_temp.k('shop'));
select is(pg_temp.on_hand('MV-220', 'Move shop (test)'), 3::numeric, 'received 5: the shop shows 3');
select is(pg_temp.flag('MV-220', 'Move shop (test)'), 'Count this part: stock went below zero.', 'still flagged: only a count clears it');
select is(public.inventory_shelf_words(pg_temp.k('part'), pg_temp.k('shop')), null::text, 'no sentence: not below zero now');
-- Moving parts back in doesn't clear it either.
select is(pg_temp.move(pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop'), 1), null::text, 'move 1 back to the shop');
select is(pg_temp.flag('MV-220', 'Move shop (test)'), 'Count this part: stock went below zero.', 'still flagged after a move in');
-- A count at another location doesn't clear it.
insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (pg_temp.k('part'), 'count', -1, pg_temp.k('truck'), 'Counted the truck');
select is(pg_temp.flag('MV-220', 'Move shop (test)'), 'Count this part: stock went below zero.', 'a count on the truck doesn''t clear the shop');
-- A count there does.
insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (pg_temp.k('part'), 'count', 1, pg_temp.k('shop'), 'Counted the shop');
select is(pg_temp.on_hand('MV-220', 'Move shop (test)'), 5::numeric, 'counted: the shop shows 5');
select is(pg_temp.flag('MV-220', 'Move shop (test)'), null::text, 'the count cleared the flag');
-- And it comes back if the shop goes below zero again.
select lives_ok(format('select public.inventory_allocate(%L, %L, 7, %L)', pg_temp.k('job'), pg_temp.k('part'), pg_temp.k('shop')),
  'hold 7 for a job when the shop has 5: saved');
select is(pg_temp.on_hand('MV-220', 'Move shop (test)'), -2::numeric, 'the shop shows -2');
select is(pg_temp.flag('MV-220', 'Move shop (test)'), 'Count this part: stock went below zero.', 'flagged again');
select is(public.inventory_shelf_words(pg_temp.k('part'), pg_temp.k('shop')),
  'Saved. Count this part: Move shop (test) now shows -2 of MV-220.', 'the sentence after holding parts');
select throws_ok(format('select public.inventory_return(%L, %L, 8)', pg_temp.k('job'), pg_temp.k('part')),
  '23514', 'Only 7 of MV-220 are on this job.', 'returning more than is held: still refused, today''s words');

-- ---------------------------------------------------------------- refusals
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('truck')),
  '23514', 'Pick a different location to move to.', 'the same location twice');
select throws_ok(format('select pg_temp.move(%L, %L, %L, 0)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  '23514', 'Enter more than 0.', 'move 0');
select throws_ok(format('select pg_temp.move(%L, %L, %L, -2)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  '23514', 'Enter more than 0.', 'move less than 0');
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1.5)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  '23514', 'MV-220 is counted in whole units.', 'half a unit');
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('old'), pg_temp.k('shop'), pg_temp.k('truck')),
  '23514', 'MV-OLD is archived. Bring it back first.', 'an archived part');
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('other_loc')),
  '42501', 'That part isn''t in this business.', 'to another shop''s location');
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('other_loc'), pg_temp.k('truck')),
  '42501', 'That part isn''t in this business.', 'from another shop''s location');
select throws_ok(format('select pg_temp.move(%L, null, %L, 1)', pg_temp.k('part'), pg_temp.k('truck')),
  '42501', 'That part isn''t in this business.', 'no "from" location');
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', gen_random_uuid(), pg_temp.k('truck'), pg_temp.k('shop')),
  '42501', 'That part isn''t in this business.', 'a part that isn''t ours');
select is((select count(*) from public.inventory_moves where item_id in (pg_temp.k('part'), pg_temp.k('old')) and transfer_id is not null),
  8::bigint, 'none of the refused moves left a row (still 4 moves, 8 rows)');

-- The app can't write a move row itself.
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id)
                           values (%L, 'move_out', 1, %L) $$, pg_temp.k('part'), pg_temp.k('truck')),
  '42501', 'Only the office can change stock.', 'the app can''t insert a move row directly');

-- ---------------------------------------------------------------- who may move (both ways)
select pg_temp.sign_in(pg_temp.k('tom'));
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'Tom (tech, no stock) can''t move stock');
select pg_temp.sign_in(pg_temp.k('dana'));
select public.foundation_set_person_permission(pg_temp.k('tom'), 'stock', true);
select public.foundation_set_person_permission(pg_temp.k('priya'), 'stock', false);
select pg_temp.sign_in(pg_temp.k('tom'));
select lives_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  'Tom with stock turned on can');
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'Priya with stock turned off can''t');
select pg_temp.sign_in(pg_temp.k('dana'));
select public.foundation_set_person_permission(pg_temp.k('tom'), 'stock', null);
select public.foundation_set_person_permission(pg_temp.k('priya'), 'stock', null);
select lives_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  'Dana (admin) can');

select pg_temp.sign_in_agent(pg_temp.k('priya'));
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  '42501', 'A person has to do this.', 'an agent can''t move stock');

-- ---------------------------------------------------------------- a half move, from our side
select pg_temp.sign_out();
create function pg_temp.half_move(item uuid, loc uuid) returns void language plpgsql as $$
begin
  insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, transfer_id)
  values ('d1000000-0000-4000-8000-000000000000', item, 'move_out', 1, loc, gen_random_uuid());
  set constraints public.inventory_moves_transfer_whole immediate;
end $$;
select throws_ok(format('select pg_temp.half_move(%L, %L)', pg_temp.k('part'), pg_temp.k('truck')),
  '23514', 'A move needs both halves: out of one location and into another.', 'our side: half a move is refused');
set constraints all deferred;
select throws_ok(format($$ insert into public.inventory_moves (client_id, item_id, kind, qty, location_id)
                           values ('d1000000-0000-4000-8000-000000000000', %L, 'move_in', 1, %L) $$, pg_temp.k('part'), pg_temp.k('truck')),
  '23514', null, 'our side: a move row needs a move id');

-- ---------------------------------------------------------------- Other Shop
select pg_temp.sign_in(pg_temp.k('olive'));
select is((select count(*) from public.inventory_move_v1 where item_id = pg_temp.k('part')), 0::bigint,
  'Olive sees none of our moves');
select is((select count(*) from public.inventory_item_v1 where id = pg_temp.k('part')), 0::bigint, 'nor our part');
select throws_ok(format('select pg_temp.move(%L, %L, %L, 1)', pg_temp.k('part'), pg_temp.k('truck'), pg_temp.k('shop')),
  '42501', 'Parts isn''t turned on for this business.', 'Other Shop (Parts off) can''t move stock');
select throws_ok(format('select public.inventory_shelf_words(%L, %L)', pg_temp.k('part'), pg_temp.k('shop')),
  '42501', 'Parts isn''t turned on for this business.', 'nor read the sentence');

select * from finish();
rollback;
