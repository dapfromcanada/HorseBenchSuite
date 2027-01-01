-- Made part's location (overseer 2026-12-31, from shell's known-answer step 18): with no
-- to_location_id, inventory_production_finish puts the made part in the business's first active
-- location by name (then id), the same rule inventory already uses for a job's parts and for an
-- import's opening stock (inventory_job_location). Before, it took the oldest by created_at, id:
-- the seed makes Shop and Truck 2 in one transaction, so their created_at ties and the made part
-- landed at random. Everything is rolled back.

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
grant execute on function pg_temp.k(text) to public;

-- Stands in for manufacturing's mfg_finish_order (a security definer function of ours).
create function pg_temp.finish(order_id uuid, order_no integer, made_qty numeric)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.inventory_production_finish(order_id, order_no,
    jsonb_build_array(jsonb_build_object('item_id', pg_temp.k('part'), 'qty', 1)), pg_temp.k('made'), made_qty, null);
end $$;
grant execute on function pg_temp.finish(uuid, integer, numeric) to public;
create function pg_temp.made_at(loc text) returns numeric language sql as $$
  select coalesce(sum(case when kind = 'make_in' then qty else 0 end), 0) from public.inventory_moves
  where item_id = pg_temp.k('made') and location_id = pg_temp.k(loc)
$$;
grant execute on function pg_temp.made_at(text) to public;

-- ---------------------------------------------------------------- setup (our side)
insert into k select 'shop', id from public.inventory_locations
  where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Shop';
insert into k select 'truck', id from public.inventory_locations
  where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Truck 2';
insert into public.inventory_items (client_id, part_number, name) values
  ('d1000000-0000-4000-8000-000000000000', 'X8-P', 'Used part'),
  ('d1000000-0000-4000-8000-000000000000', 'X8-M', 'Made part');
insert into k select 'part', id from public.inventory_items where part_number = 'X8-P';
insert into k select 'made', id from public.inventory_items where part_number = 'X8-M';
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id)
  values ('d1000000-0000-4000-8000-000000000000', pg_temp.k('part'), 'receive', 10, pg_temp.k('shop'));

select is((select count(*) from public.inventory_locations
           where client_id = 'd1000000-0000-4000-8000-000000000000' and not archived), 2::bigint,
          'the seed: Grand River has two active locations, Shop and Truck 2');

-- ---------------------------------------------------------------- the seed: Shop
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select lives_ok($$select pg_temp.finish('f6400000-0000-4000-8000-000000000001', 6101, 2)$$, 'order 6101 finished, no location named');
select pg_temp.sign_out();
select is(pg_temp.made_at('shop'), 2::numeric, 'the seed: the made part goes to Shop (first by name)');
select is(pg_temp.made_at('truck'), 0::numeric, 'the seed: nothing made goes to Truck 2');

-- ---------------------------------------------------------------- a tie on created_at
-- Alpha and Beta are older than the seed's locations and share one created_at; Beta's id is the
-- smaller, so the old rule (created_at, id) picked Beta. By name it's Alpha, every time.
insert into public.inventory_locations (id, client_id, name, created_at) values
  ('f6400000-0000-4000-8000-0000000000ff', 'd1000000-0000-4000-8000-000000000000', 'Alpha', '2000-01-01 00:00:00+00'),
  ('f6400000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000000', 'Beta',  '2000-01-01 00:00:00+00');
insert into k values ('alpha', 'f6400000-0000-4000-8000-0000000000ff'), ('beta', 'f6400000-0000-4000-8000-000000000000');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select pg_temp.finish('f6400000-0000-4000-8000-000000000002', 6102, 3)$$, 'order 6102 finished, no location named');
select pg_temp.sign_out();
select is(pg_temp.made_at('alpha'), 3::numeric, 'a created_at tie: the made part goes to Alpha (first by name)');
select is(pg_temp.made_at('beta'), 0::numeric, 'a created_at tie: nothing goes to Beta (smaller id, same created_at)');
-- The same pick as a job's parts with no location yet (inventory's one rule for a default).
select is(public.inventory_job_location('d1000000-0000-4000-8000-000000000000', null, null), pg_temp.k('alpha'),
          'the same location a job''s part gets by default');

-- Names compared without case, and an archived location is skipped.
update public.inventory_locations set name = 'alpha yard' where id = pg_temp.k('alpha');
update public.inventory_locations set name = 'ALPHA' where id = pg_temp.k('beta');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select pg_temp.finish('f6400000-0000-4000-8000-000000000003', 6103, 1)$$, 'order 6103 finished');
select pg_temp.sign_out();
select is(pg_temp.made_at('beta'), 1::numeric, 'case is ignored: "ALPHA" comes before "alpha yard"');
update public.inventory_locations set archived = true where id = pg_temp.k('beta');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select pg_temp.finish('f6400000-0000-4000-8000-000000000004', 6104, 4)$$, 'order 6104 finished');
select pg_temp.sign_out();
select is(pg_temp.made_at('alpha'), 7::numeric, 'an archived location is skipped: "alpha yard" gets it');

select * from finish();
rollback;