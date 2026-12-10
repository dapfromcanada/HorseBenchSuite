-- Import parts (modules/inventory/SPEC.md "Setup step": by hand, or an import with preview, all or
-- nothing; docs/CONTRACTS.md §9). A file with one bad row saves nothing and lists the row; a good
-- file saves every row (and its opening stock as a receive); the same file twice reports the
-- duplicates and saves nothing; only the office, only with the add-on. Everything is rolled back.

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

-- A good file: three parts; one with stock in the named location, one with stock in the default
-- location (the first by name), one with no stock. Cost and price in the ways people type them.
create temp table good (rows jsonb);
grant select on good to public;
insert into good values ($j$[
  {"line": 2, "part_number": "IMP-1", "name": "Imported bearing", "category": "Bearings", "unit": "each",
   "cost": "6.50", "price": "$12.95", "barcode": "IMP-BAR-1", "reorder_level": "4", "on_hand": "10", "location": "shop"},
  {"line": 3, "part_number": "IMP-2", "name": "Imported oil", "category": "", "unit": "l",
   "cost": "1,204.5", "price": "9.25", "barcode": "", "reorder_level": "", "on_hand": "12.5", "location": ""},
  {"line": 4, "part_number": "IMP-3", "name": "Imported belt", "category": "belts", "unit": "",
   "cost": "", "price": "", "barcode": "", "reorder_level": "2", "on_hand": "", "location": ""}
]$j$);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office, Grand River

-- ---------------------------------------------------------------- preview saves nothing

select is((select count(*) from public.inventory_import((select rows from good), false) where cardinality(problems) > 0),
          0::bigint, 'the good file: no problems in the preview');
select is((select count(*) from public.inventory_items where part_number like 'IMP-%'), 0::bigint,
          'the preview saved nothing');

-- ---------------------------------------------------------------- a bad row: nothing saved, every problem listed

create temp table bad as
  select * from public.inventory_import((select rows from good) || $j$[
    {"line": 5, "part_number": "", "name": "", "unit": "box", "cost": "abc", "price": "-1",
     "reorder_level": "-2", "on_hand": "x", "location": "Van"},
    {"line": 6, "part_number": "sk-220", "name": "Duplicate of the seed", "barcode": "IMP-BAR-1",
     "on_hand": "1.5"},
    {"line": 7, "part_number": "imp-1", "name": "Twice in the file"}
  ]$j$::jsonb, true);

select is((select count(*) from public.inventory_items where part_number ilike 'IMP-%'), 0::bigint,
          'a file with bad rows saves nothing, not even its good rows');
select is((select problems from bad where line = 5), array[
  'Enter a part number.', 'Enter a name.', 'Unit: use each, L, m or kg.',
  'Cost: Enter an amount of 0 or more, like 64.50.', 'Price: Enter an amount of 0 or more, like 64.50.',
  'Enter a reorder level of 0 or more.', 'On hand: Enter 0 or more.', 'There''s no stock location called Van.'],
  'line 5: every problem, in the database''s words');
select is((select problems from bad where line = 6), array[
  'Part number sk-220 is already used.', 'Line 2 already has barcode IMP-BAR-1.', 'sk-220 is counted in whole units.'],
  'line 6: a part number already used (any case), a barcode twice in the file, whole units');
select is((select problems from bad where line = 7), array['Line 2 already has part number imp-1.'],
          'line 7: a part number twice in the file (any case)');
select is((select array_agg(line order by line) from bad where cardinality(problems) = 0), array[2, 3, 4],
          'the good rows are listed as good');

-- ---------------------------------------------------------------- the good file saves every row

select is((select count(*) from public.inventory_import((select rows from good), true) where cardinality(problems) > 0),
          0::bigint, 'the good file saves with no problems');
select results_eq(
  $$select part_number, name, category, unit, cost_cents, price_cents, barcode, reorder_level::numeric
    from public.inventory_item_v1 where part_number like 'IMP-%' order by part_number$$,   -- the office reads prices through the view (no app user selects them from the table)
  $$values ('IMP-1', 'Imported bearing', 'bearings', 'each', 650, 1295, 'IMP-BAR-1', 4::numeric),
           ('IMP-2', 'Imported oil', null, 'L', 120450, 925, null, 0::numeric),
           ('IMP-3', 'Imported belt', 'belts', 'each', 0, 0, null, 2::numeric)$$,
  'every part saved as typed: category in small letters, unit matched (l -> L), money in cents, blanks 0');
select results_eq(
  $$select part_number, location_name, on_hand from public.inventory_item_v1
    where part_number like 'IMP-%' order by part_number$$,
  $$values ('IMP-1', 'Shop', 10::numeric), ('IMP-2', 'Shop', 12.5::numeric), ('IMP-3', null, 0::numeric)$$,
  'opening stock received: in the named location, or the first one (Shop); none for a blank');
select is((select count(*) from public.inventory_moves m join public.inventory_items i on i.id = m.item_id
           where i.part_number like 'IMP-%' and m.kind = 'receive' and m.by_user_id = 'd1000000-0000-4000-8000-000000000002'),
          2::bigint, 'two receive moves, by Priya');

-- ---------------------------------------------------------------- the same file twice: duplicates, nothing saved

select is((select array_agg(problems[1] order by line) from public.inventory_import((select rows from good), true)),
          array['Part number IMP-1 is already used.', 'Part number IMP-2 is already used.', 'Part number IMP-3 is already used.'],
          'the same file again: every row is a duplicate');
select is((select count(*) from public.inventory_items where part_number like 'IMP-%'), 3::bigint,
          'and nothing more was saved');

-- ---------------------------------------------------------------- file-level refusals, who may import

select throws_ok($$select * from public.inventory_import('[]', false)$$, '22023',
  'The file has no parts in it. Use the template: one row per part.', 'an empty file is refused');
select throws_ok(format($$select * from public.inventory_import(%L, false)$$,
  (select jsonb_agg(jsonb_build_object('part_number', 'X' || g, 'name', 'x')) from generate_series(1, 2001) g)),
  '22023', 'A file can have at most 2000 rows. Split it into smaller files.', 'more than 2000 rows is refused');

select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000006');   -- Aaron, tech
select throws_ok($$select * from public.inventory_import((select rows from good), false)$$, '42501',
  'Only the office can change stock.', 'a tech can''t import parts');

select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, Other Shop (inventory off)
select throws_ok($$select * from public.inventory_import((select rows from good), false)$$, '42501',
  'Parts isn''t turned on for this business.', 'a business without the add-on can''t import parts');

select pg_temp.sign_out();
set local role anon;
select throws_ok($$select * from public.inventory_import('[{"part_number":"A","name":"B"}]', false)$$, '42501',
  null, 'signed out (anon): can''t run it');
reset role;

-- ---------------------------------------------------------------- no location at all

select pg_temp.sign_out();
insert into public.clients (id, name, plan_code) values ('c9000000-0000-4000-8000-0000000000c9', 'Import Test I', 'team_5');
insert into auth.users (id, instance_id, aud, role, email)
values ('c9000000-0000-4000-8000-0000000000c1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'owner@import-i.test');
insert into public.users (id, client_id, full_name, email, role, status)
values ('c9000000-0000-4000-8000-0000000000c1', 'c9000000-0000-4000-8000-0000000000c9', 'Ida Owner', 'owner@import-i.test', 'owner', 'active');
select public.foundation_turn_module_on('c9000000-0000-4000-8000-0000000000c9', 'inventory');
select pg_temp.sign_in('c9000000-0000-4000-8000-0000000000c1');
select is((select problems from public.inventory_import('[{"line": 2, "part_number": "IMP-1", "name": "x", "on_hand": "3"}]', false)),
          array['Add a stock location first.'], 'stock with no location to put it in: "Add a stock location first."');
select is((select cardinality(problems) from public.inventory_import('[{"line": 2, "part_number": "IMP-1", "name": "x"}]', true)),
          0, 'a part with no stock needs no location; another business''s IMP-1 is no duplicate');
select is((select count(*) from public.inventory_items), 1::bigint, 'this business sees only its own one part');

select * from finish();
rollback;
