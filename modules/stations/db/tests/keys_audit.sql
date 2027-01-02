-- station_keys get foundation's audit trail (audit E11 follow-up; overseer 2027-01-01).
-- Making, revoking or changing a key writes an audit row. A scan writes last_used_at, a refused
-- scan writes refused_count and last_refused_at: those updates write none, because every scan
-- would add a row that can never be deleted. Dana (admin) reads the key's rows, Sofia (tech,
-- no stations permission) reads none, and no row holds the key hash. Everything is rolled back.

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

create function pg_temp.scan(k text, badge text, wo text, action text)
returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.sign_out();
  execute 'set local role anon';
  r := public.stations_scan(k, badge, wo, action, now());
  execute 'reset role';
  return r;
end $$;

create temp table t (k text primary key, id uuid, txt text);
grant select, insert, update on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.txt(k text) returns text language sql as $$ select txt from t where t.k = $1 $$;
-- The key's audit rows, counted as postgres (every row, whoever may read it).
create function pg_temp.key_rows(act text default null) returns bigint language sql as $$
  select count(*) from public.audit_log
   where table_name = 'station_keys' and row_id = pg_temp.v('key')::text and (act is null or action = act) $$;

select public.foundation_turn_module_on(pg_temp.gr(), 'stations');

insert into t select 'wo', w.id, j.number || '-' || w.number from public.work_orders w join public.jobs j on j.id = w.job_id
  where w.client_id = pg_temp.gr() and w.status not in ('done', 'cancelled') order by j.number, w.number limit 1;
select isnt(pg_temp.v('wo'), null, 'the seed has an open work order');

select pg_temp.sign_in(pg_temp.dana());
insert into t select 'st', public.stations_add_station('Keys audit bench', null, 'kiosk');
insert into t select 'key', k.key_id, k.device_key from public.stations_make_key(pg_temp.v('st'), 'Keys audit tablet') k;
insert into t select 'b', public.stations_set_badge(pg_temp.sofia(), 'KAU0004');
select pg_temp.sign_out();

select is(pg_temp.key_rows('insert'), 1::bigint, 'making a key writes one audit row');
select is((select actor_user_id from public.audit_log where table_name = 'station_keys' and row_id = pg_temp.v('key')::text
           and action = 'insert'), pg_temp.dana(), 'by Dana');

-- A real scan: last_used_at changes, no audit row.
insert into t select 'n0', null, pg_temp.key_rows()::text;
select is((pg_temp.scan(pg_temp.txt('key'), 'KAU0004', pg_temp.txt('wo'), 'start'))->>'result', 'ok', 'Sofia scans in: ok');
select isnt((select last_used_at from public.station_keys where id = pg_temp.v('key')), null, 'the scan set the key''s last-used time');
select is(pg_temp.key_rows(), pg_temp.txt('n0')::bigint, 'a real scan adds no audit row for the key');
select is((pg_temp.scan(pg_temp.txt('key'), 'KAU0004', pg_temp.txt('wo'), 'stop'))->>'result', 'ok', 'Sofia scans out: ok');
select is(pg_temp.key_rows(), pg_temp.txt('n0')::bigint, 'a second scan adds none either');

-- A real revoke: one audit row, by Dana.
select pg_temp.sign_in(pg_temp.dana());
select public.stations_revoke_key(pg_temp.v('key'));
select pg_temp.sign_out();
select is(pg_temp.key_rows('update'), 1::bigint, 'a real revoke adds one audit row');
select is((select actor_user_id from public.audit_log where table_name = 'station_keys' and row_id = pg_temp.v('key')::text
           and action = 'update'), pg_temp.dana(), 'by Dana');

-- A refused scan with the revoked key: the refused count goes up, no audit row.
insert into t select 'n1', null, pg_temp.key_rows()::text;
select isnt((pg_temp.scan(pg_temp.txt('key'), 'KAU0004', pg_temp.txt('wo'), 'start'))->>'result', 'ok', 'a scan with the revoked key is refused');
select is((select refused_count from public.station_keys where id = pg_temp.v('key')), 1, 'the refused count went up');
select is(pg_temp.key_rows(), pg_temp.txt('n1')::bigint, 'a refused scan adds no audit row for the key');

-- No audit row holds the key hash.
select is((select count(*) from public.audit_log
            where changes::text like '%' || (select key_hash from public.station_keys where id = pg_temp.v('key')) || '%'),
          0::bigint, 'no audit row holds the key hash');

-- Who reads the key's rows: Dana does, Sofia doesn't.
select pg_temp.sign_in(pg_temp.dana());
select is((select count(*) from public.audit_log where table_name = 'station_keys' and row_id = pg_temp.v('key')::text),
          2::bigint, 'Dana reads the key''s two audit rows');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.sofia());
select is((select count(*) from public.audit_log where table_name = 'station_keys'), 0::bigint,
          'Sofia (no stations permission) reads no key audit row');
select pg_temp.sign_out();

select * from finish();
rollback;