-- A scan station's one opening in the wall between businesses (slice 6.2; stations SPEC,
-- Constraints: "Each device has its own key that can only add scan records, through one database
-- function"; overseer 2026-12-31).
--
-- A station isn't signed in, so foundation_client_id_guard refuses its rows. stations_scan, once it
-- has checked the key, names the key's business with foundation_write_for_device(), and the guard
-- then takes one row, only if ALL of these hold. Each is broken on its own here and must be refused:
--   1. nobody is signed in
--   2. the row is for exactly the business named
--   3. it is a new row in public.scans
--   4. a database function of ours writes it, not the caller directly
--   5. the business is named only after the key is checked (stations' part; checked here with a
--      made-up key once stations_scan exists)
--   6. the naming lasts for that one call and that one row
--
-- Runs with or without the stations module: it puts its own small public.scans in place of the real
-- one. Uses the seed's two fake shops. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- 5, first, while the real stations_scan still has its own tables.
create function pg_temp.bad_key_names_nothing() returns setof text language plpgsql as $$
begin
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and p.proname = 'stations_scan') then
    return next skip('stations_scan is not built yet', 1);
    return;
  end if;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
  execute $q$select public.stations_scan('hbs_st_nope', 'X', '1', 'start', now())$q$;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return next is(coalesce(current_setting('foundation.device_write', true), ''), '',
                 'stations_scan with a made-up key names no business');
end $$;
select pg_temp.bad_key_names_nothing();

do $$
begin
  if to_regclass('public.scans') is not null then
    alter table public.scans rename to scans_put_aside;
  end if;
end $$;
create table public.scans (
  id        bigint generated always as identity,
  client_id uuid not null references public.clients (id),
  note      text
);
create table public.device_probe_other (
  id        bigint generated always as identity,
  client_id uuid not null references public.clients (id),
  note      text
);
select public.foundation_protect_table('public.scans');
select public.foundation_protect_table('public.device_probe_other');
grant select, insert, update on public.scans, public.device_probe_other to anon, authenticated;

create function pg_temp.gr() returns uuid language sql immutable as
  $$select 'd1000000-0000-4000-8000-000000000000'::uuid$$;
create function pg_temp.os() returns uuid language sql immutable as
  $$select 'd2000000-0000-4000-8000-000000000000'::uuid$$;

-- As PostgREST does it: the role and its claims.
create function pg_temp.as_device() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;
create function pg_temp.as_person(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.as_us() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- Stands in for stations_scan: security definer, names a business (or none), then adds rows.
create function pg_temp.device_adds(named uuid, row_for uuid, note text, tbl text default 'scans', times integer default 1)
returns void language plpgsql security definer as $$
begin
  if named is not null then
    perform public.foundation_write_for_device(named);
  end if;
  for i in 1 .. times loop
    execute format('insert into public.%I (client_id, note) values ($1, $2)', tbl) using row_for, note;
  end loop;
end $$;
-- Names a business and adds nothing.
create function pg_temp.device_names(named uuid) returns text language plpgsql security definer as $$
begin
  perform public.foundation_write_for_device(named);
  return 'named';
end $$;
-- Names a business, then moves a row to it.
create function pg_temp.device_moves(named uuid, which text) returns void language plpgsql security definer as $$
begin
  perform public.foundation_write_for_device(named);
  update public.scans set client_id = named where note = which;
end $$;

-- ---------------------------------------------------------------- what works

select pg_temp.as_device();
select lives_ok(format('select pg_temp.device_adds(%L, %L, %L)', pg_temp.gr(), pg_temp.gr(), 'good'),
                'a station whose key was checked adds a scan for its own business');
select is((select count(*) from public.scans), 0::bigint, 'and still reads no scan, its own included');
select pg_temp.as_us();
select results_eq($$select client_id, note from public.scans$$, $$select pg_temp.gr(), 'good'::text$$,
                  'the scan is saved, under Grand River');

-- ---------------------------------------------------------------- 2. only the business named

select pg_temp.as_device();
select throws_ok(format('select pg_temp.device_adds(null, %L, %L)', pg_temp.gr(), 'x'),
                 '42501', 'This record belongs to another business.', 'no business named: refused, as before');
select throws_ok(format('select pg_temp.device_adds(%L, %L, %L)', pg_temp.gr(), pg_temp.os(), 'forged'),
                 '42501', 'This record belongs to another business.',
                 'Grand River named, a forged client_id (Other Shop) in the row: refused');
select throws_ok(format('select pg_temp.device_adds(%L, null, %L)', pg_temp.gr(), 'x'),
                 '23502', null, 'a row with no business is never filled in from the naming');

-- ---------------------------------------------------------------- 3. only a new row in scans

select throws_ok(format('select pg_temp.device_adds(%L, %L, %L, %L)', pg_temp.gr(), pg_temp.gr(), 'x', 'device_probe_other'),
                 '42501', 'This record belongs to another business.', 'any other table: refused');
select pg_temp.as_us();
insert into public.scans (client_id, note) values (pg_temp.os(), 'Other Shop''s');
select pg_temp.as_device();
select throws_ok(format('select pg_temp.device_moves(%L, %L)', pg_temp.gr(), 'Other Shop''s'),
                 '42501', 'A record can''t be moved to another business.', 'moving a scan to the business named: refused');

-- ---------------------------------------------------------------- 4. only through our own function

select throws_ok(format('insert into public.scans (client_id, note) select %L, pg_temp.device_names(%L)', pg_temp.gr(), pg_temp.gr()),
                 '42501', 'This record belongs to another business.',
                 'the caller''s own insert, in the same statement as a naming: refused');
select throws_ok(format($q$insert into public.scans (client_id, note)
                           select %L, set_config('foundation.device_write', %L || ' ' || extract(epoch from statement_timestamp())::text, true)$q$,
                        pg_temp.gr(), pg_temp.gr()),
                 '42501', 'This record belongs to another business.', 'a caller who forges the naming itself: refused');
select throws_ok(format('select public.foundation_write_for_device(%L)', pg_temp.gr()),
                 '42501', null, 'a station can''t name a business itself');
select pg_temp.as_us();
select ok(not has_function_privilege(r, 'public.foundation_write_for_device(uuid)', 'execute'),
          format('%s can''t run foundation_write_for_device()', r))
from unnest(array['anon', 'authenticated', 'service_role']) r;

-- ---------------------------------------------------------------- 6. one call, one row

select pg_temp.as_device();
select throws_ok(format('select pg_temp.device_adds(%L, %L, %L, %L, 2)', pg_temp.gr(), pg_temp.gr(), 'twice', 'scans'),
                 '42501', 'This record belongs to another business.', 'a second row in the same call: refused');
select is(pg_temp.device_names(pg_temp.gr()), 'named', 'a call names Grand River and adds nothing');
select throws_ok(format('select pg_temp.device_adds(null, %L, %L)', pg_temp.gr(), 'late'),
                 '42501', 'This record belongs to another business.',
                 'the next statement of the same request: no business is named any more, refused');
select pg_temp.as_us();

-- ---------------------------------------------------------------- 1. only when nobody is signed in

select pg_temp.as_person('d2000000-0000-4000-8000-000000000001');
select throws_ok(format('select pg_temp.device_adds(%L, %L, %L)', pg_temp.gr(), pg_temp.gr(), 'x'),
                 '42501', 'This record belongs to another business.',
                 'Olive (Other Shop) signed in on the tablet, Grand River named: refused');
select pg_temp.as_us();
select pg_temp.as_person('c0000000-0000-4000-8000-0000000000d6');
select throws_ok(format('select pg_temp.device_adds(%L, %L, %L)', pg_temp.gr(), pg_temp.gr(), 'x'),
                 '42501', 'This record belongs to another business.',
                 'someone signed in who belongs to no business (or is turned off): refused');
select pg_temp.as_us();
select pg_temp.as_person('d1000000-0000-4000-8000-000000000001');
select lives_ok(format('select pg_temp.device_adds(%L, %L, %L)', pg_temp.gr(), pg_temp.gr(), 'Dana''s tablet'),
                'Dana signed in on a Grand River tablet: her own business, as always');
select pg_temp.as_us();

-- ---------------------------------------------------------------- nothing got through

select results_eq($$select client_id, note from public.scans order by id$$,
                  $$values (pg_temp.gr(), 'good'::text), (pg_temp.os(), 'Other Shop''s'), (pg_temp.gr(), 'Dana''s tablet')$$,
                  'only the allowed scans were saved, each under its own business');
select is((select count(*) from public.device_probe_other), 0::bigint, 'and nothing in any other table');

select * from finish();
rollback;
