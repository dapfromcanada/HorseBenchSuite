-- The Parts views that run as their owner keep other businesses' rows away from the caller's own
-- functions too (outside audit 2026-12-12, C1). Without security_barrier the planner may run a
-- cheap filter function of the caller's before the view's own business filter, and hand it rows
-- of another business. Here Olive (Other Shop admin) filters each view with a function that writes
-- down every row it is shown; none of Grand River's rows may reach it.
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

-- The leaky filter: very cheap (so the planner likes to run it first), writes down what it sees.
create temp table leaked (place text, id uuid);
grant insert, select on leaked to public;
create function pg_temp.peek(place text, id uuid) returns boolean
language plpgsql volatile cost 0.0000001 as $$
begin
  insert into leaked values (place, id);
  return true;
end $$;
grant execute on function pg_temp.peek(text, uuid) to public;

-- Grand River has a part, stock and a part used on a job, so every view has its rows.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office at Grand River
with x as (insert into public.inventory_locations (name) values ('Barrier shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents)
  values ('BAR-1', 'Barrier part (test)', 'each', 1000, 2000) returning id) insert into k select 'part', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('part'), 'receive', 5, pg_temp.k('shelf'));
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Barrier test job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
select public.inventory_allocate(pg_temp.k('job'), pg_temp.k('part'), 2, pg_temp.k('shelf'));
select pg_temp.sign_out();

select ok((select count(*) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job')) > 0,
          'Grand River has a part on a job (our side sees it)');

-- ---------------------------------------------------------------- the views are barriers

select ok(coalesce((select 'security_barrier=true' = any (c.reloptions) from pg_class c
                    where c.oid = format('public.%I', v)::regclass), false),
          v || ' is a security barrier')
from unnest(array['inventory_item_v1', 'inventory_job_parts_v1', 'inventory_move_v1']) v;

-- ---------------------------------------------------------------- Olive's filter sees only her own

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, admin at Other Shop
select count(*) from public.inventory_item_v1 where pg_temp.peek('item', id);
select count(*) from public.inventory_job_parts_v1 where pg_temp.peek('job_part', move_id);
select count(*) from public.inventory_move_v1 where pg_temp.peek('move', id);
select pg_temp.sign_out();

select is((select count(*) from leaked l join public.inventory_items i on i.id = l.id
           where l.place = 'item' and i.client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'inventory_item_v1: Olive''s function is shown no other business''s part');
select is((select count(*) from leaked l join public.inventory_moves m on m.id = l.id
           where l.place = 'job_part' and m.client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'inventory_job_parts_v1: Olive''s function is shown no other business''s move');
select is((select count(*) from leaked l join public.inventory_moves m on m.id = l.id
           where l.place = 'move' and m.client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'inventory_move_v1: Olive''s function is shown no other business''s move');

select * from finish();
rollback;
