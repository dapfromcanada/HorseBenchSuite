-- Phase 4 wording (Derek, DECISIONS 2026-12-18, X9; explore pass 2 "Confusing words" 1 and 2).
-- 1. A second location with the same name (any case, archived ones too) says so, by name:
--    "There's already a location called Van 1." (23505), not the database's own words.
-- 2. An archived part takes no Receive, no Count and no edit until it is brought back:
--    "SK-220 is archived. Bring it back first." (23514). Bringing it back works, then all of
--    them work again. Our side is not stopped. Everything is rolled back.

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

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office, Grand River

-- ---------------------------------------------------------------- 1. duplicate location names

with x as (insert into public.inventory_locations (name) values ('Van 1') returning id) insert into k select 'van', id from x;
select throws_ok($$ insert into public.inventory_locations (name) values ('Van 1') $$,
  '23505', 'There''s already a location called Van 1.', 'the same name again is refused by name');
select throws_ok($$ insert into public.inventory_locations (name) values ('  van 1 ') $$,
  '23505', 'There''s already a location called Van 1.', 'any case and spaces: still the same name');
with x as (insert into public.inventory_locations (name) values ('Van 2') returning id) insert into k select 'van2', id from x;
select throws_ok(format($$ update public.inventory_locations set name = 'VAN 1' where id = %L $$, pg_temp.k('van2')),
  '23505', 'There''s already a location called Van 1.', 'renaming onto a used name is refused by name');
update public.inventory_locations set archived = true where id = pg_temp.k('van');
select throws_ok($$ insert into public.inventory_locations (name) values ('Van 1') $$,
  '23505', 'There''s already a location called Van 1.', 'an archived location''s name is still used');
select lives_ok(format($$ update public.inventory_locations set archived = false where id = %L $$, pg_temp.k('van')),
  'bringing a location back is not a duplicate of itself');
select lives_ok($$ insert into public.inventory_locations (name) values ('Van 3') $$, 'a new name works');

-- ---------------------------------------------------------------- 2. an archived part

with x as (insert into public.inventory_items (part_number, name, unit) values ('ARC-1', 'Archive test part', 'each') returning id)
  insert into k select 'part', id from x;
select lives_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 5, %L) $$,
  pg_temp.k('part'), pg_temp.k('van')), 'before archiving: Receive works');
select lives_ok(format($$ update public.inventory_items set archived = true where id = %L $$, pg_temp.k('part')), 'Archive works');

select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 2, %L) $$,
  pg_temp.k('part'), pg_temp.k('van')),
  '23514', 'ARC-1 is archived. Bring it back first.', 'archived: Receive is refused');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 4, %L, 'Shelf count') $$,
  pg_temp.k('part'), pg_temp.k('van')),
  '23514', 'ARC-1 is archived. Bring it back first.', 'archived: Count is refused');
select throws_ok(format($$ update public.inventory_items set name = 'Changed while archived' where id = %L $$, pg_temp.k('part')),
  '23514', 'ARC-1 is archived. Bring it back first.', 'archived: Edit is refused');

select lives_ok(format($$ update public.inventory_items set archived = false where id = %L $$, pg_temp.k('part')), 'Bring back works');
select lives_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 4, %L, 'Shelf count') $$,
  pg_temp.k('part'), pg_temp.k('van')), 'brought back: Count works again');
select lives_ok(format($$ update public.inventory_items set name = 'Changed after bring back' where id = %L $$, pg_temp.k('part')),
  'brought back: Edit works again');

select pg_temp.sign_out();

-- Our side is not stopped by the archived rule (check-ins and fixes still land).
update public.inventory_items set archived = true where id = pg_temp.k('part');
select lives_ok(format($$ update public.inventory_items set name = 'Our side change' where id = %L $$, pg_temp.k('part')),
  'our side: an archived part can still be changed');

select * from finish();
rollback;
