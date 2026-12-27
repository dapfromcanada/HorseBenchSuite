-- Stock (modules/inventory/SPEC.md "Tests": Stock): receive, count, allocate, return and use move
-- on hand exactly; every rule refuses with its message; history can't be edited.
-- Grand River (inventory on). Test parts and locations are made here (TST-…), so this file doesn't
-- depend on the seed's parts. Everything is rolled back.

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

-- Slice 5.8: run a save that takes a location below zero, read what it left (on hand there, the
-- flag, the screens' sentence), then undo it, so the lines after see the same stock as before.
create function pg_temp.short(stmt text, item uuid, loc uuid) returns text[] language plpgsql as $f$
declare r text[];
begin
  begin
    execute stmt;
    r := array[(select v.on_hand::text from public.inventory_item_v1 v where v.id = item and v.location_id = loc),
               (select v.warning from public.inventory_item_v1 v where v.id = item and v.location_id = loc),
               public.inventory_shelf_words(item, loc)];
    raise exception 'undo' using errcode = 'HB001';
  exception when sqlstate 'HB001' then
    null;
  end;
  return r;
end $f$;
-- Ids used below, readable by everyone in the test.
create temp table k (name text primary key, id uuid);
grant select, insert, update on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
create function pg_temp.on_hand(part text, loc text) returns numeric language sql as $$
  select coalesce((select on_hand from public.inventory_item_v1
                   where part_number = part and location_name = loc), 0)
$$;
create function pg_temp.allocated_on(job uuid, part text) returns numeric language sql as $$
  select coalesce(sum(case kind when 'allocate' then qty else -qty end), 0)
  from public.inventory_job_parts_v1 where job_id = job and part_number = part and not needs_review
$$;

-- Priya (office) sets up: two locations, two parts, stock received.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (insert into public.inventory_locations (name) values ('Test shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_locations (name) values ('Back room') returning id) insert into k select 'back', id from x;
with x as (insert into public.inventory_items
  (part_number, name, category, unit, cost_cents, price_cents, reorder_level)
  values ('TST-220', 'Seal kit (test)', 'seals', 'each', 3100, 6450, 2) returning id) insert into k select 'kit', id from x;
with x as (insert into public.inventory_items
  (part_number, name, category, unit, cost_cents, price_cents, reorder_level)
  values ('TST-OIL', 'Hydraulic oil (test)', 'fluids', 'L', 410, 925, 10) returning id) insert into k select 'oil', id from x;

select lives_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 5, %L)$$,
                       pg_temp.k('kit'), pg_temp.k('shelf')), 'office receives 5 seal kits');
select lives_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 20.5, %L)$$,
                       pg_temp.k('oil'), pg_temp.k('shelf')), 'office receives 20.5 L of oil (parts of a unit are fine for L)');
select is(pg_temp.on_hand('TST-220', 'Test shelf'), 5::numeric, 'on hand: 5 kits');
select is(pg_temp.on_hand('TST-OIL', 'Test shelf'), 20.5::numeric, 'on hand: 20.5 L');
select is((select by_user_id from public.inventory_moves where item_id = pg_temp.k('kit')),
          'd1000000-0000-4000-8000-000000000002'::uuid, 'the move names who did it');

-- Count: a signed change with a reason.
select lives_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', -1, %L, 'One kit torn')$$,
                       pg_temp.k('kit'), pg_temp.k('shelf')), 'count: one fewer, with a reason');
select is(pg_temp.on_hand('TST-220', 'Test shelf'), 4::numeric, 'on hand after the count: 4');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'count', 1, %L)$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'Say why the count changed.', 'a count needs a reason');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 1, %L, '  ')$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'Say why the count changed.', 'a blank reason is no reason');
select lives_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 0, %L, 'x')$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 'a count of no change is saved (it confirms on hand; explore #8)');

-- Real quantities.
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 0, %L)$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'Enter more than 0.', 'receive 0: refused');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', -2, %L)$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'Enter more than 0.', 'receive less than 0: refused');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1.5, %L)$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'TST-220 is counted in whole units.', 'receive 1.5 of an each part: refused');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 0.5, %L, 'x')$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'TST-220 is counted in whole units.', 'count 0.5 of an each part: refused');

-- A job to put parts on (open, made by Priya) and one for the tablet (scheduled for Tom today).
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Stock test job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Stock test job, out' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'outjob', id from x;
select public.scheduling_assign(pg_temp.k('outjob'), 'd1000000-0000-4000-8000-000000000005',
                                public.foundation_client_today(), null, null);

-- Allocate and return.
select lives_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('shelf')),
                'allocate 1 kit to the job from Test shelf');
select is(pg_temp.on_hand('TST-220', 'Test shelf'), 3::numeric, 'on hand down by 1: 3');
select is(pg_temp.allocated_on(pg_temp.k('job'), 'TST-220'), 1::numeric, '1 kit on the job');
select is((select allocated from public.inventory_item_v1 where part_number = 'TST-220' and location_name = 'Test shelf'),
          1::numeric, 'the part shows 1 allocated');
select lives_ok(format('select public.inventory_allocate(%L, %L, 4, null)', pg_temp.k('job'), pg_temp.k('oil')),
                'allocate 4 L of oil, no location named: the job''s location');
select is((select location_name from public.inventory_job_parts_v1 where job_id = pg_temp.k('job') and part_number = 'TST-OIL'),
          'Test shelf', 'the oil came from Test shelf (where the job''s parts are)');
select is(pg_temp.on_hand('TST-OIL', 'Test shelf'), 16.5::numeric, 'oil on hand: 16.5 L');

select is(pg_temp.short(format('select public.inventory_allocate(%L, %L, 4, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('shelf')), pg_temp.k('kit'), pg_temp.k('shelf')),
          array['-1', 'Count this part: stock went below zero.', 'Saved. Count this part: Test shelf now shows -1 of TST-220.'], 'more than is there: saved, Test shelf at -1 and flagged (slice 5.8)');
select is(pg_temp.short(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('back')), pg_temp.k('kit'), pg_temp.k('back')),
          array['-1', 'Count this part: stock went below zero.', 'Saved. Count this part: Back room now shows -1 of TST-220.'], 'nothing in Back room: saved, at -1 and flagged (slice 5.8)');
select throws_ok(format('select public.inventory_allocate(%L, %L, 0, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'Enter more than 0.', 'allocate 0: refused');
select throws_ok(format('select public.inventory_allocate(%L, %L, 0.5, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'TST-220 is counted in whole units.', 'allocate half a kit: refused');

select throws_ok(format('select public.inventory_return(%L, %L, 2)', pg_temp.k('job'), pg_temp.k('kit')),
                 '23514', 'Only 1 of TST-220 is on this job.', 'can''t return what wasn''t given');
select lives_ok(format('select public.inventory_return(%L, %L, 1)', pg_temp.k('job'), pg_temp.k('kit')), 'return the kit');
select is(pg_temp.on_hand('TST-220', 'Test shelf'), 4::numeric, 'back on the shelf: 4');
select is(pg_temp.allocated_on(pg_temp.k('job'), 'TST-220'), 0::numeric, 'none on the job');
select throws_ok(format('select public.inventory_return(%L, %L, 1)', pg_temp.k('job'), pg_temp.k('kit')),
                 '23514', 'Only 0 of TST-220 are on this job.', 'nothing left to return');

-- Use online (a job done without a tablet): from the allocation first, then from the shelf.
select lives_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('shelf')),
                'allocate 1 kit again');
select lives_ok(format($$select public.inventory_use(%L, '[{"item_id": "%s", "qty": 2}]')$$, pg_temp.k('job'), pg_temp.k('kit')),
                'record 2 kits used: 1 allocated, 1 more from the shelf');
select is(pg_temp.on_hand('TST-220', 'Test shelf'), 2::numeric, 'on hand: 4 - 1 - 1 = 2');
select is(pg_temp.allocated_on(pg_temp.k('job'), 'TST-220'), 0::numeric, 'nothing left allocated');
select results_eq(format($$select sum(qty), min(price_cents), max(price_cents) from public.inventory_job_parts_v1
                          where job_id = %L and part_number = 'TST-220' and kind = 'use'$$, pg_temp.k('job')),
                  $$values (2::numeric, 6450, 6450)$$, '2 used, at the price of the day (6450)');
select is(pg_temp.short(format($$select public.inventory_use(%L, '[{"item_id": "%s", "qty": 3}]')$$, pg_temp.k('job'), pg_temp.k('kit')), pg_temp.k('kit'), pg_temp.k('shelf')),
          array['-1', 'Count this part: stock went below zero.', 'Saved. Count this part: Test shelf now shows -1 of TST-220.'], 'online use past the shelf: saved, at -1 and flagged (slice 5.8)');
select throws_ok(format($$select public.inventory_use(%L, '[{"item_id": "%s", "qty": 0}]')$$, pg_temp.k('job'), pg_temp.k('kit')),
                 '23514', 'Enter more than 0.', 'use 0: refused');

-- A later price change doesn't change a finished line.
update public.inventory_items set price_cents = 7000 where id = pg_temp.k('kit');
select is((select max(price_cents) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job') and kind = 'use'),
          6450, 'still 6450 after the price changed to 7000');

-- Low: on hand at or below the reorder level.
select is((select low from public.inventory_item_v1 where part_number = 'TST-220' and location_name = 'Test shelf'),
          true, 'TST-220: 2 on hand, reorder level 2: low');
select is((select low from public.inventory_item_v1 where part_number = 'TST-OIL' and location_name = 'Test shelf'),
          false, 'TST-OIL: 16.5 on hand, reorder level 10: not low');

-- One part number (and barcode) each.
select throws_ok($$insert into public.inventory_items (part_number, name) values ('TST-220', 'Another')$$,
                 '23505', 'Part number TST-220 is already used.', 'a second TST-220 is refused');
select throws_ok($$insert into public.inventory_items (part_number, name) values ('tst-220', 'Another')$$,
                 '23505', 'Part number tst-220 is already used.', 'any case');
update public.inventory_items set barcode = '0001112223334' where id = pg_temp.k('kit');
select throws_ok($$insert into public.inventory_items (part_number, name, barcode) values ('TST-999', 'Another', '0001112223334')$$,
                 '23505', 'Barcode 0001112223334 is already used.', 'a second part with the same barcode is refused');

-- Archive, don't delete.
select throws_ok(format('delete from public.inventory_items where id = %L', pg_temp.k('kit')),
                 '23514', 'TST-220 has history. Archive it instead.', 'a part with history can''t be deleted');
select throws_ok(format('delete from public.inventory_locations where id = %L', pg_temp.k('shelf')),
                 '23514', 'Test shelf has history. Archive it instead.', 'a location with history can''t be deleted');
select lives_ok(format('update public.inventory_items set archived = true where id = %L', pg_temp.k('oil')), 'archive a part');
insert into public.inventory_items (part_number, name) values ('TST-NEW', 'Never used');
select lives_ok($$delete from public.inventory_items where part_number = 'TST-NEW'$$, 'a part with no history can be deleted');
select lives_ok(format('delete from public.inventory_locations where id = %L', pg_temp.k('back')), 'a location with no history can be deleted');

-- No edits to history, from the app or our side.
select throws_ok(format('update public.inventory_moves set qty = 99 where item_id = %L', pg_temp.k('kit')),
                 '42501', null, 'the office can''t change a move');
select throws_ok(format('delete from public.inventory_moves where item_id = %L', pg_temp.k('kit')),
                 '42501', null, 'the office can''t delete a move');
-- allocate, use and return moves come only from the functions.
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id, job_id) values (%L, 'allocate', 1, %L, %L)$$,
                        pg_temp.k('kit'), pg_temp.k('shelf'), pg_temp.k('job')),
                 '42501', 'Only the office can change stock.', 'a direct allocate move is refused');

-- Out means frozen.
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom takes the job out
select lives_ok(format($$select public.jobs_check_out(%L, 'tab-stock')$$, pg_temp.k('outjob')), 'Tom takes the job out');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('outjob'), pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'no allocating while out');
select throws_ok(format('select public.inventory_return(%L, %L, 1)', pg_temp.k('outjob'), pg_temp.k('kit')),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'no returning while out');
select throws_ok(format($$select public.inventory_use(%L, '[{"item_id": "%s", "qty": 1}]')$$, pg_temp.k('outjob'), pg_temp.k('kit')),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'no recording used while out');

-- Only open work.
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)',
                        (select id from public.jobs where status = 'done' order by number limit 1), pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'This job is done. Parts can''t be added now.', 'not to a done job');
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)',
                        (select id from public.jobs where status = 'cancelled' order by number limit 1), pg_temp.k('kit'), pg_temp.k('shelf')),
                 '23514', 'This job is cancelled. Parts can''t be added now.', 'not to a cancelled job');

-- Office does stock.
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom, a tech
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('shelf')),
                 '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech can''t allocate');
select throws_ok(format('select public.inventory_return(%L, %L, 1)', pg_temp.k('job'), pg_temp.k('kit')),
                 '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech can''t return');
select throws_ok(format($$select public.inventory_use(%L, '[{"item_id": "%s", "qty": 1}]')$$, pg_temp.k('job'), pg_temp.k('kit')),
                 '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech can''t record used online');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L)$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech can''t receive');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 1, %L, 'x')$$,
                        pg_temp.k('kit'), pg_temp.k('shelf')),
                 '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech can''t count');
select throws_ok($$insert into public.inventory_items (part_number, name) values ('TST-T', 'Tech part')$$,
                 '42501', 'Only the office can change stock.', 'a tech can''t add a part');
select throws_ok(format('update public.inventory_items set price_cents = 1 where id = %L', pg_temp.k('kit')),
                 '42501', 'Only the office can change stock.', 'a tech can''t edit a part');
select throws_ok($$insert into public.inventory_locations (name) values ('Truck')$$,
                 '42501', 'Only the office can change stock.', 'a tech can''t add a location');
select is((select count(*) from public.inventory_item_v1 where part_number = 'TST-220'), 1::bigint, 'a tech can see the parts');
select pg_temp.sign_out();

-- Own business only: Other Shop's part, location and job (made as our side).
insert into public.inventory_items (client_id, part_number, name) values ('d2000000-0000-4000-8000-000000000000', 'OS-1', 'Other part');
insert into public.inventory_locations (client_id, name) values ('d2000000-0000-4000-8000-000000000000', 'Other shelf');
insert into k select 'os_item', id from public.inventory_items where part_number = 'OS-1';
insert into k select 'os_loc', id from public.inventory_locations where name = 'Other shelf';
insert into k select 'os_job', id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' order by number limit 1;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('os_item'), pg_temp.k('shelf')),
                 '42501', 'That part isn''t in this business.', 'another business''s part');
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('kit'), pg_temp.k('os_loc')),
                 '42501', 'That part isn''t in this business.', 'another business''s location');
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('os_job'), pg_temp.k('kit'), pg_temp.k('shelf')),
                 '42501', 'That part isn''t in this business.', 'another business''s job');
select throws_ok(format('select public.inventory_return(%L, %L, 1)', pg_temp.k('os_job'), pg_temp.k('kit')),
                 '42501', 'That part isn''t in this business.', 'return on another business''s job');
select throws_ok(format($$select public.inventory_use(%L, '[{"item_id": "%s", "qty": 1}]')$$, pg_temp.k('job'), pg_temp.k('os_item')),
                 '42501', 'That part isn''t in this business.', 'use another business''s part');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L)$$,
                        pg_temp.k('os_item'), pg_temp.k('shelf')),
                 '42501', 'That part isn''t in this business.', 'receive another business''s part');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L)$$,
                        pg_temp.k('kit'), pg_temp.k('os_loc')),
                 '42501', 'That part isn''t in this business.', 'receive into another business''s location');
select is((select count(*) from public.inventory_item_v1 where part_number = 'OS-1'), 0::bigint, 'Other Shop''s part is not seen');
select pg_temp.sign_out();

-- History can't be changed by our side either.
select throws_ok(format('update public.inventory_moves set qty = 99 where item_id = %L', pg_temp.k('kit')),
                 '42501', null, 'our side can''t change a move');
select throws_ok(format('delete from public.inventory_moves where item_id = %L', pg_temp.k('kit')),
                 '42501', null, 'our side can''t delete a move');

-- Audited.
select cmp_ok((select count(*) from public.audit_log where table_name = 'inventory_moves'
               and row_id in (select id::text from public.inventory_moves where item_id = pg_temp.k('kit'))),
              '>=', 7::bigint, 'every move of the kit is in the audit log');
select cmp_ok((select count(*) from public.audit_log where table_name = 'inventory_items' and row_id = pg_temp.k('kit')::text),
              '>=', 3::bigint, 'the part''s add and edits are in the audit log');

select * from finish();
rollback;
