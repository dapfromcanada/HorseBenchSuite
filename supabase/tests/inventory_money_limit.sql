-- Cost and price have a limit, said in plain words (click-through finding E7, 2026-12-12).
-- Before: a price of 99999999999 gave the screen a raw "integer out of range" (PART-SAVE-22003),
-- and an import with it failed as a whole. Now: up to 999,999.99 is saved; above it the database
-- says "Enter an amount up to 999,999.99." on a save, and the import lists it as a problem.
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office, Grand River

-- ---------------------------------------------------------------- saving a part

select lives_ok($$insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents)
                  values ('LIM-1', 'Limit part (test)', 'each', 99999999, 99999999)$$,
                'up to 999,999.99 is saved');
select throws_ok($$update public.inventory_items set price_cents = 100000000 where part_number = 'LIM-1'$$,
                 '22003', 'Enter an amount up to 999,999.99.', 'a price above 999,999.99: the plain sentence');
select throws_ok($$update public.inventory_items set cost_cents = 100000000 where part_number = 'LIM-1'$$,
                 '22003', 'Enter an amount up to 999,999.99.', 'a cost above 999,999.99: the plain sentence');
select throws_ok($$insert into public.inventory_items (part_number, name, unit, price_cents)
                   values ('LIM-2', 'Too dear (test)', 'each', 2147483647)$$,
                 '22003', 'Enter an amount up to 999,999.99.', 'the largest the column holds is still refused');

-- ---------------------------------------------------------------- importing parts

select lives_ok($$select * from public.inventory_import($j$[
  {"line": 2, "part_number": "LIM-3", "name": "Too dear", "category": "", "unit": "each",
   "cost": "1", "price": "99999999999", "barcode": "", "reorder_level": "", "on_hand": "", "location": ""}
]$j$::jsonb, false)$$, 'an import with a huge price doesn''t fail as a whole');
select is((select problems from public.inventory_import($j$[
  {"line": 2, "part_number": "LIM-3", "name": "Too dear", "category": "", "unit": "each",
   "cost": "1000000", "price": "99999999999", "barcode": "", "reorder_level": "", "on_hand": "", "location": ""}
]$j$::jsonb, false)), array['Cost: Enter an amount up to 999,999.99.', 'Price: Enter an amount up to 999,999.99.'],
          'the import lists both as problems on the line');
select is((select cardinality(problems) from public.inventory_import($j$[
  {"line": 2, "part_number": "LIM-4", "name": "Dear but fine", "category": "", "unit": "each",
   "cost": "999,999.99", "price": "$999999.99", "barcode": "", "reorder_level": "", "on_hand": "", "location": ""}
]$j$::jsonb, false)), 0, 'the import takes 999,999.99');

select * from finish();
rollback;
