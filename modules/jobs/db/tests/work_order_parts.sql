-- Phase 5 slice 5.3: parts per work order, through jobs' check-out and check-in and inventory's
-- real per-work-order functions (inventory 1388719: inventory_packet_work_order_parts,
-- inventory_apply_work_order_checkin). The packet carries only that work order's parts; check-in
-- uses and returns only that work order's; parts can't be put on a work order while it's out
-- (jobs_work_order_out_message); work order 1 the old way still gets only work order 1's parts.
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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

create temp table k (name text primary key, id uuid);
grant select, insert on k to public;
create temp table vals (name text primary key, v jsonb);
grant select, insert on vals to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
create function pg_temp.v(n text) returns jsonb language sql as $$ select v from vals where name = n $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.tom() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
-- What's allocated to a work order now (allocate minus use and return, needs-review left out).
create function pg_temp.held(wo uuid) returns numeric language sql as $$
  select coalesce(sum(case m.kind when 'allocate' then m.qty else -m.qty end), 0)
  from public.inventory_moves m
  where m.work_order_id = wo and m.kind in ('allocate', 'use', 'return') and not m.needs_review $$;

-- ---------------------------------------------------------------- setup (Priya, office)

select pg_temp.sign_in(pg_temp.priya());
select is(public.foundation_module_is_on('inventory'), true, 'setup: Parts is on for Grand River');
with x as (insert into public.inventory_locations (name) values ('WOP shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, price_cents)
  values ('WOP-SK', 'Skate (jobs test)', 'each', 4000) returning id) insert into k select 'part', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('part'), 'receive', 20, pg_temp.k('shelf'));
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Lathe move (jobs parts test)' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
select public.scheduling_assign(pg_temp.k('job'), pg_temp.tom(), pg_temp.shop_today(), null, null);
insert into k select 'wo1', w.id from public.work_orders w where w.job_id = pg_temp.k('job') and w.number = 1;
insert into k select 'wo2', public.jobs_save_work_order(null, pg_temp.k('job'), 'Rig and move', pg_temp.shop_today(), null, null, null, null);
select public.scheduling_set_supervisor(pg_temp.k('wo2'), pg_temp.aaron());
select public.inventory_allocate_work_order(pg_temp.k('wo2'), pg_temp.k('part'), 2, pg_temp.k('shelf'));
select public.inventory_allocate_work_order(pg_temp.k('wo1'), pg_temp.k('part'), 1, pg_temp.k('shelf'));
select pg_temp.sign_out();

select is(array[pg_temp.held(pg_temp.k('wo1')), pg_temp.held(pg_temp.k('wo2'))], array[1, 2]::numeric[],
          'setup: 1 skate on work order 1, 2 on work order 2');

-- ---------------------------------------------------------------- the packet: that work order's parts

select pg_temp.sign_in(pg_temp.aaron());
insert into vals select 'p2', public.jobs_check_out_work_order(pg_temp.k('wo2'), 'tablet-A');
select pg_temp.sign_out();
select is((select jsonb_agg(jsonb_build_object('part', a->>'part_number', 'qty', (a->>'qty')::numeric))
           from jsonb_array_elements(pg_temp.v('p2')->'parts'->'allocated') a),
          '[{"part": "WOP-SK", "qty": 2}]'::jsonb, 'packet: work order 2 carries its own 2 skates only');
select ok(jsonb_array_length(pg_temp.v('p2')->'parts'->'list') > 0, 'packet: and the parts list to search');

select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format('select public.inventory_allocate_work_order(%L, %L, 1, %L)', pg_temp.k('wo2'), pg_temp.k('part'), pg_temp.k('shelf')),
                 '23514', 'This work order is out on Aaron Little''s tablet. Recall it first.',
                 'out means frozen: no parts on work order 2 while it''s out');
select lives_ok(format('select public.inventory_allocate_work_order(%L, %L, 1, %L)', pg_temp.k('wo1'), pg_temp.k('part'), pg_temp.k('shelf')),
                'work order 1 (not out) still takes parts');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.tom());
insert into vals select 'p1', public.jobs_check_out(pg_temp.k('job'), 'tablet-T');
select pg_temp.sign_out();
select is((select jsonb_agg(jsonb_build_object('part', a->>'part_number', 'qty', (a->>'qty')::numeric))
           from jsonb_array_elements(pg_temp.v('p1')->'parts'->'allocated') a
           where a->>'part_number' = 'WOP-SK'),
          '[{"part": "WOP-SK", "qty": 2}]'::jsonb, 'packet: work order 1 the old way carries work order 1''s 2 skates, not work order 2''s');

-- ---------------------------------------------------------------- check-in: that work order's parts

select pg_temp.sign_in(pg_temp.aaron());
select is(public.jobs_check_in(jsonb_build_object(
            'id', 'c5300000-0000-4000-8000-0000000000a2', 'checkout_id', pg_temp.v('p2')->>'checkout_id',
            'client_id', 'd1000000-0000-4000-8000-000000000000', 'user_id', pg_temp.aaron(), 'done_on', pg_temp.shop_today(),
            'time_entries', jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'minutes', 120)),
            'notes', '[]'::jsonb, 'photos', '[]'::jsonb,
            'parts_used', jsonb_build_array(jsonb_build_object('id', 'c5300000-0000-4000-8000-0000000000b1',
                                                               'item_id', pg_temp.k('part'), 'qty', 1))))->>'outcome',
          'applied', 'check-in: work order 2 with 1 skate used, applied');
select pg_temp.sign_out();
select is((select array_agg(m.kind || ' ' || m.qty::int order by m.kind) from public.inventory_moves m
           where m.work_order_id = pg_temp.k('wo2') and m.kind in ('use', 'return')),
          array['return 1', 'use 1'], 'check-in: on work order 2, 1 used and 1 back on the shelf');
select is(array[pg_temp.held(pg_temp.k('wo1')), pg_temp.held(pg_temp.k('wo2'))], array[2, 0]::numeric[],
          'check-in: work order 1''s skates are untouched');
select is((select status from public.work_orders where id = pg_temp.k('wo2')), 'done', 'check-in: work order 2 is done');

select * from finish();
rollback;
