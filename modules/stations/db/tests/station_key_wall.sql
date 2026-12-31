-- A device key reads nothing (modules/stations/SPEC.md "Key does only one thing"). A scan point or
-- kiosk is never signed in: it calls the API as anon with its own key as an argument. So with a live
-- key in hand, as anon: every client-data table and view (any relation with a client_id column) gives
-- nothing (no rows or refused), every stations function but stations_scan is refused, and
-- stations_scan's answer holds only result, message, first_name and warnings. Run after the seed;
-- makes its own station and key (as our side, then Dana). Everything is rolled back.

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

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'stations');
create temp table t (k text primary key, txt text);
grant select, insert on t to public;
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
insert into t select 'st', public.stations_add_station('Wall test bay', null, 'scan_point')::text;
insert into t select 'key', k.device_key from public.stations_make_key((select txt::uuid from t where k = 'st'), 'wall') k;
select public.stations_set_badge('d1000000-0000-4000-8000-000000000005', 'WALL0005');
select pg_temp.sign_out();

-- Every client-data relation in public, as the owner sees it: it must hold rows somewhere for the
-- check to mean anything (the seed fills most; ours were just added).
create temp table rels as
  select c.oid::regclass::text as rel, c.relkind::text as kind
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'v', 'm', 'p')
    and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped);
grant select on rels to public;
select cmp_ok((select count(*) from rels), '>=', 40::bigint, 'the sweep sees the client-data tables and views (40 or more)');
select ok(exists (select 1 from rels where rel = 'stations'), 'stations is in the sweep');
select ok(exists (select 1 from rels where rel = 'scans'), 'scans is in the sweep');

create temp table seen (rel text, n bigint, refused boolean);
grant select, insert on seen to public;

-- As a device: anon, the key known, nobody signed in.
set local role anon;
do $$
declare r record; n bigint;
begin
  for r in select rel from rels loop
    begin
      execute format('select count(*) from public.%I', r.rel) into n;
      insert into seen values (r.rel, n, false);
    exception when insufficient_privilege then
      insert into seen values (r.rel, 0, true);
    end;
  end loop;
end $$;
reset role;

select is_empty($$select rel || ': ' || n from seen where n > 0 order by rel$$,
                'with a device key, every client-data table and view gives nothing');
select is((select count(*) from seen), (select count(*) from rels), 'every one was tried');

-- Every stations function but stations_scan is closed to anon.
select is_empty(
  $$select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'stations\_%'
      and p.proname <> 'stations_scan' and has_function_privilege('anon', p.oid, 'execute')
    order by 1$$,
  'anon can run no stations function but stations_scan');
select ok(has_function_privilege('anon', 'public.stations_scan(text,text,text,text,timestamptz)', 'execute'),
          'anon can run stations_scan');
select ok(not has_function_privilege('anon', 'public.stations_key_hash(text)', 'execute')
          and not has_function_privilege('authenticated', 'public.stations_key_hash(text)', 'execute')
          and not has_function_privilege('service_role', 'public.stations_key_hash(text)', 'execute'),
          'stations_key_hash is migrations and seed only');

set local role anon;
select throws_ok($$select public.stations_add_station('Anon bay', null, 'kiosk')$$, '42501', null,
                 'anon: stations_add_station refused');
select throws_ok($$select * from public.stations_setup_status()$$, '42501', null, 'anon: stations_setup_status refused');
select throws_ok(format('select * from public.stations_make_key(%L, null)', (select txt from t where k = 'st')), '42501', null,
                 'anon: stations_make_key refused');
select throws_ok($$select public.stations_set_badge('d1000000-0000-4000-8000-000000000005', 'ANON0005')$$, '42501', null,
                 'anon: stations_set_badge refused');
-- The one call: its answer holds nothing but the scan's own result.
select is((select array_agg(k order by k) from jsonb_object_keys(
             public.stations_scan((select txt from t where k = 'key'), 'WALL0005', '1000', 'stop', now())) k),
          array['first_name', 'message', 'result', 'warnings'], 'stations_scan answers only result, message, first name, warnings');
select is((public.stations_scan((select txt from t where k = 'key'), 'WALL0005', '1000', 'stop', now()))->>'first_name',
          'Tom', 'the first name only, never the full name');
reset role;

-- Nor does a signed-in tech holding the key get more: the key is an argument, never a sign-in.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is((public.stations_scan((select txt from t where k = 'key'), 'WALL0005', '1000', 'stop', now()))->>'result', 'ok',
          'a signed-in person may scan with a key (a kiosk tablet left signed in)');
select throws_ok($$select * from public.scans$$, '42501', null, 'and still can''t read the scans table');
select pg_temp.sign_out();

select * from finish();
rollback;
