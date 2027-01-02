-- Phase 6 outside audit fixes (overseer's note 2027-01-01; docs/DECISIONS.md 2027-01-01):
--   E2  the board and the scan lists follow the office's clock (received_at); a device clock off by
--       more than 5 minutes is accepted with a warning the office sees, never blocked.
--   E6  with Stations off, its stations, keys, badges and scans can't be read.
--   E11 badges keep who set and who changed them; stations and badges get foundation's audit trail;
--       no key hash reaches the log.
-- Uses the seed: Grand River's Dana (admin), Sofia (tech, badge GR0004). Everything is rolled back.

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
create function pg_temp.gr() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000000'::uuid $$;
create function pg_temp.dana() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.sofia() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000004'::uuid $$;
create function pg_temp.marcus() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;

-- A scan, as a device: not signed in (anon), with only its key.
create function pg_temp.scan(k text, badge text, wo text, action text, at timestamptz default now())
returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.sign_out();
  execute 'set local role anon';
  r := public.stations_scan(k, badge, wo, action, at);
  execute 'reset role';
  return r;
end $$;

create temp table t (k text primary key, id uuid, txt text);
grant select, insert, update on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.txt(k text) returns text language sql as $$ select txt from t where t.k = $1 $$;

select public.foundation_turn_module_on(pg_temp.gr(), 'stations');

-- An open work order of Grand River's, and Sofia's seeded badge (or one set here if the seed has none).
insert into t select 'wo', w.id, j.number || '-' || w.number from public.work_orders w join public.jobs j on j.id = w.job_id
  where w.client_id = pg_temp.gr() and w.status not in ('done', 'cancelled') order by j.number, w.number limit 1;
select isnt(pg_temp.v('wo'), null, 'the seed has an open work order');

-- ================================================================ E11: who set a badge, who changed it

insert into t select 'audit0', null, (select count(*) from public.audit_log)::text;
select pg_temp.sign_in(pg_temp.dana());
insert into t select 'st', public.stations_add_station('Audit bench', null, 'kiosk');
insert into t select 'key', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('st'), 'Audit tablet') k;
insert into t select 'b1', public.stations_set_badge(pg_temp.sofia(), 'AUD0004');
insert into t select 'b2', public.stations_set_badge(pg_temp.sofia(), 'AUD1004');
select pg_temp.sign_out();

select is((select created_by from public.badges where id = pg_temp.v('b2')), pg_temp.dana(), 'a badge keeps who set it');
select is((select updated_by from public.badges where id = pg_temp.v('b1')), pg_temp.dana(),
          'the badge it replaced keeps who changed it');
select pg_temp.sign_in(pg_temp.dana());
select public.stations_archive_badge(pg_temp.v('b2'));
select pg_temp.sign_out();
select is((select updated_by from public.badges where id = pg_temp.v('b2')), pg_temp.dana(), 'archiving a badge keeps who did it');
select ok(exists (select 1 from public.audit_log where table_name = 'badges' and row_id = pg_temp.v('b2')::text
                  and actor_user_id = pg_temp.dana() and action = 'insert'), 'the audit trail has the badge being set, by Dana');
select ok(exists (select 1 from public.audit_log where table_name = 'badges' and row_id = pg_temp.v('b2')::text
                  and action = 'update'), 'and its archiving');
select ok(exists (select 1 from public.audit_log where table_name = 'stations' and row_id = pg_temp.v('st')::text
                  and actor_user_id = pg_temp.dana()), 'the audit trail has the station being added');
select is((select created_by from public.station_keys where id = pg_temp.v('key')), pg_temp.dana(), 'a key keeps who made it');
select is((select count(*) from public.audit_log where changes::text like '%' || (select key_hash from public.station_keys where id = pg_temp.v('key')) || '%'),
          0::bigint, 'no key hash reaches the audit log');


-- Sofia's live badge for the scans below.
select pg_temp.sign_in(pg_temp.dana());
insert into t select 'b3', public.stations_set_badge(pg_temp.sofia(), 'AUD2004');
select pg_temp.sign_out();


select is((pg_temp.scan(pg_temp.txt('key'), 'AUD2004', pg_temp.txt('wo'), 'start'))->>'result', 'ok',
          'Sofia starts at the kiosk: ok');


-- ================================================================ E2: the office's clock decides the order

select pg_temp.sign_in(pg_temp.dana());
select is((select count(*) from public.stations_live_v1 where person_id = pg_temp.sofia() and work_order_id = pg_temp.v('wo')),
          1::bigint, 'the board shows Sofia');
select pg_temp.sign_out();

-- A stop from a device whose clock is 23 hours ahead: accepted, with a clock warning.
select is(pg_temp.scan(pg_temp.txt('key'), 'AUD2004', pg_temp.txt('wo'), 'stop', now() + interval '23 hours'),
          jsonb_build_object('result', 'ok', 'message', 'Stopped: Sofia on Job ' || pg_temp.txt('wo') || '.',
                             'first_name', 'Sofia', 'warnings', jsonb_build_array('This station''s clock is off by 23 hours.')),
          'a stop dated 23 hours ahead: ok, with the clock warning');
select pg_temp.sign_in(pg_temp.dana());
select is((select count(*) from public.stations_live_v1 where person_id = pg_temp.sofia() and work_order_id = pg_temp.v('wo')),
          0::bigint, 'the stop takes her off the board');
select pg_temp.sign_out();

-- She starts again with the right time: she is back on the board at once.
select is((pg_temp.scan(pg_temp.txt('key'), 'AUD2004', pg_temp.txt('wo'), 'start'))->>'result', 'ok', 'Sofia starts again: ok');
select pg_temp.sign_in(pg_temp.dana());
select is((select count(*) from public.stations_live_v1 where person_id = pg_temp.sofia() and work_order_id = pg_temp.v('wo')),
          1::bigint, 'the board shows Sofia again (the office''s clock decides, not the device''s)');
select is((select action from public.stations_work_order_scans_v1 where work_order_id = pg_temp.v('wo') limit 1), 'start',
          'the work order''s scans list the last one received first');
select is((select warnings from public.stations_scans_v1 where person_id = pg_temp.sofia() and action = 'stop'
           and station_id = pg_temp.v('st')),
          array['This station''s clock is off by 23 hours.'], 'the office sees the clock warning on the stop');
select pg_temp.sign_out();

-- Small differences give no warning; more than 5 minutes does, in minutes under an hour.
select is((pg_temp.scan(pg_temp.txt('key'), 'AUD2004', pg_temp.txt('wo'), 'stop', now() - interval '4 minutes'))->'warnings',
          '[]'::jsonb, 'a clock 4 minutes behind: no warning');
select is((pg_temp.scan(pg_temp.txt('key'), 'AUD2004', pg_temp.txt('wo'), 'stop', now() - interval '20 minutes'))->'warnings',
          jsonb_build_array('This station''s clock is off by 20 minutes.'), 'a clock 20 minutes behind: warned in minutes');
select is((pg_temp.scan(pg_temp.txt('key'), 'AUD2004', pg_temp.txt('wo'), 'stop', now() + interval '1 hour'))->'warnings',
          jsonb_build_array('This station''s clock is off by 1 hour.'), 'one hour: "1 hour"');
select is((pg_temp.scan(pg_temp.txt('key'), 'AUD2004', pg_temp.txt('wo'), 'stop', now() + interval '30 hours'))->'warnings',
          jsonb_build_array('Device clock wrong; the office''s time was used.'), 'over 24 hours: the office''s time is used, as before');

-- ================================================================ E6: Stations off hides its data

select public.foundation_turn_module_off(pg_temp.gr(), 'stations');
select pg_temp.sign_in(pg_temp.dana());
select is((select count(*) from public.stations), 0::bigint, 'Stations off: Dana reads no stations');
select is((select count(*) from public.station_keys), 0::bigint, 'no station keys');
select is((select count(*) from public.badges), 0::bigint, 'no badges');
select is((select count(*) from public.scans), 0::bigint, 'no scans');
select is((select count(*) from public.stations_scans_v1), 0::bigint, 'nothing in the scans view');
select is((select count(*) from public.stations_work_order_scans_v1), 0::bigint, 'nothing in the work order scans view');
select is((select count(*) from public.stations_live_v1), 0::bigint, 'nothing on the live board');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.sofia());
select is((select count(*) from public.scans), 0::bigint, 'Sofia doesn''t read her own scans either');
select is((select count(*) from public.badges), 0::bigint, 'or her badge');
select pg_temp.sign_out();

select public.foundation_turn_module_on(pg_temp.gr(), 'stations');
select pg_temp.sign_in(pg_temp.dana());
select ok((select count(*) from public.stations) > 0, 'Stations on again: Dana reads the stations');
select ok((select count(*) from public.stations_scans_v1) > 0, 'and the scans');
select ok((select count(*) from public.badges) > 0, 'and the badges');
select pg_temp.sign_out();

select * from finish();
rollback;
