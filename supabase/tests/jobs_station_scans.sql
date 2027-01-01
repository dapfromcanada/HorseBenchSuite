-- Stations' scans on jobs' Work order page (overseer's task 2027-01-01): the page reads
-- stations_work_order_scans_v1 (stations owns it; docs/DEPENDENCIES.md) for one work order,
-- through stations' WorkOrderScans piece, as the Scans tab while the Stations add-on is on.
-- The seed's scan (Tom at Bay 2, start, ok, on job 1001 work order 1) shows on its work order
-- for the office; Tom sees his own; another tech sees none of it; Other Shop sees none of Grand
-- River's. Everything is rolled back.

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

-- Grand River: Dana admin, Marcus and Tom techs. Other Shop: Olive owner.
create function pg_temp.dana() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

-- Job 1001's work order 1 (the seed's scan is on it) and work order 2 if it has one.
create temp table t_wo as
  select w.number, w.id from public.work_orders w join public.jobs j on j.id = w.job_id
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1001;
grant select on t_wo to public;
create function pg_temp.wo(n integer) returns uuid language sql as $$ select id from t_wo where number = n $$;

select isnt(pg_temp.wo(1), null, 'seed: job 1001 has a work order 1');
select is((select count(*) from public.scans where work_order_id = pg_temp.wo(1)), 1::bigint,
          'seed: one scan on job 1001 work order 1');

-- ---------------------------------------------------------------- the office sees it on its work order
select pg_temp.sign_in(pg_temp.dana());
select results_eq(format($$select station_name, person_name, work_order_code, action, result
                           from public.stations_work_order_scans_v1 where work_order_id = %L$$, pg_temp.wo(1)),
                  $$values ('Bay 2'::text, 'Tom Kowalczyk'::text, '1001-1'::text, 'start'::text, 'ok'::text)$$,
                  'Dana: the seeded scan on its work order (station, person, code, action, result)');
select ok((select scanned_at is not null and scanned_at <= now() from public.stations_work_order_scans_v1
           where work_order_id = pg_temp.wo(1)), 'Dana: with its time');
select is((select count(*) from public.stations_work_order_scans_v1
           where work_order_id = pg_temp.wo(1) and client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Dana: only Grand River''s rows');
select is((select count(*) from public.stations_work_order_scans_v1 where work_order_id is distinct from pg_temp.wo(1)
           and work_order_id in (select id from t_wo)), 0::bigint,
          'Dana: no scans on job 1001''s other work orders');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- techs: their own only
select pg_temp.sign_in(pg_temp.tom());
select is((select count(*) from public.stations_work_order_scans_v1 where work_order_id = pg_temp.wo(1)), 1::bigint,
          'Tom: sees his own scan');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is((select count(*) from public.stations_work_order_scans_v1 where work_order_id = pg_temp.wo(1)), 0::bigint,
          'Marcus: none of Tom''s scans');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the wall: Other Shop
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.stations_work_order_scans_v1 where work_order_id = pg_temp.wo(1)), 0::bigint,
          'Olive: none of Grand River''s scans on its work order');
select is((select count(*) from public.stations_work_order_scans_v1
           where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'Olive: no row from another business');
select is((select count(*) from public.stations_scans_v1
           where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'Olive: nor in the scans view it is built on');
select pg_temp.sign_out();

select * from finish();
rollback;
