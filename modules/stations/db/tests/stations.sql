-- Stations, slice 6.2 (modules/stations/SPEC.md "Rules to enforce"): every rule, its result and its
-- words. Uses the seed: Grand River's Dana (admin), Priya (office), Marcus, Sofia and Tom (techs), its
-- "Hydraulic pump rebuild" job type (Hydraulics repair, Lockout/tagout) and its done and cancelled
-- work orders. Turns Stations on here (as our side). Uses its own station names so the seed's
-- stations ("Front bench", "Bay 2") don't matter. Everything is rolled back.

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
create function pg_temp.p(who text) returns uuid language sql immutable as $$
  select case who
    when 'dana'   then 'd1000000-0000-4000-8000-000000000001'
    when 'priya'  then 'd1000000-0000-4000-8000-000000000002'
    when 'marcus' then 'd1000000-0000-4000-8000-000000000003'
    when 'sofia'  then 'd1000000-0000-4000-8000-000000000004'
    when 'tom'    then 'd1000000-0000-4000-8000-000000000005'
    when 'jordan' then 'd1000000-0000-4000-8000-000000000008'
  end::uuid $$;
create function pg_temp.gr() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000000'::uuid $$;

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
create function pg_temp.key(k text) returns text language sql as $$ select txt from t where t.k = $1 $$;
create function pg_temp.rows() returns bigint language sql as $$ select count(*) from public.scans $$;

-- ================================================================ Module on

-- The seed may turn Stations on for Grand River; this check needs it off, so turn it off here
-- (rolled back with everything else).
select public.foundation_turn_module_off(pg_temp.gr(), 'stations');
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.stations_add_station('Test bay A', 'Back wall', 'scan_point')$$,
                 '42501', 'Stations isn''t turned on for your business.', 'Stations off: Dana can''t add a station');
select pg_temp.sign_out();
select public.foundation_turn_module_on(pg_temp.gr(), 'stations');

-- ================================================================ Who manages

select pg_temp.sign_in(pg_temp.p('marcus'));
select throws_ok($$select public.stations_add_station('Test bay A', 'Back wall', 'scan_point')$$,
                 '42501', 'You can''t manage stations. Ask an admin to turn it on for you.', 'a tech can''t add a station');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('priya'));
insert into t select 'office', public.stations_add_station('Test office bench', null, 'kiosk');
select isnt(pg_temp.v('office'), null, 'office (switch on by default) adds a station');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('dana'));
insert into t select 'a', public.stations_add_station('  Test bay A ', 'Back wall', 'scan_point');
select is((select name from public.stations where id = pg_temp.v('a')), 'Test bay A', 'Dana adds a station; the name is trimmed');
select is((select client_id from public.stations where id = pg_temp.v('a')), pg_temp.gr(), 'its business is filled in');
select throws_ok($$select public.stations_add_station('test bay a', null, 'scan_point')$$,
                 '23505', 'There''s already a station called test bay a.', 'a name is unique per business (any case)');
select throws_ok($$select public.stations_add_station('', null, 'scan_point')$$,
                 '23514', 'A station''s name is 1 to 60 characters.', 'a name is needed');
select throws_ok(format('select public.stations_add_station(%L, null, %L)', repeat('x', 61), 'scan_point'),
                 '23514', 'A station''s name is 1 to 60 characters.', 'a name is 60 characters at most');
select throws_ok(format('select public.stations_add_station(%L, %L, %L)', 'Test bay Z', repeat('x', 61), 'scan_point'),
                 '23514', 'A station''s place is 60 characters at most.', 'a place is 60 characters at most');
select throws_ok($$select public.stations_add_station('Test bay Z', null, 'robot')$$,
                 '23514', 'A station is a scan point or a kiosk.', 'kind is scan_point or kiosk');

-- Writes go through the functions only.
select throws_ok($$insert into public.stations (name, kind) values ('Test sneaky', 'kiosk')$$,
                 '42501', null, 'no one adds a station row directly');
select throws_ok(format('update public.stations set name = %L where id = %L', 'Renamed', pg_temp.v('a')),
                 '42501', null, 'no one changes a station row directly');

-- ================================================================ Key shown once, stored as a hash

insert into t select 'ka', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('a'), 'Bay A scanner') k;
select matches(pg_temp.key('ka'), '^hbs_st_[0-9a-f]{40}$', 'a new key: hbs_st_ and 40 hex digits');
select pg_temp.sign_out();
select is((select key_hash from public.station_keys where id = pg_temp.v('ka')),
          encode(extensions.digest(pg_temp.key('ka'), 'sha256'), 'hex'), 'only its sha-256 hash is stored');
select is((select count(*) from public.station_keys k where k.key_hash = pg_temp.key('ka')), 0::bigint,
          'the key itself is stored nowhere in station_keys');
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select key_hash from public.station_keys$$, '42501', null,
                 'a signed-in person can''t read key hashes');
select is((select label from public.station_keys where id = pg_temp.v('ka')), 'Bay A scanner',
          'but sees the key''s label and dates (no hash)');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('marcus'));
select throws_ok(format('select * from public.stations_make_key(%L, %L)', pg_temp.v('a'), 'x'),
                 '42501', 'You can''t manage stations. Ask an admin to turn it on for you.', 'a tech can''t make a key');
select pg_temp.sign_out();

-- ================================================================ Badges

select pg_temp.sign_in(pg_temp.p('dana'));
insert into t select 'b_tom', public.stations_set_badge(pg_temp.p('tom'), 'TST0005');
insert into t select 'b_marcus', public.stations_set_badge(pg_temp.p('marcus'), 'tst0003');
insert into t select 'b_sofia', public.stations_set_badge(pg_temp.p('sofia'), 'TST0004');
insert into t select 'b_jordan', public.stations_set_badge(pg_temp.p('jordan'), 'TST0008');
select is((select code from public.badges where id = pg_temp.v('b_marcus')), 'TST0003', 'badge codes are kept in capitals');
select throws_ok(format('select public.stations_set_badge(%L, %L)', pg_temp.p('sofia'), 'TST0005'),
                 '23505', 'That badge code is already someone else''s.', 'a code is unique per business');
select throws_ok(format('select public.stations_set_badge(%L, %L)', pg_temp.p('sofia'), 'AB-1'),
                 '23514', 'A badge code is 4 to 40 letters and digits.', 'letters and digits only');
select throws_ok(format('select public.stations_set_badge(%L, %L)', pg_temp.p('sofia'), 'ABC'),
                 '23514', 'A badge code is 4 to 40 letters and digits.', '4 at least');
select throws_ok(format('select public.stations_set_badge(%L, %L)', 'd2000000-0000-4000-8000-000000000002', 'TST9999'),
                 'P0002', 'There is no such person.', 'only a person of your own business gets a badge');
-- A new badge for the same person replaces the old one.
insert into t select 'b_tom2', public.stations_set_badge(pg_temp.p('tom'), 'TST1005');
select isnt((select archived_at from public.badges where id = pg_temp.v('b_tom')), null, 'Tom''s old badge is archived');
select is((select count(*) from public.badges where person_id = pg_temp.p('tom') and archived_at is null), 1::bigint,
          'one live badge per person');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('marcus'));
select throws_ok(format('select public.stations_set_badge(%L, %L)', pg_temp.p('marcus'), 'TST7777'),
                 '42501', 'You can''t manage stations. Ask an admin to turn it on for you.', 'a tech can''t set badges, even their own');
select is((select count(*) from public.badges where person_id <> pg_temp.p('marcus')), 0::bigint, 'a tech sees only their own badges');
select is((select code from public.badges where archived_at is null), 'TST0003', 'and their live one');
select pg_temp.sign_out();

-- ================================================================ The work order for the scans

-- Priya adds a Hydraulic pump rebuild job (needs Hydraulics repair and Lockout/tagout); Tom supervises
-- work order 1, as scheduling's writers do it.
select pg_temp.sign_in(pg_temp.p('priya'));
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, jt.id, 'Stations test job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types jt on jt.client_id = c.client_id and jt.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id, number)
insert into t select 'job', id, number::text from x;
select pg_temp.sign_out();
insert into t select 'wo', w.id, (select txt from t where k = 'job') || '-1'
  from public.work_orders w where w.job_id = pg_temp.v('job') and w.number = 1;
insert into public.work_order_people (client_id, work_order_id, user_id, role)
values (pg_temp.gr(), pg_temp.v('wo'), pg_temp.p('tom'), 'supervisor');
select is((select count(*) from public.work_order_certifications where work_order_id = pg_temp.v('wo')), 2::bigint,
          'the work order needs two certifications');

insert into t select 'done', w.id, j.number || '-' || w.number from public.work_orders w join public.jobs j on j.id = w.job_id
  where w.client_id = pg_temp.gr() and w.status = 'done' order by j.number, w.number limit 1;
insert into t select 'cancelled', w.id, j.number || '-' || w.number from public.work_orders w join public.jobs j on j.id = w.job_id
  where w.client_id = pg_temp.gr() and w.status = 'cancelled' order by j.number, w.number limit 1;
select isnt(pg_temp.v('done'), null, 'the seed has a done work order');
select isnt(pg_temp.v('cancelled'), null, 'the seed has a cancelled work order');

-- ================================================================ A good scan

select is(pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'ok', 'message', 'Started: Tom on Job ' || pg_temp.key('wo') || '.',
                             'first_name', 'Tom', 'warnings', '[]'::jsonb),
          'Tom (certified, supervisor) starts: ok, no warnings');
select is((select row(result, action, person_id, work_order_id, station_id, key_id, badge_code)::text
           from public.scans order by received_at desc, id desc limit 1),
          row('ok', 'start', pg_temp.p('tom'), pg_temp.v('wo'), pg_temp.v('a'), pg_temp.v('ka'), 'TST1005')::text,
          'one scan row, with everything the device sent and what it matched');
select isnt((select last_used_at from public.station_keys where id = pg_temp.v('ka')), null, 'the key''s last use is kept');
select is((pg_temp.scan(pg_temp.key('ka'), ' tst1005 ', pg_temp.v('job')::text, 'stop'))->>'result', 'unknown_work_order',
          'a uuid is not a work order code');
select is((pg_temp.scan(pg_temp.key('ka'), ' tst1005 ', 'WO ' || pg_temp.key('wo'), 'stop'))->>'message',
          'Stopped: Tom on Job ' || pg_temp.key('wo') || '.', 'badge in any case with spaces; "WO " in front is fine');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', (select txt from t where k = 'job'), 'start'))->>'result', 'ok',
          'a bare job number means work order 1');
select throws_ok(format('select pg_temp.scan(%L, %L, %L, %L)', pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'pause'),
                 '22023', 'Press Start or Stop.', 'action is start or stop');

-- ================================================================ Warn, never block

select is(pg_temp.scan(pg_temp.key('ka'), 'TST0003', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'ok', 'message', 'Started: Marcus on Job ' || pg_temp.key('wo') || '.',
                             'first_name', 'Marcus',
                             'warnings', jsonb_build_array('Marcus isn''t certified for Hydraulics repair.',
                                                           'Marcus isn''t on this work order''s crew.')),
          'Marcus (no Hydraulics repair, not on the crew): ok, with both warnings');
select is((select warnings from public.scans order by received_at desc, id desc limit 1) @> '[{"kind": "cert", "text": "Marcus isn''t certified for Hydraulics repair."}, {"kind": "crew"}]'::jsonb,
          true, 'the warnings are kept on the scan');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST0003', pg_temp.key('wo'), 'stop'))->'warnings', '[]'::jsonb,
          'a stop gives no warnings');

-- ================================================================ Unknown badge, unknown work order (rows kept)

select pg_temp.sign_out();
insert into t select 'n0', null, pg_temp.rows()::text;
select is(pg_temp.scan(pg_temp.key('ka'), 'NOBODY99', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'unknown_badge', 'message', 'We don''t know that badge.',
                             'first_name', null, 'warnings', '[]'::jsonb), 'unknown badge');
select is((select row(result, person_id, work_order_id, badge_code)::text from public.scans order by received_at desc, id desc limit 1),
          row('unknown_badge', null::uuid, pg_temp.v('wo'), 'NOBODY99')::text, 'its row is kept, with no person');
select is(pg_temp.scan(pg_temp.key('ka'), 'TST1005', '999999-1', 'start'),
          jsonb_build_object('result', 'unknown_work_order', 'message', 'We can''t find that work order.',
                             'first_name', 'Tom', 'warnings', '[]'::jsonb), 'unknown work order');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', (select txt from t where k = 'job') || '-9', 'start'))->>'result',
          'unknown_work_order', 'a work order number the job doesn''t have');
select is((select row(result, person_id, work_order_id)::text from public.scans order by received_at desc, id desc limit 1),
          row('unknown_work_order', pg_temp.p('tom'), null::uuid)::text, 'its row is kept, with no work order');
select is(pg_temp.rows(), (select txt from t where k = 'n0')::bigint + 3, 'three rows added');

-- A badge that was archived is unknown.
select is((pg_temp.scan(pg_temp.key('ka'), 'TST0005', pg_temp.key('wo'), 'start'))->>'result', 'unknown_badge',
          'Tom''s archived badge is unknown');

-- ================================================================ Done or cancelled; turned-off person

select is(pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('done'), 'start'),
          jsonb_build_object('result', 'not_allowed', 'message', 'That work order is done.',
                             'first_name', 'Tom', 'warnings', '[]'::jsonb), 'a start on a done work order');
select is((select row(result, work_order_id)::text from public.scans order by received_at desc, id desc limit 1),
          row('not_allowed', pg_temp.v('done'))::text, 'its row is kept');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('cancelled'), 'start'))->>'message',
          'That work order is cancelled.', 'a start on a cancelled work order');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('done'), 'stop'))->>'result', 'ok',
          'a stop on a done work order is fine');

select pg_temp.sign_in(pg_temp.p('dana'));
select public.foundation_set_person_status(pg_temp.p('jordan'), 'disabled');
select pg_temp.sign_out();
select is(pg_temp.scan(pg_temp.key('ka'), 'TST0008', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'not_allowed', 'message', 'This badge belongs to someone who''s turned off.',
                             'first_name', 'Jordan', 'warnings', '[]'::jsonb), 'a start by a turned-off person');
select is((select row(result, person_id)::text from public.scans order by received_at desc, id desc limit 1),
          row('not_allowed', pg_temp.p('jordan'))::text, 'its row is kept');

-- ================================================================ Clock

select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'stop', now() - interval '2 days'))->'warnings',
          '["Device clock wrong; the office''s time was used."]'::jsonb, 'a clock 2 days off: warned');
select is((select scanned_at = received_at from public.scans order by received_at desc, id desc limit 1), true,
          'received_at is used as the scan time');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'stop', now() - interval '23 hours'))->'warnings',
          '["This station''s clock is off by 23 hours."]'::jsonb, '23 hours off is kept as sent, with a clock warning (audit E2)');
select is((select scanned_at from public.scans order by received_at desc, id desc limit 1), now() - interval '23 hours',
          'the device''s time is kept');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'stop', null))->'warnings',
          '["Device clock wrong; the office''s time was used."]'::jsonb, 'no time at all: same');

-- ================================================================ Revoked or wrong key; archived station

select pg_temp.sign_in(pg_temp.p('dana'));
insert into t select 'kb', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('a'), 'Spare') k;
select public.stations_revoke_key(pg_temp.v('kb'));
select is((select revoked_by from public.station_keys where id = pg_temp.v('kb')), pg_temp.p('dana'), 'Dana revokes the spare key');
select throws_ok(format('select public.stations_revoke_key(%L)', pg_temp.v('kb')), '23514',
                 'That key is already revoked.', 'once');
select pg_temp.sign_out();
insert into t select 'n1', null, pg_temp.rows()::text;
select is(pg_temp.scan(pg_temp.key('kb'), 'TST1005', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'bad_key', 'message', 'This station''s key isn''t working. Ask the office.'),
          'a revoked key: the key words only');
select is(pg_temp.scan('hbs_st_' || repeat('0', 40), 'TST1005', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'bad_key', 'message', 'This station''s key isn''t working. Ask the office.'),
          'an unknown key: the same words');
select is(pg_temp.scan(null, 'TST1005', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'bad_key', 'message', 'This station''s key isn''t working. Ask the office.'),
          'no key: the same words');
select is(pg_temp.rows(), (select txt from t where k = 'n1')::bigint, 'no rows added for a bad key');
select is((select refused_count from public.station_keys where id = pg_temp.v('kb')), 1,
          'the revoked key''s refusal is counted for the office');

select pg_temp.sign_in(pg_temp.p('dana'));
insert into t select 'c', public.stations_add_station('Test bay C', null, 'scan_point');
insert into t select 'kc', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('c'), null) k;
select public.stations_archive_station(pg_temp.v('c'));
select throws_ok(format('select * from public.stations_make_key(%L, null)', pg_temp.v('c')), '23514',
                 'That station is archived.', 'no new key for an archived station');
select pg_temp.sign_out();
select is((pg_temp.scan(pg_temp.key('kc'), 'TST1005', pg_temp.key('wo'), 'start'))->>'result', 'bad_key',
          'an archived station''s key doesn''t work');

-- ================================================================ Speed limit

select pg_temp.sign_in(pg_temp.p('dana'));
insert into t select 'd', public.stations_add_station('Test bay D', null, 'scan_point');
insert into t select 'kd', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('d'), null) k;
select pg_temp.sign_out();
select is((select count(*) from generate_series(1, 30) g
           where (pg_temp.scan(pg_temp.key('kd'), 'TST1005', pg_temp.key('wo'), 'stop'))->>'result' = 'ok'),
          30::bigint, '30 scans in a minute from one key: all taken');
insert into t select 'n2', null, pg_temp.rows()::text;
select is(pg_temp.scan(pg_temp.key('kd'), 'TST1005', pg_temp.key('wo'), 'stop'),
          jsonb_build_object('result', 'too_many', 'message', 'Too many scans. Wait a minute.'), 'the 31st: too many');
select is(pg_temp.rows(), (select txt from t where k = 'n2')::bigint, 'no row for it');
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'stop'))->>'result', 'ok',
          'another key is not held up');

-- ================================================================ Scans are add-only

select throws_ok($$update public.scans set result = 'ok'$$, '42501', 'Scans can''t be changed or removed.',
                 'our side can''t change a scan');
select throws_ok($$delete from public.scans$$, '42501', 'Scans can''t be changed or removed.',
                 'our side can''t remove a scan');
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$insert into public.scans (station_id, key_id, badge_code, action, scanned_at, result)
                   select station_id, key_id, 'X', 'start', now(), 'ok' from public.scans limit 1$$,
                 '42501', null, 'no one adds a scan row but stations_scan');
select pg_temp.sign_out();

-- ================================================================ Module off again

select public.foundation_turn_module_off(pg_temp.gr(), 'stations');
select is(pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'start'),
          jsonb_build_object('result', 'off', 'message', 'Stations isn''t turned on for your business.'),
          'Stations off: the device hears it, and no row');
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok(format('select public.stations_revoke_key(%L)', pg_temp.v('ka')),
                 '42501', 'Stations isn''t turned on for your business.', 'Stations off: no key changes');
select pg_temp.sign_out();
select public.foundation_turn_module_on(pg_temp.gr(), 'stations');

-- ================================================================ The views

-- clock_timestamp(), not now(): the wrong-clock checks above stored the office's clock time, which
-- is later than this test's transaction start.
select is((pg_temp.scan(pg_temp.key('ka'), 'TST1005', pg_temp.key('wo'), 'start', clock_timestamp()))->>'result', 'ok',
          'Tom starts again');

select pg_temp.sign_in(pg_temp.p('priya'));
select is((select person_name || ' ' || action || ' ' || array_to_string(warnings, ' | ')
           from public.stations_work_order_scans_v1 where work_order_id = pg_temp.v('wo') and person_id = pg_temp.p('marcus')
             and action = 'start' limit 1),
          'Marcus Bell start Marcus isn''t certified for Hydraulics repair. | Marcus isn''t on this work order''s crew.',
          'the office sees the work order''s scans with the warnings');
select is((select station_name from public.stations_work_order_scans_v1 where work_order_id = pg_temp.v('wo') limit 1),
          'Test bay A', 'with the station''s name');
select is((select array_agg(person_id order by person_id) from public.stations_live_v1 where work_order_id = pg_temp.v('wo')),
          array[pg_temp.p('tom')], 'live board: Tom is on it (his last scan there is a start); Marcus stopped');
select pg_temp.sign_out();

-- A tech sees only their own scans; another's certification words are never shown to them.
select pg_temp.sign_in(pg_temp.p('marcus'));
select is((select count(*) from public.stations_work_order_scans_v1 where person_id is distinct from pg_temp.p('marcus')),
          0::bigint, 'a tech sees only their own scans');
select is((select array_to_string(warnings, ' | ') from public.stations_work_order_scans_v1
           where action = 'start' and work_order_id = pg_temp.v('wo') limit 1),
          'Marcus isn''t certified for Hydraulics repair. | Marcus isn''t on this work order''s crew.',
          'their own warnings in full');
select throws_ok($$select * from public.scans$$, '42501', null, 'no one reads the scans table directly');
select pg_temp.sign_out();

-- A person with the stations switch but not the certifications switch: the warning, without the name.
select pg_temp.sign_in(pg_temp.p('dana'));
select public.foundation_set_person_permission(pg_temp.p('sofia'), 'stations', true);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('sofia'));
select is((select array_to_string(warnings, ' | ') from public.stations_work_order_scans_v1
           where person_id = pg_temp.p('marcus') and action = 'start' and work_order_id = pg_temp.v('wo') limit 1),
          'Marcus is missing a certification this work order needs. | Marcus isn''t on this work order''s crew.',
          'no certification name for someone without the certifications switch');
select pg_temp.sign_out();

-- ================================================================ Setup status

select pg_temp.sign_in(pg_temp.p('dana'));
select is((select row(done, missing)::text from public.stations_setup_status()), row(true, '{}'::text[])::text,
          'Grand River: a live station with a live key, and badges: done');
select pg_temp.sign_out();
-- The seed may give Other Shop a station and badges; this check needs "nothing yet", so archive them
-- here (as our side, rolled back with everything else).
update public.stations set archived_at = now() where client_id = 'd2000000-0000-4000-8000-000000000000' and archived_at is null;
update public.badges set archived_at = now() where client_id = 'd2000000-0000-4000-8000-000000000000' and archived_at is null;
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select row(done, missing)::text from public.stations_setup_status()),
          row(false, array['Add a station and give people badges first.'])::text, 'Other Shop, nothing yet: not done');
select pg_temp.sign_out();
select is((select row(title, required, add_on, screen)::text from public.setup_steps where module = 'stations'),
          row('Stations', false, true, '/m/stations')::text, 'the setup step: not required, an add-on, /m/stations');
select is((select after from public.setup_steps where module = 'stations'), array['foundation', 'people'],
          'after foundation and people');
select is((select version from public.module_versions where module = 'stations'), '0.1.3', 'stations 0.1.3 (station_keys audit trail)');

select * from finish();
rollback;
