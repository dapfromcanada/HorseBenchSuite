-- Audit D3 (Derek 2026-12-24, DECISIONS: "All changes AI makes need to be OK'd by us"): every
-- change to inventory needs a person. A token with the agent mark gets "A person has to do this."
-- (42501) for Receive, Count, allocate, return and use (per job and per work order), Move stock,
-- and any change to a part or a location (add, edit, archive, a saved import). Still open to an
-- agent on purpose: a to-buy request (a proposal) and the import preview (saves nothing).
-- The same changes by the same person without the mark still work. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in_claims(claims jsonb) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', claims::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.person() returns void language sql as $$
  select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated"}')
$$;
create function pg_temp.agent() returns void language sql as $$
  select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "hbs_agent": true}')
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
create function pg_temp.moves() returns bigint language sql as $$
  select count(*) from public.inventory_moves where item_id = pg_temp.k('pin')
$$;
grant execute on function pg_temp.moves() to public;
create temp table file (rows jsonb);
grant select on file to public;
insert into file values ($j$[
  {"line": 2, "part_number": "D3-IMP", "name": "Agent import, no price", "unit": "each", "cost": "", "price": "",
   "on_hand": "", "location": ""}
]$j$);

-- ---------------------------------------------------------------- setup, as Priya (a person)
select pg_temp.person();
with x as (insert into public.inventory_locations (name) values ('D3 shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_locations (name) values ('D3 van') returning id) insert into k select 'van', id from x;
with x as (insert into public.inventory_items (part_number, name, unit) values ('D3-PIN', 'Pin (D3 test)', 'each') returning id)
  insert into k select 'pin', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('pin'), 'receive', 20, pg_temp.k('shelf'));
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'D3 job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'D3 work order') returning id) insert into k select 'wo', id from x;
-- Something to give back, on the job and on the work order.
select public.inventory_allocate(pg_temp.k('job'), pg_temp.k('pin'), 2, pg_temp.k('shelf'));
select public.inventory_allocate_work_order(pg_temp.k('wo'), pg_temp.k('pin'), 2, pg_temp.k('shelf'));
select pg_temp.sign_out();
select is(pg_temp.moves(), 3::bigint, 'setup: a receive and two holds');

-- ---------------------------------------------------------------- Priya with the agent mark
select pg_temp.agent();

-- Stock.
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L) $$, pg_temp.k('pin'), pg_temp.k('shelf')),
  '42501', 'A person has to do this.', 'D3 agent: Receive is refused');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 5, %L, 'shelf count') $$, pg_temp.k('pin'), pg_temp.k('shelf')),
  '42501', 'A person has to do this.', 'D3 agent: Count is refused');
select throws_ok(format($$ select public.inventory_allocate(%L, %L, 1, %L) $$, pg_temp.k('job'), pg_temp.k('pin'), pg_temp.k('shelf')),
  '42501', 'A person has to do this.', 'D3 agent: putting parts on a job is refused');
select throws_ok(format($$ select public.inventory_return(%L, %L, 1) $$, pg_temp.k('job'), pg_temp.k('pin')),
  '42501', 'A person has to do this.', 'D3 agent: taking parts back from a job is refused');
select throws_ok(format($$ select public.inventory_use(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1))) $$, pg_temp.k('job'), pg_temp.k('pin')),
  '42501', 'A person has to do this.', 'D3 agent: Record used on a job is refused');
select throws_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, %L) $$, pg_temp.k('wo'), pg_temp.k('pin'), pg_temp.k('shelf')),
  '42501', 'A person has to do this.', 'D3 agent: putting parts on a work order is refused');
select throws_ok(format($$ select public.inventory_return_work_order(%L, %L, 1) $$, pg_temp.k('wo'), pg_temp.k('pin')),
  '42501', 'A person has to do this.', 'D3 agent: taking parts back from a work order is refused');
select throws_ok(format($$ select public.inventory_use_work_order(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1))) $$, pg_temp.k('wo'), pg_temp.k('pin')),
  '42501', 'A person has to do this.', 'D3 agent: Record used on a work order is refused');
select throws_ok(format($$ select public.inventory_move_stock(%L, %L, %L, 1) $$, pg_temp.k('pin'), pg_temp.k('shelf'), pg_temp.k('van')),
  '42501', 'A person has to do this.', 'D3 agent: Move stock is refused');

-- Parts and locations.
select throws_ok($$ insert into public.inventory_locations (name) values ('D3 agent shelf') $$,
  '42501', 'A person has to do this.', 'D3 agent: adding a location is refused');
select throws_ok(format($$ update public.inventory_locations set name = 'D3 shelf (renamed)' where id = %L $$, pg_temp.k('shelf')),
  '42501', 'A person has to do this.', 'D3 agent: renaming a location is refused');
select throws_ok(format($$ update public.inventory_locations set archived = true where id = %L $$, pg_temp.k('van')),
  '42501', 'A person has to do this.', 'D3 agent: archiving a location is refused');
select throws_ok($$ insert into public.inventory_items (part_number, name, unit) values ('D3-AGT', 'Agent part', 'each') $$,
  '42501', 'A person has to do this.', 'D3 agent: adding a part with no price is refused');
select throws_ok(format($$ update public.inventory_items set name = 'Pin, renamed' where id = %L $$, pg_temp.k('pin')),
  '42501', 'A person has to do this.', 'D3 agent: renaming a part is refused');
select throws_ok(format($$ update public.inventory_items set archived = true where id = %L $$, pg_temp.k('pin')),
  '42501', 'A person has to do this.', 'D3 agent: archiving a part is refused');
select throws_ok($$ select * from public.inventory_import((select rows from file), true) $$,
  '42501', 'A person has to do this.', 'D3 agent: a saved import with no prices is refused');

-- Still open to an agent on purpose.
select lives_ok($$ select * from public.inventory_import((select rows from file), false) $$,
  'D3 agent: the import preview (saves nothing) still works');
select lives_ok(format($$ select public.inventory_buy_request(%L, null, 'Cotter pins (agent)', 1, null, null, null) $$, pg_temp.k('wo')),
  'D3 agent: a to-buy request (a proposal) still works');
select pg_temp.sign_out();

-- The app_metadata mark too.
select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "app_metadata": {"hbs_agent": true}}');
select throws_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L) $$, pg_temp.k('pin'), pg_temp.k('shelf')),
  '42501', 'A person has to do this.', 'D3 agent (app_metadata mark): Receive is refused');
select pg_temp.sign_out();

select is(pg_temp.moves(), 3::bigint, 'D3: the agent made no stock moves');
select is((select count(*) from public.inventory_locations where name in ('D3 agent shelf', 'D3 shelf (renamed)') or (id = pg_temp.k('van') and archived)),
  0::bigint, 'D3: the agent changed no location');
select is((select count(*) from public.inventory_items where part_number in ('D3-AGT', 'D3-IMP') or (id = pg_temp.k('pin') and (archived or name <> 'Pin (D3 test)'))),
  0::bigint, 'D3: the agent changed no part');

-- ---------------------------------------------------------------- the same changes by the person
select pg_temp.person();
select lives_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L) $$, pg_temp.k('pin'), pg_temp.k('shelf')), 'person: Receive works');
select lives_ok(format($$ insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', 5, %L, 'shelf count') $$, pg_temp.k('pin'), pg_temp.k('shelf')), 'person: Count works');
select lives_ok(format($$ select public.inventory_allocate(%L, %L, 1, %L) $$, pg_temp.k('job'), pg_temp.k('pin'), pg_temp.k('shelf')), 'person: putting parts on a job works');
select lives_ok(format($$ select public.inventory_return(%L, %L, 1) $$, pg_temp.k('job'), pg_temp.k('pin')), 'person: taking parts back from a job works');
select lives_ok(format($$ select public.inventory_use(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1))) $$, pg_temp.k('job'), pg_temp.k('pin')), 'person: Record used on a job works');
select lives_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, %L) $$, pg_temp.k('wo'), pg_temp.k('pin'), pg_temp.k('shelf')), 'person: putting parts on a work order works');
select lives_ok(format($$ select public.inventory_return_work_order(%L, %L, 1) $$, pg_temp.k('wo'), pg_temp.k('pin')), 'person: taking parts back from a work order works');
select lives_ok(format($$ select public.inventory_use_work_order(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1))) $$, pg_temp.k('wo'), pg_temp.k('pin')), 'person: Record used on a work order works');
select lives_ok(format($$ select public.inventory_move_stock(%L, %L, %L, 1) $$, pg_temp.k('pin'), pg_temp.k('shelf'), pg_temp.k('van')), 'person: Move stock works');
select lives_ok($$ insert into public.inventory_locations (name) values ('D3 person shelf') $$, 'person: adding a location works');
select lives_ok(format($$ update public.inventory_locations set archived = true where id = %L $$, pg_temp.k('van')), 'person: archiving a location works');
select lives_ok($$ insert into public.inventory_items (part_number, name, unit) values ('D3-PPL', 'Person part', 'each') $$, 'person: adding a part works');
select lives_ok(format($$ update public.inventory_items set archived = true where id = %L $$, pg_temp.k('pin')), 'person: archiving a part works');
select lives_ok(format($$ update public.inventory_items set archived = false where id = %L $$, pg_temp.k('pin')), 'person: bringing a part back works');
select lives_ok($$ select * from public.inventory_import((select rows from file), true) $$, 'person: a saved import works');
select pg_temp.sign_out();

select * from finish();
rollback;