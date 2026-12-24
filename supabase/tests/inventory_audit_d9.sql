-- Audit D9 (2026-12-24): blocks that could be slipped.
--   Parts used on a cancelled work order, or on a work order or job whose job is cancelled, are
--   refused, as putting parts on them already is. A done work order still takes "Record used".
--   Receiving a to-buy line for an archived part is refused, as Receive already is.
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
create function pg_temp.moves(n text) returns bigint language sql as $$
  select count(*) from public.inventory_moves where item_id = pg_temp.k(n)
$$;
grant execute on function pg_temp.moves(text) to public;

insert into k values ('priya', 'd1000000-0000-4000-8000-000000000002');

-- ---------------------------------------------------------------- setup
-- Priya (office): a shelf with 10 pins, a job with an open, a done and a cancelled work order, and a
-- second job that is cancelled; a to-buy line for a part she then archives.
select pg_temp.sign_in(pg_temp.k('priya'));
with x as (insert into public.inventory_locations (name) values ('D9 shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents)
  values ('D9-PIN', 'Pin (D9 test)', 'each', 100, 200) returning id) insert into k select 'pin', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents)
  values ('D9-OLD', 'Old part (D9 test)', 'each', 100, 200) returning id) insert into k select 'old', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('pin'), 'receive', 10, pg_temp.k('shelf'));
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'D9 job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'D9 cancelled job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job_x', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'D9 open') returning id) insert into k select 'wo', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'D9 done') returning id) insert into k select 'wo_done', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'D9 cancelled') returning id) insert into k select 'wo_cancelled', id from x;
insert into k select 'wo_x', w.id from public.work_orders w where w.job_id = pg_temp.k('job_x') order by w.number limit 1;
with x as (select public.inventory_buy_request(pg_temp.k('wo'), pg_temp.k('old'), null, 2, null, null, null) as id)
  insert into k select 'line', id from x;
update public.inventory_items set archived = true where id = pg_temp.k('old');
select pg_temp.sign_out();

-- Our side: the statuses.
update public.work_orders set status = 'done' where id = pg_temp.k('wo_done');
update public.work_orders set status = 'cancelled' where id = pg_temp.k('wo_cancelled');
update public.jobs set status = 'cancelled' where id = pg_temp.k('job_x');

select isnt(pg_temp.k('wo_x'), null, 'the cancelled job has a work order');

-- ---------------------------------------------------------------- parts used on cancelled work
select pg_temp.sign_in(pg_temp.k('priya'));

select throws_ok(format($$ select public.inventory_use_work_order(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1, 'location_id', %L::uuid))) $$,
                        pg_temp.k('wo_cancelled'), pg_temp.k('pin'), pg_temp.k('shelf')),
  '23514', 'This work order is cancelled. Parts can''t be added now.',
  'D9: parts used on a cancelled work order are refused');
select throws_ok(format($$ select public.inventory_use_work_order(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1, 'location_id', %L::uuid))) $$,
                        pg_temp.k('wo_x'), pg_temp.k('pin'), pg_temp.k('shelf')),
  '23514', 'This job is cancelled. Parts can''t be added now.',
  'D9: parts used on a work order of a cancelled job are refused');
select throws_ok(format($$ select public.inventory_use(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1, 'location_id', %L::uuid))) $$,
                        pg_temp.k('job_x'), pg_temp.k('pin'), pg_temp.k('shelf')),
  '23514', 'This job is cancelled. Parts can''t be added now.',
  'D9: parts used on a cancelled job are refused');
select is(pg_temp.moves('pin'), 1::bigint, 'D9: no stock moves from the refused uses (only the receive)');

-- Still allowed: an open work order, and a done one (Record used after the work is done).
select lives_ok(format($$ select public.inventory_use_work_order(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1, 'location_id', %L::uuid))) $$,
                       pg_temp.k('wo'), pg_temp.k('pin'), pg_temp.k('shelf')),
  'parts used on an open work order still save');
select lives_ok(format($$ select public.inventory_use_work_order(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1, 'location_id', %L::uuid))) $$,
                       pg_temp.k('wo_done'), pg_temp.k('pin'), pg_temp.k('shelf')),
  'parts used on a done work order still save');
select lives_ok(format($$ select public.inventory_use(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1, 'location_id', %L::uuid))) $$,
                       pg_temp.k('job'), pg_temp.k('pin'), pg_temp.k('shelf')),
  'parts used on an open job still save');
select is(pg_temp.moves('pin'), 7::bigint, 'the three saved uses made an allocate and a use each');

-- ---------------------------------------------------------------- to-buy: an archived part
select throws_ok(format($$ select public.inventory_buy_receive(%L, %L, null) $$, pg_temp.k('line'), pg_temp.k('shelf')),
  '23514', 'D9-OLD is archived. Bring it back first.',
  'D9: receiving a to-buy line for an archived part is refused');
select is(pg_temp.moves('old'), 0::bigint, 'D9: no stock moves for the archived part');
select pg_temp.sign_out();
select is((select status from public.inventory_buy_lines where id = pg_temp.k('line')), 'requested', 'D9: the line is still requested');

-- Brought back, it can be received.
select pg_temp.sign_in(pg_temp.k('priya'));
update public.inventory_items set archived = false where id = pg_temp.k('old');
select lives_ok(format($$ select public.inventory_buy_receive(%L, %L, null) $$, pg_temp.k('line'), pg_temp.k('shelf')),
  'brought back, the part is received from the to-buy list');
select pg_temp.sign_out();
select is(pg_temp.moves('old'), 2::bigint, 'received: a receive and a hold');

select * from finish();
rollback;