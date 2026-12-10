-- Prices hidden from techs (modules/inventory/SPEC.md "Part prices and techs", Derek 2026-12-10).
-- Switch off: Tom (tech) gets no price or cost from every table, view and function; Priya (office)
-- gets both. Switch on: Tom gets price, never cost. Office can't change the switch; admin can.
-- Other Shop's switch is its own. Everything is rolled back.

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

-- What a person can see of the numbers in the views. Each is a count of rows that carry a number
-- (not null): 0 means nothing reached them.
create function pg_temp.seen() returns table (place text, prices bigint, costs bigint) language sql as $$
  select 'inventory_item_v1', count(price_cents), count(cost_cents) from public.inventory_item_v1
  union all select 'inventory_job_parts_v1', count(price_cents), 0 from public.inventory_job_parts_v1
  union all select 'inventory_move_v1', count(price_cents), 0 from public.inventory_move_v1
$$;
grant execute on function pg_temp.seen() to public;
-- The tables themselves: how many of the three number columns the caller may select (0 = none).
create function pg_temp.table_columns() returns bigint language sql as $$
  select count(*) filter (where has_column_privilege(t, c, 'SELECT'))
  from (values ('public.inventory_items', 'price_cents'), ('public.inventory_items', 'cost_cents'),
               ('public.inventory_moves', 'price_cents')) x (t, c)
$$;
grant execute on function pg_temp.table_columns() to public;

-- Priya sets up a part with a price and a cost, and uses one on a job, so a move carries a price.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (insert into public.inventory_locations (name) values ('Price shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents)
  values ('PRC-1', 'Priced part (test)', 'each', 3100, 6450) returning id) insert into k select 'part', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('part'), 'receive', 5, pg_temp.k('shelf'));
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Price test job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
select public.inventory_allocate(pg_temp.k('job'), pg_temp.k('part'), 2, pg_temp.k('shelf'));
select public.inventory_use(pg_temp.k('job'), jsonb_build_array(jsonb_build_object('item_id', pg_temp.k('part'), 'qty', 1)));

-- ---------------------------------------------------------------- switch off (no row): the start

select is(public.inventory_techs_see_prices(), false, 'the switch starts off (no row)');
select ok((select bool_and(prices > 0) from pg_temp.seen()), 'Priya (office) gets prices everywhere');
select ok((select bool_and(costs > 0) from pg_temp.seen() where place = 'inventory_item_v1'), 'Priya gets costs');
select is(pg_temp.table_columns(), 0::bigint, 'nobody signed in selects the numbers from the tables, office included');

select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');   -- Tom, tech
select results_eq('select place, prices, costs from pg_temp.seen() order by place',
  $$values ('inventory_item_v1', 0::bigint, 0::bigint), ('inventory_job_parts_v1', 0, 0), ('inventory_move_v1', 0, 0)$$,
  'switch off: Tom gets no price and no cost from any view');
select throws_ok('select price_cents from public.inventory_items', '42501', null, 'Tom can''t select a price from inventory_items');
select throws_ok('select cost_cents from public.inventory_items', '42501', null, 'nor a cost');
select throws_ok('select price_cents from public.inventory_moves', '42501', null, 'nor a price from inventory_moves');
select throws_ok('select * from public.inventory_items', '42501', null, 'nor all columns');
select ok((select count(*) from public.inventory_items where part_number = 'PRC-1') = 1,
          'the rows themselves are still his to read (number, name, stock moves)');
-- The audit log keeps old and new prices; it's foundation's, closed to techs in foundation 829533a.
select is((select count(*) from public.audit_log where table_name in ('inventory_items', 'inventory_moves')),
          0::bigint, 'nor the audit log''s part rows (old and new prices)');
select throws_ok(format('update public.inventory_items set price_cents = 1 where id = %L', pg_temp.k('part')),
                 '42501', 'Only the office can change stock.', 'Tom changing a price is refused');
select ok((select count(*) from public.inventory_item_v1 where part_number = 'PRC-1') > 0, 'but he sees the part in the list');
select ok((select count(*) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job') and kind = 'use') = 1,
          'and the part used on the job');
select ok((select count(*) from public.inventory_move_v1 where item_id = pg_temp.k('part')) >= 3, 'and its history');
select ok(not public.inventory_caller_sees_prices(), 'inventory_caller_sees_prices(): false for Tom');
select ok(not public.inventory_caller_sees_cost(), 'inventory_caller_sees_cost(): false for Tom');
select throws_ok($$select public.inventory_packet_parts(null)$$, '42501', null, 'Tom can''t run inventory_packet_parts');
select throws_ok($$select * from public.inventory_import('[{"part_number":"X","name":"Y"}]', false)$$, '42501',
  'Only the office can change stock.', 'nor the import');
select throws_ok($$select public.inventory_set_techs_see_prices(true)$$, '42501', 'Only an admin can change this.',
  'a tech can''t change the switch');

-- ---------------------------------------------------------------- who may change it

select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office
select throws_ok($$select public.inventory_set_techs_see_prices(true)$$, '42501', 'Only an admin can change this.',
  'the office can''t change the switch');
select throws_ok($$insert into public.inventory_settings (techs_see_prices) values (true)$$, '42501',
  'Only an admin can change this.', 'not directly either');

select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');   -- Dana, admin
select is(public.inventory_set_techs_see_prices(true), true, 'the admin turns it on');
select is(public.inventory_set_techs_see_prices(true), true, 'again: still one row');
select is((select count(*) from public.inventory_settings), 1::bigint, 'one row for the business');
select throws_ok($$delete from public.inventory_settings$$, '42501', 'Only an admin can change this.',
  'nobody deletes the row');
select ok(exists (select 1 from public.audit_log where table_name = 'inventory_settings'), 'the change is in the audit log');

-- ---------------------------------------------------------------- switch on

select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');   -- Tom
select is(public.inventory_techs_see_prices(), true, 'Tom can tell the switch is on');
select results_eq(
  $$select place, prices > 0, costs from pg_temp.seen() where place like '%v1' order by place$$,
  $$values ('inventory_item_v1', true, 0::bigint), ('inventory_job_parts_v1', true, 0), ('inventory_move_v1', true, 0)$$,
  'switch on: Tom gets prices in the views, never cost');
select is((select price_cents from public.inventory_item_v1 where part_number = 'PRC-1' limit 1), 6450,
          'the right price');
select is(pg_temp.table_columns(), 0::bigint, 'the tables'' number columns stay closed to him');

-- ---------------------------------------------------------------- Other Shop's switch is its own

select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');   -- Otto, tech at Other Shop
select is(public.inventory_techs_see_prices(), false, 'Other Shop''s switch is still off');
-- The seed may give Other Shop its own row; Grand River's row (now on) must never show.
select is((select count(*) from public.inventory_settings
           where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'Otto sees no other business''s switch');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, admin at Other Shop
-- The seed gives Other Shop its row (Parts is off there, so the setup function refuses);
-- her admin rights let her change that row directly.
select lives_ok($$update public.inventory_settings set techs_see_prices = false$$, 'Olive sets her own (off)');
select is((select array_agg(techs_see_prices) from public.inventory_settings), array[false],
          'she sees only her own row');

-- ---------------------------------------------------------------- off again

select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.inventory_set_techs_see_prices(false), false, 'the admin turns it off');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select sum(prices + costs) from pg_temp.seen()), 0::numeric, 'off again: Tom gets nothing');

select * from finish();
rollback;
