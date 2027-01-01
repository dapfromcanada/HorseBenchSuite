-- Isolation (modules/stations/SPEC.md "Own business only"): Other Shop's key, badge and work order
-- numbers are unknown to Grand River, and the reverse; neither business sees the other's stations,
-- keys, badges or scans, nor can change them. Seed: Dana (Grand River admin), Olive (Other Shop admin),
-- Tom (Grand River), Otto (Other Shop). Other Shop's job 1005 has work orders 2 and 3; Grand River's
-- job 1005 has work order 1 only (checked below). Everything is rolled back.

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
create function pg_temp.scan(k text, badge text, wo text, action text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.sign_out();
  execute 'set local role anon';
  r := public.stations_scan(k, badge, wo, action, now());
  execute 'reset role';
  return r;
end $$;

create temp table t (k text primary key, id uuid, txt text);
grant select, insert on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.key(k text) returns text language sql as $$ select txt from t where t.k = $1 $$;

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'stations');
select public.foundation_turn_module_on('d2000000-0000-4000-8000-000000000000', 'stations');

select ok(exists (select 1 from public.work_orders w join public.jobs j on j.id = w.job_id
                  where j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.number = 1005 and w.number = 3),
          'Other Shop has job 1005 work order 3');
select ok(not exists (select 1 from public.work_orders w join public.jobs j on j.id = w.job_id
                      where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1005 and w.number = 3),
          'Grand River has no job 1005 work order 3');

-- Each business: a station, a key, a badge (the same code in both).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
insert into t select 'gr_st', public.stations_add_station('Iso bay', null, 'scan_point'), null;
insert into t select 'gr_key', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('gr_st'), null) k;
insert into t select 'gr_badge', public.stations_set_badge('d1000000-0000-4000-8000-000000000005', 'ISO0001'), null;
insert into t select 'gr_only', public.stations_set_badge('d1000000-0000-4000-8000-000000000003', 'ISOGR03'), null;
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
insert into t select 'os_st', public.stations_add_station('Iso bay', null, 'kiosk'), null;
select ok(pg_temp.v('os_st') is not null, 'the same station name in another business is fine');
insert into t select 'os_key', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('os_st'), null) k;
insert into t select 'os_badge', public.stations_set_badge('d2000000-0000-4000-8000-000000000002', 'ISO0001'), null;
insert into t select 'os_only', public.stations_set_badge('d2000000-0000-4000-8000-000000000001', 'ISOOS02'), null;
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the scan function

select is((pg_temp.scan(pg_temp.key('gr_key'), 'ISOOS02', '1005-1', 'start'))->>'result', 'unknown_badge',
          'Grand River''s key: Other Shop''s badge is unknown');
select is((pg_temp.scan(pg_temp.key('os_key'), 'ISOGR03', '1005-1', 'start'))->>'result', 'unknown_badge',
          'Other Shop''s key: Grand River''s badge is unknown');
select is((pg_temp.scan(pg_temp.key('gr_key'), 'ISO0001', '1005-3', 'start'))->>'result', 'unknown_work_order',
          'Grand River''s key: Other Shop''s work order number is unknown');
select is((pg_temp.scan(pg_temp.key('gr_key'), 'ISO0001', '1005', 'stop'))->>'first_name', 'Tom',
          'the same badge code in Grand River is Grand River''s person (Tom)');
select is((pg_temp.scan(pg_temp.key('os_key'), 'ISO0001', '1005-3', 'stop'))->>'first_name', 'Otto',
          'and in Other Shop, Other Shop''s (Otto)');
select is((select count(*) from public.scans where key_id = pg_temp.v('gr_key') and client_id <> 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'every scan with Grand River''s key is Grand River''s');
select is((select work_order_id from public.scans where key_id = pg_temp.v('os_key') and action = 'stop'),
          (select w.id from public.work_orders w join public.jobs j on j.id = w.job_id
           where j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.number = 1005 and w.number = 3),
          'Other Shop''s scan matched Other Shop''s own work order');

-- ---------------------------------------------------------------- reading and changing

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from public.stations where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Olive sees none of Grand River''s stations');
select is((select count(*) from public.station_keys where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'nor its keys');
select is((select count(*) from public.badges where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'nor its badges');
select is((select count(*) from public.stations_work_order_scans_v1 where client_id = 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'nor its scans (work order view)');
select is((select count(*) from public.stations_scans_v1 where client_id = 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'nor its scans (all scans)');
select is((select count(*) from public.stations_live_v1 where client_id = 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'nor its live board');
select ok((select count(*) from public.stations_scans_v1) > 0, 'but sees her own scans');
select throws_ok(format('select public.stations_archive_station(%L)', pg_temp.v('gr_st')), 'P0002',
                 'There is no such station.', 'Olive can''t archive Grand River''s station');
select throws_ok(format('select * from public.stations_make_key(%L, null)', pg_temp.v('gr_st')), 'P0002',
                 'There is no such station.', 'nor make it a key');
select throws_ok(format('select public.stations_revoke_key(%L)', pg_temp.v('gr_key')), 'P0002',
                 'There is no such key.', 'nor revoke its key');
select throws_ok(format('select public.stations_archive_badge(%L)', pg_temp.v('gr_badge')), 'P0002',
                 'There is no such badge.', 'nor archive its badge');
select throws_ok($$select public.stations_set_badge('d1000000-0000-4000-8000-000000000005', 'ISO7777')$$, 'P0002',
                 'There is no such person.', 'nor give its people badges');
select pg_temp.sign_out();

select is((select revoked_at from public.station_keys where id = pg_temp.v('gr_key')), null, 'Grand River''s key is still live');
select is((select archived_at from public.stations where id = pg_temp.v('gr_st')), null, 'its station is not archived');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select count(*) from public.stations_scans_v1 where client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Dana sees no Other Shop scans');
select is((select count(*) from public.badges where client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'nor Other Shop badges');
select pg_temp.sign_out();

select * from finish();
rollback;
