-- Audit rows of station_keys (audit E11 follow-up; overseer 2027-01-01): read like badges, by admins
-- and office people with the stations permission; techs read none, and no row holds a key's hash.
--
-- Uses the seed (Grand River: Dana admin, Priya office, Sofia tech; Other Shop: Olive admin) and the
-- real station_keys table. Stations attaches the audit trigger itself; until it has, this test
-- attaches it inside its own rollback, so it says the same before and after. Everything is rolled back.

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
create function pg_temp.priya() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.sofia() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000004'::uuid $$;
create function pg_temp.olive() returns uuid language sql immutable as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.switch(who uuid, is_on boolean) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(pg_temp.dana());
  perform public.foundation_set_person_permission(who, 'stations', is_on);
  perform pg_temp.sign_out();
end $$;

select is(public.foundation_audit_rule('station_keys'), 'stations', 'station_keys has the stations rule');
select is(public.foundation_audit_rule('station_keys'), public.foundation_audit_rule('badges'), 'the same as badges');

do $$
begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.station_keys'::regclass
                 and tgfoid = 'public.foundation_audit()'::regprocedure) then
    create trigger foundation_audit after insert or update or delete on public.station_keys
      for each row execute function public.foundation_audit();
  end if;
end $$;

-- A real key, made, revoked and deleted: three audit rows.
create function pg_temp.key_id() returns uuid language sql immutable as $$ select '7b000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.hash() returns text language sql immutable as $$ select repeat('ab12', 16) $$;
insert into public.station_keys (id, client_id, station_id, key_hash, label)
  select pg_temp.key_id(), pg_temp.gr(), s.id, pg_temp.hash(), 'Audit test key'
  from public.stations s where s.client_id = pg_temp.gr() order by s.id limit 1;
update public.station_keys set revoked_at = now(), revoked_by = pg_temp.dana() where id = pg_temp.key_id();
delete from public.station_keys where id = pg_temp.key_id();

create function pg_temp.reads(uid uuid) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.sign_in(uid);
  select count(*) into n from public.audit_log
    where table_name = 'station_keys' and row_id = pg_temp.key_id()::text;
  perform pg_temp.sign_out();
  return n;
end $$;

select results_eq(
  $$select action, changes -> 'old' ->> 'key_hash', changes -> 'new' ->> 'key_hash', client_id
    from public.audit_log where table_name = 'station_keys' and row_id = pg_temp.key_id()::text order by id$$,
  $$values ('insert', null, '(hidden)', pg_temp.gr()), ('update', '(hidden)', '(hidden)', pg_temp.gr()),
           ('delete', '(hidden)', null, pg_temp.gr())$$,
  'the key was made, revoked and deleted: three audit rows, the hash hidden in each');
select is((select count(*) from public.audit_log where changes::text like '%' || pg_temp.hash() || '%'), 0::bigint,
          'no audit row of any table holds the hash');
select is((select count(*) from public.audit_log where table_name = 'station_keys'
           and (coalesce(changes -> 'old' ->> 'key_hash', '(hidden)') not in ('(hidden)', '(hidden, changed)')
             or coalesce(changes -> 'new' ->> 'key_hash', '(hidden)') not in ('(hidden)', '(hidden, changed)'))),
          0::bigint, 'no station_keys audit row holds a key_hash, the seed''s included');

select is(pg_temp.reads(pg_temp.dana()), 3::bigint, 'Dana (admin) reads them');
select pg_temp.switch(pg_temp.priya(), false);
select is(pg_temp.reads(pg_temp.priya()), 0::bigint, 'stations off: Priya (office) reads none');
select pg_temp.switch(pg_temp.priya(), true);
select is(pg_temp.reads(pg_temp.priya()), 3::bigint, 'stations on: Priya reads them');
select is(pg_temp.reads(pg_temp.sofia()), 0::bigint, 'Sofia (tech, no stations permission) reads none');
select pg_temp.switch(pg_temp.sofia(), true);
select is(pg_temp.reads(pg_temp.sofia()), 0::bigint, 'nor with the stations permission on: techs read no audit rows');
select is(pg_temp.reads(pg_temp.olive()), 0::bigint, 'Olive (Other Shop admin) reads none of Grand River''s');

select * from finish();
rollback;
