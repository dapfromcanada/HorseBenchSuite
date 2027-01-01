-- Views and the client wall (outside audit C11).
--
-- isolation.sql sweeps every table. A view is different: one that runs as its owner
-- (security_invoker off) skips the tables' row rules, so it must filter by business itself.
--   1. Every view in public is security_invoker, or is on the short "filters itself" list below.
--      A new view that is neither fails here.
--   2. Each listed view shows a Grand River person and an Other Shop person only their own
--      business's rows. Other Shop gets real inventory rows inside the test, so its side isn't
--      trivially empty.
-- Uses the seed (Priya office and Tom tech of Grand River; Olive admin and Otto tech of Other Shop).
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- the "filters itself" list
-- Each runs as its owner on purpose (inventory hides cost and price columns the caller may not
-- read; audit C1, security_barrier) and filters on foundation_current_client_id() itself.
-- foundation_person_name_v1 runs as its owner so a tech can read names in their own shop (slice 5.9).
create temp table filters_itself (view_name text primary key, id_column text, owner_table text);
insert into filters_itself values
  ('foundation_person_name_v1', 'user_id', 'users'),
  ('inventory_item_v1',      'id',      'inventory_items'),
  ('inventory_job_parts_v1', 'move_id', 'inventory_moves'),
  ('inventory_move_v1',      'id',      'inventory_moves');
-- stations' reads run as their owner to hide a person's missing certification from people who may not
-- see it; all three filter by business in stations_scans_v1 (slice 6.2, overseer approved 2026-12-31).
-- The lines apply once the module's tables exist.
insert into filters_itself
select v.* from (values
  ('stations_scans_v1',            'scan_id',   'scans'),
  ('stations_work_order_scans_v1', 'scan_id',   'scans'),
  ('stations_live_v1',             'person_id', 'users')) v
where to_regclass('public.stations') is not null;
-- manufacturing's order steps view runs as its owner for the same reason, and filters by business
-- itself (Phase 6 audit E1; overseer 2027-01-01).
insert into filters_itself
select 'mfg_order_steps_v1', 'id', 'mfg_order_steps' where to_regclass('public.mfg_order_steps_v1') is not null;

-- ---------------------------------------------------------------- 1. the sweep

select is_empty(
  $$select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind in ('v', 'm')
      and not coalesce(array_to_string(c.reloptions, ',') ~* '(^|,)security_invoker=(true|on|1|yes)(,|$)', false)
      and c.relname::text not in (select view_name from filters_itself)$$,
  'every public view runs as the caller (security_invoker), or is on the "filters itself" list');

select results_eq(
  $$select f.view_name from filters_itself f
    join pg_class c on c.relname = f.view_name and c.relkind = 'v'
    join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
    order by 1$$,
  $$select v from unnest(array['foundation_person_name_v1', 'inventory_item_v1', 'inventory_job_parts_v1', 'inventory_move_v1']
      || case when to_regclass('public.stations') is null then '{}'::text[]
              else array['stations_live_v1', 'stations_scans_v1', 'stations_work_order_scans_v1'] end
      || case when to_regclass('public.mfg_order_steps_v1') is null then '{}'::text[]
              else array['mfg_order_steps_v1'] end) v order by 1$$,
  'every view on the "filters itself" list exists');

select cmp_ok((select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
               where n.nspname = 'public' and c.relkind in ('v', 'm')), '>=', 20::bigint,
              'the sweep sees the public views (at least 20)');

-- ---------------------------------------------------------------- Other Shop gets inventory rows

insert into public.inventory_locations (id, client_id, name) values
  ('c1100000-0000-4000-8000-0000000000a1', 'd2000000-0000-4000-8000-000000000000', 'C11 Other Shop van');
insert into public.inventory_items (id, client_id, part_number, name, unit, cost_cents, price_cents, currency, reorder_level) values
  ('c1100000-0000-4000-8000-0000000000b1', 'd2000000-0000-4000-8000-000000000000', 'C11-OS-1', 'C11 Other Shop part', 'each', 100, 200, 'CAD', 0);
insert into public.inventory_moves (id, client_id, item_id, kind, qty, location_id, job_id) values
  ('c1100000-0000-4000-8000-0000000000c1', 'd2000000-0000-4000-8000-000000000000',
   'c1100000-0000-4000-8000-0000000000b1', 'receive', 5, 'c1100000-0000-4000-8000-0000000000a1', null),
  ('c1100000-0000-4000-8000-0000000000c2', 'd2000000-0000-4000-8000-000000000000',
   'c1100000-0000-4000-8000-0000000000b1', 'allocate', 1, 'c1100000-0000-4000-8000-0000000000a1',
   (select id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' order by id limit 1));

select ok((select count(*) from public.inventory_moves where client_id = 'd1000000-0000-4000-8000-000000000000'
           and job_id is not null) > 0
          and (select count(*) from public.inventory_moves where client_id = 'd2000000-0000-4000-8000-000000000000'
               and job_id is not null) > 0,
          'both businesses have inventory rows, job parts included');

-- Both businesses get a station, a key and a started scan for each of their people (stations module only).
-- Stations is turned on for both first: with it off, its views show nothing (Phase 6 audit E6).
do $$
declare
  shop uuid;
  st uuid;
  k uuid;
begin
  if to_regclass('public.stations') is null then
    return;
  end if;
  foreach shop in array array['d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000']::uuid[] loop
    perform public.foundation_turn_module_on(shop, 'stations');
    execute 'insert into public.stations (client_id, name, kind) values ($1, ''C11 bay'', ''kiosk'') returning id' into st using shop;
    execute 'insert into public.station_keys (client_id, station_id, key_hash) values ($1, $2, $3) returning id'
      into k using shop, st, md5(shop::text) || md5(st::text);
    execute 'insert into public.scans (client_id, station_id, key_id, badge_code, person_id, work_order_id, action, scanned_at, result)
             select $1, $2, $3, ''C11'', u.id, (select w.id from public.work_orders w where w.client_id = $1 order by w.id limit 1),
                    ''start'', now(), ''ok''
             from public.users u where u.client_id = $1' using shop, st, k;
  end loop;
end $$;

-- Both businesses get a production order with one step, Manufacturing on (manufacturing module only).
do $$
declare
  shop uuid;
  part uuid;
  prod uuid;
  step uuid;
  ord  uuid;
begin
  if to_regclass('public.mfg_order_steps_v1') is null then
    return;
  end if;
  foreach shop in array array['d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000']::uuid[] loop
    perform public.foundation_turn_module_on(shop, 'inventory');
    perform public.foundation_turn_module_on(shop, 'manufacturing');
    insert into public.inventory_items (client_id, part_number, name, unit, cost_cents, price_cents, currency, reorder_level)
    values (shop, 'C11-MFG', 'C11 made part', 'each', 100, 200, 'CAD', 0) returning id into part;
    execute 'insert into public.mfg_products (client_id, part_id) values ($1, $2) returning id' into prod using shop, part;
    execute 'insert into public.mfg_routing_steps (client_id, product_id, name) values ($1, $2, ''C11 step'') returning id'
      into step using shop, prod;
    execute 'insert into public.mfg_orders (client_id, number, product_id, qty) values ($1, 99001, $2, 1) returning id'
      into ord using shop, prod;
    execute 'insert into public.mfg_order_steps (client_id, order_id, step_id) values ($1, $2, $3)' using shop, ord, step;
  end loop;
end $$;

-- ---------------------------------------------------------------- 2. each listed view, each person

-- The ids one person sees in one view, read as that person.
create function pg_temp.seen(uid uuid, view_name text, id_column text) returns uuid[] language plpgsql as $$
declare ids uuid[];
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  execute format('select coalesce(array_agg(%I), ''{}'') from public.%I', id_column, view_name) into ids;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return ids;
end $$;

-- "own N, other 0": how many seen rows belong to the person's business, and how many don't
-- (read as postgres from the view's own table).
create function pg_temp.summary(uid uuid, view_name text, id_column text, owner_table text) returns text
language plpgsql as $$
declare mine uuid; own bigint; other bigint;
begin
  select client_id into mine from public.users where id = uid;
  execute format('select count(*) filter (where t.client_id = $1), count(*) filter (where t.client_id <> $1)
                  from unnest($2) as s(id) join public.%I t on t.id = s.id', owner_table)
    into own, other using mine, pg_temp.seen(uid, view_name, id_column);
  return case when own > 0 then 'own some' else 'own none' end || ', other ' || other;
end $$;

create temp table people (who text, uid uuid);
insert into people values
  ('Priya (Grand River office)', 'd1000000-0000-4000-8000-000000000002'),
  ('Tom (Grand River tech)',     'd1000000-0000-4000-8000-000000000005'),
  ('Olive (Other Shop admin)',   'd2000000-0000-4000-8000-000000000001'),
  ('Otto (Other Shop tech)',     'd2000000-0000-4000-8000-000000000002');

select is(pg_temp.summary(p.uid, f.view_name, f.id_column, f.owner_table), 'own some, other 0',
          format('%s: %s shows only their own business''s rows, and some of them', p.who, f.view_name))
from filters_itself f cross join people p
order by f.view_name, p.who;

select * from finish();
rollback;
