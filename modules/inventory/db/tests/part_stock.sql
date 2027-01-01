-- Stock for one business's parts (audit Phase 6 E3, manufacturing's request 2027-01-01).
--   inventory_part_stock(client_id, item_ids) -> table (item_id, on_hand)
-- Each asked part's on hand summed over all its locations, with the same arithmetic as
-- inventory_on_hand (not needs_review, location set), reading only that business's moves. One
-- row per distinct part asked; a part with no moves, or of another business, gives 0. For other
-- modules' security definer functions only (manufacturing's mfg_check_rows): inside those the
-- caller is postgres, so inventory_item_v1 reads every shop's moves. Everything is rolled back.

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
grant select on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;

-- Stands in for manufacturing's mfg_check_rows: a security definer function of ours.
-- (plpgsql, so this file still runs and fails test by test while the function is missing.)
create function pg_temp.stock(client uuid, ids uuid[]) returns table (item_id uuid, on_hand numeric)
language plpgsql security definer set search_path = '' as $$
begin
  return query execute 'select s.item_id, s.on_hand from public.inventory_part_stock($1, $2) s' using client, ids;
exception when undefined_function then
  return;
end $$;
grant execute on function pg_temp.stock(uuid, uuid[]) to public;
create function pg_temp.have(client uuid, part text) returns numeric language sql as $$
  select s.on_hand from pg_temp.stock(client, array[pg_temp.k(part)]) s
$$;

-- ---------------------------------------------------------------- the function and who may call it
select has_function('public', 'inventory_part_stock', array['uuid', 'uuid[]'], 'inventory_part_stock(client_id, item_ids) exists');
select ok((select prosecdef from pg_proc where oid = to_regprocedure('public.inventory_part_stock(uuid, uuid[])')),
          'it is security definer');
select ok(not has_function_privilege(r, to_regprocedure('public.inventory_part_stock(uuid, uuid[])'), 'execute'),
          format('%s can''t execute it', r))
  from unnest(array['anon', 'authenticated', 'service_role']) r;
select ok(to_regprocedure('public.inventory_part_stock(uuid, uuid[])') is not null
          and not exists (select 1 from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
                      where p.oid = to_regprocedure('public.inventory_part_stock(uuid, uuid[])') and a.grantee = 0),
          'public can''t execute it');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select throws_ok($$select * from public.inventory_part_stock('d1000000-0000-4000-8000-000000000000', '{}')$$,
                 '42501', null, 'the app can''t call it directly');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- setup (our side)
insert into k select 'belt', id from public.inventory_items
  where client_id = 'd1000000-0000-4000-8000-000000000000' and part_number = 'BELT-5V1000';
insert into k select 'shop', id from public.inventory_locations
  where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Shop';
insert into k select 'truck', id from public.inventory_locations
  where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Truck 2';
insert into public.inventory_items (client_id, part_number, name) values
  ('d1000000-0000-4000-8000-000000000000', 'X9-A', 'Counted part'),
  ('d1000000-0000-4000-8000-000000000000', 'X9-NONE', 'No moves yet');
insert into k select 'a', id from public.inventory_items where part_number = 'X9-A';
insert into k select 'none', id from public.inventory_items where part_number = 'X9-NONE';
insert into public.inventory_locations (client_id, name) values ('d2000000-0000-4000-8000-000000000000', 'X9 other shelf');
insert into public.inventory_items (client_id, part_number, name) values ('d2000000-0000-4000-8000-000000000000', 'X9-OS', 'Other part');
insert into k select 'os', id from public.inventory_items where part_number = 'X9-OS';
insert into k select 'osloc', id from public.inventory_locations where name = 'X9 other shelf';
-- X9-A: 5 in at Shop, 4 in at Truck 2, 2 out to production, 1 allocated, 3 moved Shop to Truck 2.
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id) values
  ('d1000000-0000-4000-8000-000000000000', pg_temp.k('a'), 'receive', 5, pg_temp.k('shop')),
  ('d1000000-0000-4000-8000-000000000000', pg_temp.k('a'), 'receive', 4, pg_temp.k('truck'));
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, production_order_id, production_order_no)
  values ('d1000000-0000-4000-8000-000000000000', pg_temp.k('a'), 'make_out', 2, pg_temp.k('shop'),
          'f9000000-0000-4000-8000-000000000001', 9001);
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id)
  select 'd1000000-0000-4000-8000-000000000000', pg_temp.k('a'), 'allocate', 1, pg_temp.k('truck'), j.id
  from public.jobs j where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.status in ('open', 'scheduled')
  order by j.number limit 1;
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id) values
  ('d2000000-0000-4000-8000-000000000000', pg_temp.k('os'), 'receive', 8, pg_temp.k('osloc'));

-- ---------------------------------------------------------------- the numbers
select is(pg_temp.have('d1000000-0000-4000-8000-000000000000', 'a'), 6::numeric,
          'X9-A: 5 + 4 received, 2 used to make, 1 allocated = 6 over both locations');
select is(pg_temp.have('d1000000-0000-4000-8000-000000000000', 'belt'),
          (select sum(public.inventory_on_hand('d1000000-0000-4000-8000-000000000000', pg_temp.k('belt'), l.id))
           from public.inventory_locations l where l.client_id = 'd1000000-0000-4000-8000-000000000000'),
          'BELT-5V1000: the same as inventory_on_hand summed over the locations');
select is(pg_temp.have('d1000000-0000-4000-8000-000000000000', 'none'), 0::numeric, 'a part with no moves gives 0');
select results_eq(
  $$select item_id, on_hand from pg_temp.stock('d1000000-0000-4000-8000-000000000000',
      array[pg_temp.k('a'), pg_temp.k('none'), pg_temp.k('a'), null]) order by on_hand desc$$,
  $$values (pg_temp.k('a'), 6::numeric), (pg_temp.k('none'), 0::numeric)$$,
  'one row per distinct part asked; a null id is skipped');
select is((select count(*) from pg_temp.stock('d1000000-0000-4000-8000-000000000000', '{}')), 0::bigint,
          'no parts asked: no rows');

-- ---------------------------------------------------------------- isolation
select is(pg_temp.have('d2000000-0000-4000-8000-000000000000', 'a'), 0::numeric,
          'Grand River''s X9-A asked as Other Shop: 0');
select is(pg_temp.have('d2000000-0000-4000-8000-000000000000', 'belt'), 0::numeric,
          'Grand River''s BELT-5V1000 asked as Other Shop: 0');
select is(pg_temp.have('d1000000-0000-4000-8000-000000000000', 'os'), 0::numeric,
          'Other Shop''s part asked as Grand River: 0');
select is(pg_temp.have('d2000000-0000-4000-8000-000000000000', 'os'), 8::numeric,
          'Other Shop''s part asked as Other Shop: 8');
select is((select count(*) from pg_temp.stock(null, array[pg_temp.k('a')]) where on_hand <> 0), 0::bigint,
          'no business: nothing counted');

select * from finish();
rollback;