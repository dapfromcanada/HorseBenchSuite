-- Slice 5.7: the to-buy list per work order (SPEC "Slice 5.7", oversight/SPEC_DRAFT_5_7_to_buy.md,
-- Derek 2026-12-23). Every row of the spec's Rules table that is inventory's, both ways where a
-- permission is involved:
--   request: the work order's supervisor or crew, or 'jobs' (standing in for plan_work_orders,
--   as since 5.2); not on a done or cancelled work order; quantity above 0; a part or plain words;
--   order, receive, cancel: 'buy', and a person (an agent may only request);
--   steps only forward; cancel only before received;
--   receiving a part: a location, a receive move and a hold for the work order, all or nothing;
--   fewer than ordered: the rest stays as its own ordered line;
--   a vendor of the caller's own shop; the add-on; each shop sees only its own lines.
-- Everything is rolled back.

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
grant select, insert on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
grant execute on function pg_temp.k(text) to public;
-- On hand of the bolts at the shelf, and how many are held for a work order (our side's sums).
create function pg_temp.on_hand() returns numeric language sql as $$
  select coalesce(sum(case kind when 'allocate' then -qty when 'use' then 0 else qty end), 0)
  from public.inventory_moves where item_id = pg_temp.k('bolt') and location_id = pg_temp.k('shelf') and not needs_review
$$;
create function pg_temp.held(wo uuid) returns numeric language sql as $$
  select coalesce(sum(case kind when 'allocate' then qty else -qty end), 0)
  from public.inventory_moves where work_order_id = wo and item_id = pg_temp.k('bolt') and not needs_review
    and kind in ('allocate', 'use', 'return')
$$;
grant execute on function pg_temp.on_hand() to public;
grant execute on function pg_temp.held(uuid) to public;
create function pg_temp.status(line text) returns text language sql as $$
  select status from public.inventory_buy_lines where id = pg_temp.k(line)
$$;

-- Ids.
insert into k values
  ('dana',  'd1000000-0000-4000-8000-000000000001'), ('priya', 'd1000000-0000-4000-8000-000000000002'),
  ('marcus','d1000000-0000-4000-8000-000000000003'), ('tom',   'd1000000-0000-4000-8000-000000000005'),
  ('olive', 'd2000000-0000-4000-8000-000000000001');

-- ---------------------------------------------------------------- setup

-- Priya (office): a shelf, a part, a job with work orders 2 and 3.
select pg_temp.sign_in(pg_temp.k('priya'));
with x as (insert into public.inventory_locations (name) values ('Buy shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents)
  values ('AB-58', 'Anchor bolt 5/8 in (test)', 'each', 250, 600) returning id) insert into k select 'bolt', id from x;
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Lathe set (buy test)' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'Set, level, anchor') returning id) insert into k select 'wo', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'Done one') returning id) insert into k select 'wo_done', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'Cancelled one') returning id) insert into k select 'wo_cancelled', id from x;
select pg_temp.sign_out();

-- Our side: Marcus on the crew; a done and a cancelled work order; two vendors; Other Shop's own
-- location (for a stranger location), and one line of Other Shop's (for isolation).
insert into public.work_order_people (client_id, work_order_id, user_id, role)
values ('d1000000-0000-4000-8000-000000000000', pg_temp.k('wo'), pg_temp.k('marcus'), 'crew'),
       ('d1000000-0000-4000-8000-000000000000', pg_temp.k('wo_done'), pg_temp.k('marcus'), 'crew'),
       ('d1000000-0000-4000-8000-000000000000', pg_temp.k('wo_cancelled'), pg_temp.k('marcus'), 'crew');
update public.work_orders set status = 'done' where id = pg_temp.k('wo_done');
update public.work_orders set status = 'cancelled' where id = pg_temp.k('wo_cancelled');
with x as (insert into public.vendors (client_id, name, kind) values ('d1000000-0000-4000-8000-000000000000', 'Brant Supply (test)', 'supplier') returning id)
  insert into k select 'vendor', id from x;
with x as (insert into public.vendors (client_id, name, kind) values ('d2000000-0000-4000-8000-000000000000', 'Other Supply (test)', 'supplier') returning id)
  insert into k select 'other_vendor', id from x;
with x as (insert into public.inventory_locations (client_id, name) values ('d2000000-0000-4000-8000-000000000000', 'Other shelf (test)') returning id)
  insert into k select 'other_shelf', id from x;
insert into k select 'other_wo', w.id from public.work_orders w where w.client_id = 'd2000000-0000-4000-8000-000000000000' limit 1;
with x as (insert into public.inventory_buy_lines (client_id, work_order_id, description, qty, unit, status, requested_at)
  values ('d2000000-0000-4000-8000-000000000000', pg_temp.k('other_wo'), 'Other Shop rope (test)', 2, 'each', 'requested', now()) returning id)
  insert into k select 'other_line', id from x;
select is((select on_hand from public.inventory_item_v1 where part_number = 'AB-58' limit 1), 0::numeric, 'setup: no bolts on hand');
select throws_ok(format($$ insert into public.inventory_buy_lines (client_id, work_order_id, description, qty, unit, vendor_id)
  values ('d1000000-0000-4000-8000-000000000000', %L, 'Mixed', 1, 'each', %L) $$, pg_temp.k('wo'), pg_temp.k('other_vendor')),
  '42501', 'This record belongs to another business.', 'our side: a line can''t point at another shop''s vendor');

-- ---------------------------------------------------------------- request

-- Marcus (tech, on the crew): a part and plain words.
select pg_temp.sign_in(pg_temp.k('marcus'));
with x as (select public.inventory_buy_request(pg_temp.k('wo'), pg_temp.k('bolt'), null, 8, null, null, null) as id)
  insert into k select 'bolts', id from x;
select is((select row(status, qty, unit, requested_by, item_id)::text from public.inventory_buy_lines where id = pg_temp.k('bolts')),
  row('requested', 8::numeric, 'each', pg_temp.k('marcus'), pg_temp.k('bolt'))::text,
  'Marcus (on the crew) asks for 8 anchor bolts: requested, the part''s unit, by him');
with x as (select public.inventory_buy_request(pg_temp.k('wo'), null, '  Shims  ', 1, 'pack', null, 'For the tailstock') as id)
  insert into k select 'shims', id from x;
select is((select row(description, unit, note, status)::text from public.inventory_buy_lines where id = pg_temp.k('shims')),
  row('Shims', 'pack', 'For the tailstock', 'requested')::text, 'and "Shims, 1 pack" in plain words');
select throws_ok(format($$ select public.inventory_buy_request(%L, null, '  ', 1, null, null, null) $$, pg_temp.k('wo')),
  '23514', 'Pick a part or type what''s needed.', 'neither a part nor words is refused');
select throws_ok(format($$ select public.inventory_buy_request(%L, %L, null, 0, null, null, null) $$, pg_temp.k('wo'), pg_temp.k('bolt')),
  '23514', 'Enter more than 0.', 'a quantity of 0 is refused');
select throws_ok(format($$ select public.inventory_buy_request(%L, %L, null, 1.5, null, null, null) $$, pg_temp.k('wo'), pg_temp.k('bolt')),
  '23514', 'AB-58 is counted in whole units.', 'half a bolt is refused (today''s words)');
select throws_ok(format($$ select public.inventory_buy_request(%L, %L, null, 1, null, null, null) $$, pg_temp.k('wo_done'), pg_temp.k('bolt')),
  '23514', 'This work order is done. Parts can''t be added now.', 'not on a done work order');
select throws_ok(format($$ select public.inventory_buy_request(%L, %L, null, 1, null, null, null) $$, pg_temp.k('wo_cancelled'), pg_temp.k('bolt')),
  '23514', 'This work order is cancelled. Parts can''t be added now.', 'not on a cancelled work order');
select throws_ok(format($$ select public.inventory_buy_request(%L, %L, null, 1, null, null, null) $$, pg_temp.k('other_wo'), pg_temp.k('bolt')),
  '42501', 'That part isn''t in this business.', 'not on another shop''s work order');
select pg_temp.sign_out();

-- Tom (tech, not on it, no 'jobs'): refused. Priya (office, 'jobs', not on it): allowed.
select pg_temp.sign_in(pg_temp.k('tom'));
select throws_ok(format($$ select public.inventory_buy_request(%L, null, 'Grout', 1, null, null, null) $$, pg_temp.k('wo')),
  '42501', 'Only the people on this work order can ask for parts.', 'Tom, not on the work order, can''t ask');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('priya'));
select lives_ok(format($$ select public.inventory_buy_request(%L, null, 'Grout', 2, 'bag', current_date + 3, null) $$, pg_temp.k('wo')),
  'Priya (planner: jobs) can ask without being on it');
select pg_temp.sign_out();
-- Both ways: Priya with 'jobs' off is refused; Tom with 'jobs' on is allowed.
select pg_temp.sign_in(pg_temp.k('dana'));
select public.foundation_set_person_permission(pg_temp.k('priya'), 'jobs', false);
select public.foundation_set_person_permission(pg_temp.k('tom'), 'jobs', true);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ select public.inventory_buy_request(%L, null, 'Grout', 1, null, null, null) $$, pg_temp.k('wo')),
  '42501', 'Only the people on this work order can ask for parts.', 'Priya with jobs off, not on it: refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('tom'));
select lives_ok(format($$ select public.inventory_buy_request(%L, null, 'Grout', 1, null, null, null) $$, pg_temp.k('wo')),
  'Tom with jobs on: allowed');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('dana'));
select public.foundation_set_person_permission(pg_temp.k('priya'), 'jobs', null);
select public.foundation_set_person_permission(pg_temp.k('tom'), 'jobs', null);
select pg_temp.sign_out();

-- An agent may request.
select pg_temp.sign_in_agent(pg_temp.k('marcus'));
with x as (select public.inventory_buy_request(pg_temp.k('wo'), null, 'Level (agent)', 1, null, null, null) as id)
  insert into k select 'agent_line', id from x;
select is(pg_temp.status('agent_line'), 'requested', 'an agent can request a line');
select pg_temp.sign_out();

-- Nobody writes the table directly.
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ insert into public.inventory_buy_lines (work_order_id, description, qty, unit) values (%L, 'x', 1, 'each') $$, pg_temp.k('wo')),
  '42501', 'Use the To buy list to change it.', 'the office can''t insert a line directly');
select throws_ok(format($$ update public.inventory_buy_lines set status = 'received' where id = %L $$, pg_temp.k('shims')),
  '42501', 'Use the To buy list to change it.', 'nor change one directly');
select throws_ok(format($$ delete from public.inventory_buy_lines where id = %L $$, pg_temp.k('shims')),
  '42501', 'Use the To buy list to change it.', 'nor delete one');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- order: 'buy', a person

select pg_temp.sign_in(pg_temp.k('marcus'));
select throws_ok(format($$ select public.inventory_buy_order(%L, %L) $$, pg_temp.k('bolts'), pg_temp.k('vendor')),
  '42501', 'You can''t order parts. Ask an admin to turn it on for you.', 'a tech without buy can''t mark it ordered');
select pg_temp.sign_out();
select pg_temp.sign_in_agent(pg_temp.k('priya'));
select throws_ok(format($$ select public.inventory_buy_order(%L, %L) $$, pg_temp.k('bolts'), pg_temp.k('vendor')),
  '42501', 'A person has to do this.', 'an agent can''t mark it ordered');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ select public.inventory_buy_order(%L, %L) $$, pg_temp.k('bolts'), pg_temp.k('other_vendor')),
  '42501', 'That vendor isn''t in your business.', 'another shop''s vendor is refused');
select lives_ok(format($$ select public.inventory_buy_order(%L, %L) $$, pg_temp.k('bolts'), pg_temp.k('vendor')),
  'Priya (office, buy) marks the bolts ordered from Brant Supply');
select is((select row(status, vendor_id, ordered_by)::text from public.inventory_buy_lines where id = pg_temp.k('bolts')),
  row('ordered', pg_temp.k('vendor'), pg_temp.k('priya'))::text, 'ordered, the vendor, by Priya');
select throws_ok(format($$ select public.inventory_buy_order(%L, null) $$, pg_temp.k('other_line')),
  '42501', 'That part isn''t in this business.', 'another shop''s line is refused');
select pg_temp.sign_out();
-- Both ways: Priya with buy off is refused; Tom with buy on can.
select pg_temp.sign_in(pg_temp.k('dana'));
select public.foundation_set_person_permission(pg_temp.k('priya'), 'buy', false);
select public.foundation_set_person_permission(pg_temp.k('tom'), 'buy', true);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ select public.inventory_buy_order(%L, null) $$, pg_temp.k('shims')),
  '42501', 'You can''t order parts. Ask an admin to turn it on for you.', 'Priya with buy off: refused');
select throws_ok(format($$ select public.inventory_buy_receive(%L, %L, null) $$, pg_temp.k('bolts'), pg_temp.k('shelf')),
  '42501', 'You can''t order parts. Ask an admin to turn it on for you.', 'nor receive');
select throws_ok(format($$ select public.inventory_buy_cancel(%L) $$, pg_temp.k('shims')),
  '42501', 'You can''t order parts. Ask an admin to turn it on for you.', 'nor cancel');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('tom'));
select lives_ok(format($$ select public.inventory_buy_order(%L, null) $$, pg_temp.k('agent_line')), 'Tom with buy on can mark a line ordered');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('dana'));
select public.foundation_set_person_permission(pg_temp.k('priya'), 'buy', null);
select public.foundation_set_person_permission(pg_temp.k('tom'), 'buy', null);
select pg_temp.sign_out();

-- ---------------------------------------------------------------- receive

select pg_temp.sign_in(pg_temp.k('priya'));
select throws_ok(format($$ select public.inventory_buy_receive(%L, null, null) $$, pg_temp.k('bolts')),
  '23514', 'Choose a location.', 'a part needs a location to be received into');
-- All or nothing: a location of another shop refuses the whole receive.
select throws_ok(format($$ select public.inventory_buy_receive(%L, %L, null) $$, pg_temp.k('bolts'), pg_temp.k('other_shelf')),
  '42501', 'That part isn''t in this business.', 'another shop''s location is refused');
select is(pg_temp.status('bolts'), 'ordered', 'and nothing changed: still ordered');
select is(pg_temp.on_hand(), 0::numeric, 'no stock moved');
select throws_ok(format($$ select public.inventory_buy_receive(%L, %L, 0) $$, pg_temp.k('bolts'), pg_temp.k('shelf')),
  '23514', 'Enter more than 0.', 'none came: refused');

-- Fewer than ordered: 5 of 8 came.
select lives_ok(format($$ select public.inventory_buy_receive(%L, %L, 5) $$, pg_temp.k('bolts'), pg_temp.k('shelf')),
  '5 of the 8 bolts came');
select is((select row(status, qty, received_by, received_location_id, receive_move_id is not null)::text
           from public.inventory_buy_lines where id = pg_temp.k('bolts')),
  row('received', 5::numeric, pg_temp.k('priya'), pg_temp.k('shelf'), true)::text,
  'the line is received for 5, with the location and its receive move');
select is((select row(kind, qty, location_id, job_id)::text from public.inventory_moves
           where id = (select receive_move_id from public.inventory_buy_lines where id = pg_temp.k('bolts'))),
  row('receive', 5::numeric, pg_temp.k('shelf'), null::uuid)::text, 'the receive move: 5 into the shelf');
select is(pg_temp.held(pg_temp.k('wo')), 5::numeric, 'and 5 are held for the work order');
select is(pg_temp.on_hand(), 0::numeric, 'on hand: 5 received, 5 held (today''s arithmetic)');
insert into k select 'rest', id from public.inventory_buy_lines
  where work_order_id = pg_temp.k('wo') and item_id = pg_temp.k('bolt') and status = 'ordered';
select is((select row(qty, vendor_id, ordered_by, requested_by)::text from public.inventory_buy_lines where id = pg_temp.k('rest')),
  row(3::numeric, pg_temp.k('vendor'), pg_temp.k('priya'), pg_temp.k('marcus'))::text,
  'the other 3 stay as their own ordered line (same vendor, who asked, who ordered)');
-- The rest comes: all of it (no count given).
select lives_ok(format($$ select public.inventory_buy_receive(%L, %L, null) $$, pg_temp.k('rest'), pg_temp.k('shelf')), 'the other 3 come');
select is(pg_temp.held(pg_temp.k('wo')), 8::numeric, 'now 8 held for the work order');
select is((select count(*) from public.inventory_buy_lines where work_order_id = pg_temp.k('wo') and item_id = pg_temp.k('bolt')),
  2::bigint, 'two bolt lines, both received; no third line');

-- Steps only forward.
select throws_ok(format($$ select public.inventory_buy_receive(%L, %L, null) $$, pg_temp.k('bolts'), pg_temp.k('shelf')),
  '23514', 'This line was already received. Use Count to fix stock.', 'receiving twice is refused');
select throws_ok(format($$ select public.inventory_buy_order(%L, null) $$, pg_temp.k('bolts')),
  '23514', 'This line was already received. Use Count to fix stock.', 'a received line can''t go back to ordered');
select throws_ok(format($$ select public.inventory_buy_cancel(%L) $$, pg_temp.k('bolts')),
  '23514', 'This line was already received. Use Count to fix stock.', 'nor be cancelled');

-- Plain words: just marked received, no location, no stock.
select lives_ok(format($$ select public.inventory_buy_receive(%L, null, null) $$, pg_temp.k('agent_line')), 'a plain-words line is received');
select is((select row(status, receive_move_id)::text from public.inventory_buy_lines where id = pg_temp.k('agent_line')),
  row('received', null::uuid)::text, 'received, no stock move');

-- ---------------------------------------------------------------- cancel

select lives_ok(format($$ select public.inventory_buy_cancel(%L) $$, pg_temp.k('shims')), 'Priya cancels the shims');
select is((select row(status, cancelled_by)::text from public.inventory_buy_lines where id = pg_temp.k('shims')),
  row('cancelled', pg_temp.k('priya'))::text, 'cancelled, by Priya');
select throws_ok(format($$ select public.inventory_buy_order(%L, null) $$, pg_temp.k('shims')),
  '23514', 'This line was cancelled.', 'a cancelled line can''t be ordered');
select throws_ok(format($$ select public.inventory_buy_receive(%L, null, null) $$, pg_temp.k('shims')),
  '23514', 'This line was cancelled.', 'nor received');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the view, and each shop its own

select pg_temp.sign_in(pg_temp.k('marcus'));
select is((select row(job_id, work_order_number, part_number, what, qty, vendor_name, status)::text
           from public.inventory_buy_v1 where id = pg_temp.k('bolts')),
  row(pg_temp.k('job'), (select number from public.work_order_v1 where id = pg_temp.k('wo')), 'AB-58',
      'Anchor bolt 5/8 in (test)', 5::numeric, 'Brant Supply (test)', 'received')::text,
  'inventory_buy_v1: the work order, the part, what, how many, the vendor and the step');
select is((select what from public.inventory_buy_v1 where id = pg_temp.k('shims')), 'Shims', 'plain words show as typed');
select is((select count(*) from public.inventory_buy_v1 where id = pg_temp.k('other_line')), 0::bigint,
  'Grand River sees none of Other Shop''s lines in the view');
select is((select count(*) from public.inventory_buy_lines where client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
  'nor in the table');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.k('olive'));
select is((select array[count(*) filter (where v.id = pg_temp.k('other_line')), count(*) filter (where v.id in (select id from k where name <> 'other_line'))]
             from public.inventory_buy_v1 v),
  array[1, 0]::bigint[], 'Olive (Other Shop) sees her own line and none of the test''s Grand River lines (the seed''s lines don''t count)');
select is((select count(*) from public.inventory_buy_lines where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
  'none of Grand River''s');
-- Other Shop has Parts off: no requests.
select throws_ok(format($$ select public.inventory_buy_request(%L, null, 'Rope', 1, null, null, null) $$, pg_temp.k('other_wo')),
  '42501', 'Parts isn''t turned on for this business.', 'the add-on off: no to-buy list');
select pg_temp.sign_out();

select * from finish();
rollback;
