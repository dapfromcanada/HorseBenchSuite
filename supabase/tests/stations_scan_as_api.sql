-- stations_scan called exactly as a device calls it through the API (modules/stations/SPEC.md
-- "The scan"). PostgREST runs an anonymous request as role anon with request.jwt.claims
-- {"role":"anon"}; the other stations tests set the role only. Found by the simulator
-- (firmware/sim/test_sim.py): through the API, the scan was refused with "Sign in to your business
-- first." (the shop's date) and "This record belongs to another business." (the scans row).
-- Uses the seed: an open Grand River work order that needs a certification, and Jordan, who holds
-- none. Everything is rolled back.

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
-- As PostgREST does for a request with only the anon key.
create function pg_temp.as_api_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'stations');
create temp table t (k text primary key, txt text);
grant select, insert on t to public;

-- An open Grand River work order that needs a certification: its "<job>-<wo>" code.
insert into t
select 'wo', j.number || '-' || w.number
from public.work_orders w
join public.jobs j on j.id = w.job_id
where j.client_id = 'd1000000-0000-4000-8000-000000000000' and w.status in ('open', 'scheduled')
  and exists (select 1 from public.work_order_certifications c where c.work_order_id = w.id)
order by j.number, w.number
limit 1;
select isnt((select txt from t where k = 'wo'), null, 'the seed has an open Grand River work order that needs a certification');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
insert into t select 'st', public.stations_add_station('API test bay', null, 'scan_point')::text;
insert into t select 'key', k.device_key from public.stations_make_key((select txt::uuid from t where k = 'st'), 'api') k;
select public.stations_set_badge('d1000000-0000-4000-8000-000000000008', 'API0008');
select pg_temp.sign_out();

select pg_temp.as_api_anon();
insert into t select 'start', public.stations_scan((select txt from t where k = 'key'), 'API0008',
                                                   (select txt from t where k = 'wo'), 'start', now())::text;
insert into t select 'stop', public.stations_scan((select txt from t where k = 'key'), 'API0008',
                                                  (select txt from t where k = 'wo'), 'stop', now())::text;
insert into t select 'nobody', public.stations_scan((select txt from t where k = 'key'), 'NOSUCH01',
                                                    (select txt from t where k = 'wo'), 'start', now())::text;
select pg_temp.sign_out();

-- foundation_write_for_device names the business only after every check (overseer's condition,
-- foundation mail 2026-12-31). The 31st scan in a minute, and a revoked key, must leave the
-- setting empty and add no row. On a station of their own, so the checks above are unchanged: a key
-- with 30 scans in the minute, then its 31st; and a second key, revoked.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
insert into t select 'st2', public.stations_add_station('API limit bay', null, 'scan_point')::text;
insert into t select 'key3', k.device_key from public.stations_make_key((select txt::uuid from t where k = 'st2'), 'api limit') k;
insert into t select 'key2id', k.key_id::text || ' ' || k.device_key
from public.stations_make_key((select txt::uuid from t where k = 'st2'), 'api revoked') k;
select pg_temp.sign_out();

select pg_temp.as_api_anon();
do $$
begin
  for i in 1..30 loop
    perform public.stations_scan((select txt from t where k = 'key3'), 'NOSUCH01', null, 'start', now());
  end loop;
end $$;
select pg_temp.sign_out();
-- Counted as the database, not anon: anon reads no rows (row rules).
insert into t select 'count30', count(*)::text from public.scans s where s.station_id = (select txt::uuid from t where k = 'st2');
select pg_temp.as_api_anon();
insert into t select 'over', public.stations_scan((select txt from t where k = 'key3'), 'API0008',
                                                  (select txt from t where k = 'wo'), 'start', now())::text;
insert into t select 'over_setting', coalesce(current_setting('foundation.device_write', true), '');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.stations_revoke_key(split_part((select txt from t where k = 'key2id'), ' ', 1)::uuid);
select pg_temp.sign_out();

select pg_temp.as_api_anon();
insert into t select 'revoked', public.stations_scan(split_part((select txt from t where k = 'key2id'), ' ', 2), 'API0008',
                                                     (select txt from t where k = 'wo'), 'start', now())::text;
insert into t select 'revoked_setting', coalesce(current_setting('foundation.device_write', true), '');
select pg_temp.sign_out();

select is((select txt from t where k = 'count30'), '30', '30 scans recorded in the minute');
select is((select txt::jsonb ->> 'result' from t where k = 'over'), 'too_many', 'the 31st scan in a minute is refused');
select is((select txt from t where k = 'over_setting'), '', 'the refused 31st scan names no business');
select is((select txt::jsonb ->> 'result' from t where k = 'revoked'), 'bad_key', 'a revoked key is refused');
select is((select txt from t where k = 'revoked_setting'), '', 'the revoked key names no business');
select is((select count(*) from public.scans s where s.station_id = (select txt::uuid from t where k = 'st2')), 30::bigint,
          'neither refused scan added a row');
select is((select refused_count from public.station_keys x
           where x.id = split_part((select txt from t where k = 'key2id'), ' ', 1)::uuid), 1,
          'the revoked key''s refusal is counted for the office');

select is((select txt::jsonb ->> 'result' from t where k = 'start'), 'ok', 'through the API: Jordan starts');
select ok((select txt::jsonb -> 'warnings' ->> 0 from t where k = 'start') like 'Jordan isn''t certified for %',
          'through the API: the missing certification is warned (the shop''s date worked)');
select is((select txt::jsonb ->> 'result' from t where k = 'stop'), 'ok', 'through the API: Jordan stops');
select is((select txt::jsonb ->> 'result' from t where k = 'nobody'), 'unknown_badge', 'through the API: an unknown badge is recorded');
select is((select count(*) from public.scans s where s.station_id = (select txt::uuid from t where k = 'st')), 3::bigint,
          'three scans recorded, in Grand River');
select is((select count(distinct s.client_id) from public.scans s where s.station_id = (select txt::uuid from t where k = 'st')
           and s.client_id = 'd1000000-0000-4000-8000-000000000000'), 1::bigint, 'all three are Grand River''s');

select * from finish();
rollback;
