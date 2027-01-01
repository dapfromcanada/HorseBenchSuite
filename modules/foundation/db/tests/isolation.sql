-- Client isolation: the wall between businesses (worst bug #1).
--
-- Finds every table in `public` with a client_id by itself, so tables added by later modules are
-- covered without editing this file. Everything is rolled back at the end.
--
-- Two rounds:
--   A = "Wall Test A", B = "Wall Test B": made here; each has an owner and a tech. Covers the
--   fill-in trigger, disabled and no-business users, and foundation's own tables.
--   The seed's fake shops, Grand River against Other Shop: the round with real rows in EVERY
--   client table, whatever module owns it. A client table with no rows for both shops FAILS
--   (naming it): a wall check with no rows to check can never fail. Needs the seed.
--   isolation_probe: a scratch table made here and protected with foundation_protect_table,
--   so the fill-in trigger is tested on a table with no other rules.
-- File storage: every bucket must be private, and each fake shop's people read, list, change, add
-- and move files only under <own client_id>/...; app users delete nothing, not even their own
-- files. job-photos (jobs) must exist. The test puts its own files in every bucket.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_in_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.make_auth_user(uid uuid, mail text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
$$;

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text, status text)
returns void language sql as $$
  select pg_temp.make_auth_user(uid, mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, status);
$$;

-- Every table in public with a client_id column, found from the catalog.
create function pg_temp.client_tables() returns setof regclass language sql as $$
  select c.oid::regclass
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p')
    and exists (select 1 from pg_attribute a
                where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
  order by c.oid::regclass::text;
$$;

-- Row counts per table and client (run as postgres, which sees every row).
create function pg_temp.row_counts() returns table (tbl text, client uuid, n bigint)
language plpgsql as $$
declare t regclass;
begin
  for t in select * from pg_temp.client_tables() loop
    return query execute format(
      'select %L::text, client_id, count(*) from %s group by client_id', t::text, t);
  end loop;
  return query select 'public.clients'::text, id, 1::bigint from public.clients;
end $$;

-- The wall, from the signed-in user's side: for every client table, try to read, change,
-- delete and add the other business's rows.
create function pg_temp.wall_checks(me uuid, other uuid, who text) returns setof text
language plpgsql as $$
declare
  t regclass;
  n bigint;
begin
  for t in select * from pg_temp.client_tables() loop
    execute format('select count(*) from %s where client_id is distinct from %L', t, me) into n;
    return next is(n, 0::bigint, format('%s: %s reads none of another business''s rows', t, who));

    execute format('update %s set client_id = client_id where client_id is distinct from %L', t, me);
    get diagnostics n = row_count;
    return next is(n, 0::bigint, format('%s: %s changes none of another business''s rows', t, who));

    execute format('delete from %s where client_id is distinct from %L', t, me);
    get diagnostics n = row_count;
    return next is(n, 0::bigint, format('%s: %s deletes none of another business''s rows', t, who));

    return next throws_ok(
      format('insert into %s (client_id) values (%L)', t, other),
      '42501', 'This record belongs to another business.',
      format('%s: %s can''t add a row with another business''s client_id', t, who));
  end loop;

  -- clients is the client itself: checked the same way on id.
  select count(*) into n from public.clients where id is distinct from me;
  return next is(n, 0::bigint, format('public.clients: %s reads no other business', who));
  update public.clients set name = name where id is distinct from me;
  get diagnostics n = row_count;
  return next is(n, 0::bigint, format('public.clients: %s changes no other business', who));
  delete from public.clients where id is distinct from me;
  get diagnostics n = row_count;
  return next is(n, 0::bigint, format('public.clients: %s deletes no business', who));
  return next throws_ok(
    $q$insert into public.clients (name, plan_code) values ('Sneaky Shop', 'solo')$q$,
    '42501', 'New businesses are set up by HorseBenchSuite.',
    format('public.clients: %s can''t add a business', who));
end $$;

-- Every client table and clients return 0 rows to the signed-in (or anonymous) caller. A table may
-- also refuse anon outright (permission denied, 42501): the stronger block, so it counts as seeing
-- nothing (overseer approved 2026-12-31). Any other error, or a signed-in person refused, still
-- stops the test.
create function pg_temp.sees_nothing(who text) returns setof text language plpgsql as $$
declare
  t regclass;
  n bigint;
begin
  for t in select * from pg_temp.client_tables() loop
    begin
      execute format('select count(*) from %s', t) into n;
    exception when insufficient_privilege then
      if current_user <> 'anon' then raise; end if;
      return next pass(format('%s: %s is refused outright', t, who));
      continue;
    end;
    return next is(n, 0::bigint, format('%s: %s reads 0 rows', t, who));
  end loop;
  select count(*) into n from public.clients;
  return next is(n, 0::bigint, format('public.clients: %s reads 0 rows', who));
end $$;

create function pg_temp.add_probe(note text) returns uuid language plpgsql as $$
declare cid uuid;
begin
  insert into public.isolation_probe (note) values (note) returning client_id into cid;
  return cid;
end $$;

-- ---------------------------------------------------------------- the two test businesses

insert into public.clients (id, name, plan_code) values
  ('a0000000-0000-4000-8000-00000000000a', 'Wall Test A', 'team_5'),
  ('b0000000-0000-4000-8000-00000000000b', 'Wall Test B', 'solo');

select pg_temp.make_user('a0000000-0000-4000-8000-0000000000a1', 'a0000000-0000-4000-8000-00000000000a',
                         'owner@wall-a.test', 'Avery Owner', 'owner', 'active');
select pg_temp.make_user('a0000000-0000-4000-8000-0000000000a2', 'a0000000-0000-4000-8000-00000000000a',
                         'tech@wall-a.test', 'Alex Tech', 'tech', 'active');
select pg_temp.make_user('a0000000-0000-4000-8000-0000000000a3', 'a0000000-0000-4000-8000-00000000000a',
                         'gone@wall-a.test', 'Adrian Gone', 'tech', 'disabled');
select pg_temp.make_user('b0000000-0000-4000-8000-0000000000b1', 'b0000000-0000-4000-8000-00000000000b',
                         'owner@wall-b.test', 'Blair Owner', 'owner', 'active');
select pg_temp.make_user('b0000000-0000-4000-8000-0000000000b2', 'b0000000-0000-4000-8000-00000000000b',
                         'tech@wall-b.test', 'Bo Tech', 'tech', 'active');
-- Signed up with Supabase Auth, but no users row: belongs to no business.
select pg_temp.make_auth_user('c0000000-0000-4000-8000-0000000000c1', 'nobody@wall.test');

create table public.isolation_probe (
  id        bigint generated always as identity primary key,
  client_id uuid not null references public.clients (id),
  note      text
);
select public.foundation_protect_table('public.isolation_probe');
insert into public.isolation_probe (client_id, note) values
  ('a0000000-0000-4000-8000-00000000000a', 'A row'),
  ('b0000000-0000-4000-8000-00000000000b', 'B row'),
  ('d1000000-0000-4000-8000-000000000000', 'Grand River row'),
  ('d2000000-0000-4000-8000-000000000000', 'Other Shop row');
-- The same, but closed to anon altogether, as some modules' tables are.
create table public.isolation_probe_closed (
  id        bigint generated always as identity primary key,
  client_id uuid not null references public.clients (id),
  note      text
);
select public.foundation_protect_table('public.isolation_probe_closed');
revoke all on public.isolation_probe_closed from anon, public;
insert into public.isolation_probe_closed (client_id, note)
select client_id, note from public.isolation_probe;
-- client_modules rows for both businesses (our side turns modules on), so its checks aren't empty.
select public.foundation_turn_module_on('a0000000-0000-4000-8000-00000000000a', 'inventory');
select public.foundation_turn_module_on('b0000000-0000-4000-8000-00000000000b', 'reports');

-- A and B have rows in foundation's tables only; other modules' tables are checked for real in
-- the fake-shop round below. Here an empty table is only noted.
select diag(format('%s has no rows for both test businesses: read/change/delete checks are empty for it', t))
from pg_temp.client_tables() t
where (select count(distinct client) from pg_temp.row_counts() rc
       where rc.tbl = t::text
         and rc.client in ('a0000000-0000-4000-8000-00000000000a', 'b0000000-0000-4000-8000-00000000000b')) < 2;

create temp table counts_before as select * from pg_temp.row_counts();
grant select on counts_before to public;

-- ---------------------------------------------------------------- every table is protected

select ok(
  case
    when c.relname in ('roles', 'plans', 'module_versions', 'modules', 'setup_steps') then
      c.relrowsecurity and c.relforcerowsecurity
      and not has_table_privilege('anon', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE')
      and not has_table_privilege('authenticated', c.oid, 'INSERT, UPDATE, DELETE, TRUNCATE')
    -- ai's own tables (what a model costs us, which views the AI may query): not client data,
    -- and app users get no rights at all, reading included (ai SPEC, slice m, 2026-12-12).
    when c.relname in ('ai_model_prices', 'ai_catalog') then
      c.relrowsecurity and c.relforcerowsecurity
      and not has_table_privilege('anon', c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')
      and not has_table_privilege('authenticated', c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')
    when c.relname = 'clients' then
      c.relrowsecurity and c.relforcerowsecurity
      and not has_table_privilege('authenticated', c.oid, 'TRUNCATE')
    else
      exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'client_id'
              and not a.attisdropped and a.attnotnull and a.atttypid = 'uuid'::regtype)
      and c.relrowsecurity and c.relforcerowsecurity
      and exists (select 1 from pg_trigger tg where tg.tgrelid = c.oid
                  and tg.tgname = '_foundation_client_id'
                  and tg.tgfoid = 'public.foundation_client_id_guard'::regproc and tg.tgenabled <> 'D')
      and (select count(*) from pg_policy p where p.polrelid = c.oid and p.polname in
           ('foundation_client_read', 'foundation_client_add',
            'foundation_client_change', 'foundation_client_remove')) = 4
      and not has_table_privilege('anon', c.oid, 'TRUNCATE')
      and not has_table_privilege('authenticated', c.oid, 'TRUNCATE')
  end,
  format('public.%I is protected (client_id, row rules on and forced, fill-in trigger) or on the "not client data" list', c.relname))
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind in ('r', 'p')
order by c.relname;

-- ai's tables (slice m, 2026-12-12): its two client tables go through every check below; its two
-- lists are ours, not client data. Named here so a lost client_id can't quietly drop one.
select results_eq(
  $$select t::text from pg_temp.client_tables() t
    where t::text in ('ai_settings', 'agent_log', 'ai_model_prices', 'ai_catalog') order by 1$$,
  $$values ('agent_log'), ('ai_settings')$$,
  'ai_settings and agent_log are client tables; ai_model_prices and ai_catalog are not');

-- ---------------------------------------------------------------- A against B, B against A

select pg_temp.sign_in('a0000000-0000-4000-8000-0000000000a1');
select is(public.foundation_current_client_id(), 'a0000000-0000-4000-8000-00000000000a'::uuid,
          'A''s owner belongs to A');
select ok((select count(*) from public.users) = 3 and (select count(*) from public.clients) = 1,
          'A''s owner sees A''s own users and business (the wall isn''t just "see nothing")');
select pg_temp.wall_checks('a0000000-0000-4000-8000-00000000000a',
                           'b0000000-0000-4000-8000-00000000000b', 'A''s owner');
select pg_temp.sign_out();

select pg_temp.sign_in('a0000000-0000-4000-8000-0000000000a2');
select pg_temp.wall_checks('a0000000-0000-4000-8000-00000000000a',
                           'b0000000-0000-4000-8000-00000000000b', 'A''s tech');
select pg_temp.sign_out();

select pg_temp.sign_in('b0000000-0000-4000-8000-0000000000b1');
select pg_temp.wall_checks('b0000000-0000-4000-8000-00000000000b',
                           'a0000000-0000-4000-8000-00000000000a', 'B''s owner');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the fake shops, every table with rows

-- Grand River (Dana, admin; Marcus, tech) against Other Shop (Olive, admin; Otto, tech).
-- A table needs rows for every fake shop that has its module on. A table belongs to a module when
-- its name is <module code>_... (inventory_items: inventory). Other Shop has the inventory add-on
-- off, so it has no inventory rows; the wall checks below still prove it can't read or write
-- Grand River's. Every table needs rows for at least one fake shop.
-- Tables whose names don't start with their module's code are listed here (Phase 6, overseer
-- approved 2026-12-31): a whole prefix (mfg_...) or one table by its exact name.
create temp table module_table_names (module text, prefix text, exact text);
insert into module_table_names values
  ('manufacturing', 'mfg', null),
  ('stations', null, 'station_keys'),
  ('stations', null, 'badges'),
  ('stations', null, 'scans');

create function pg_temp.module_off_for(tbl_name text, client uuid) returns text language sql as $$
  select m.code from public.modules m
  where (tbl_name = m.code or starts_with(tbl_name, m.code || '_')
         or exists (select 1 from module_table_names x where x.module = m.code
                    and (tbl_name = x.exact or starts_with(tbl_name, x.prefix || '_'))))
    and not coalesce((select cm.is_on from public.client_modules cm
                      where cm.client_id = client and cm.module = m.code), m.core)
  limit 1;
$$;
create function pg_temp.module_off_for(tbl regclass, client uuid) returns text language sql as $$
  select pg_temp.module_off_for((select c.relname::text from pg_class c where c.oid = tbl), client);
$$;

-- The names are matched as meant: checked by name, so it holds before those modules are built.
-- Other Shop has inventory, stations and manufacturing off. Jobs is on for everyone.
select results_eq(
  $$select n, pg_temp.module_off_for(n, 'd2000000-0000-4000-8000-000000000000')
    from unnest(array['inventory_items', 'mfg_orders', 'stations', 'station_keys', 'badges', 'scans',
                      'jobs', 'mfgr_list', 'badges_old', 'station_notes', 'users']) with ordinality u(n, i)
    order by i$$,
  $$values ('inventory_items', 'inventory'), ('mfg_orders', 'manufacturing'), ('stations', 'stations'),
           ('station_keys', 'stations'), ('badges', 'stations'), ('scans', 'stations'),
           ('jobs', null), ('mfgr_list', null), ('badges_old', null), ('station_notes', null), ('users', null)$$,
  'Only a switched-off module''s own tables may be empty for Other Shop; any other table still needs rows');

select ok(exists (select 1 from counts_before rc where rc.tbl = t::text and rc.client = s.client)
          or pg_temp.module_off_for(t, s.client) is not null,
          format('%s has rows for %s (so its wall checks have rows to check)%s', t, s.shop,
                 case when pg_temp.module_off_for(t, s.client) is not null
                      then format(', or %s is off for it', pg_temp.module_off_for(t, s.client))
                      else '' end))
from pg_temp.client_tables() t
cross join (values ('d1000000-0000-4000-8000-000000000000'::uuid, 'Grand River'),
                   ('d2000000-0000-4000-8000-000000000000'::uuid, 'Other Shop')) s(client, shop)
order by t::text, s.shop;

select ok((select count(distinct client) from counts_before rc
           where rc.tbl = t::text
             and rc.client in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000')) >= 1,
          format('%s has rows for at least one fake shop', t))
from pg_temp.client_tables() t;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.foundation_current_client_id(), 'd1000000-0000-4000-8000-000000000000'::uuid,
          'Dana (Grand River''s admin) belongs to Grand River');
select pg_temp.wall_checks('d1000000-0000-4000-8000-000000000000',
                           'd2000000-0000-4000-8000-000000000000', 'Grand River''s admin');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select pg_temp.wall_checks('d1000000-0000-4000-8000-000000000000',
                           'd2000000-0000-4000-8000-000000000000', 'Grand River''s tech');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select pg_temp.wall_checks('d2000000-0000-4000-8000-000000000000',
                           'd1000000-0000-4000-8000-000000000000', 'Other Shop''s admin');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select pg_temp.wall_checks('d2000000-0000-4000-8000-000000000000',
                           'd1000000-0000-4000-8000-000000000000', 'Other Shop''s tech');
select pg_temp.sign_out();

-- Nothing was saved by any refused add, and nothing was changed or deleted
-- (a refused row is never quietly saved under the caller's business instead).
select results_eq(
  'select tbl, client, n from pg_temp.row_counts() order by 1, 2',
  'select tbl, client, n from counts_before order by 1, 2',
  'Row counts per table and business are unchanged after every refused attempt');

-- ---------------------------------------------------------------- anonymous and no-client users

select pg_temp.sign_in_anon();
select pg_temp.sees_nothing('anonymous');
select throws_ok(
  $$insert into public.isolation_probe (client_id, note) values ('b0000000-0000-4000-8000-00000000000b', 'x')$$,
  '42501', 'This record belongs to another business.',
  'anonymous can''t add a row with a business''s client_id');
select throws_ok($$insert into public.isolation_probe (note) values ('x')$$, '42501', null,
                 'anonymous adding a row with no client_id is refused (no business to fill in)');
select pg_temp.sign_out();

select pg_temp.sign_in('c0000000-0000-4000-8000-0000000000c1');
select is(public.foundation_current_client_id(), null, 'a signed-in user with no users row has no client');
select pg_temp.sees_nothing('a user with no users row');
select throws_ok(
  $$insert into public.isolation_probe (client_id, note) values ('a0000000-0000-4000-8000-00000000000a', 'x')$$,
  '42501', 'This record belongs to another business.',
  'a user with no users row can''t add a row with a business''s client_id');
select pg_temp.sign_out();

select pg_temp.sign_in('a0000000-0000-4000-8000-0000000000a3');
select is(public.foundation_current_client_id(), null, 'a disabled user has no client');
select pg_temp.sees_nothing('a disabled user');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- filling in and moving client_id

select pg_temp.sign_in('a0000000-0000-4000-8000-0000000000a2');
select is(pg_temp.add_probe('filled by the database'), 'a0000000-0000-4000-8000-00000000000a'::uuid,
          'a row added with no client_id is saved under the signed-in user''s business (A)');
select lives_ok(
  $$insert into public.isolation_probe (client_id, note) values ('a0000000-0000-4000-8000-00000000000a', 'own id')$$,
  'a row added with the user''s own client_id is saved');
select throws_ok(
  $$update public.isolation_probe set client_id = 'b0000000-0000-4000-8000-00000000000b' where note = 'filled by the database'$$,
  '42501', 'A record can''t be moved to another business.',
  'A''s tech can''t move a row to B');
select throws_ok(
  $$update public.users set client_id = 'b0000000-0000-4000-8000-00000000000b' where id = 'a0000000-0000-4000-8000-0000000000a2'$$,
  '42501', 'A record can''t be moved to another business.',
  'A''s tech can''t move themself to B');
select pg_temp.sign_out();

select pg_temp.sign_in('b0000000-0000-4000-8000-0000000000b2');
select is(pg_temp.add_probe('filled for B'), 'b0000000-0000-4000-8000-00000000000b'::uuid,
          'a row added with no client_id is saved under the signed-in user''s business (B)');
select pg_temp.sign_out();

-- Our side can't move a row either.
select throws_ok(
  $$update public.isolation_probe set client_id = 'b0000000-0000-4000-8000-00000000000b' where note = 'A row'$$,
  '42501', 'A record can''t be moved to another business.',
  'our side (postgres) can''t move a row to another business');

-- ---------------------------------------------------------------- file storage (photo folder)

-- Every bucket in storage.buckets is checked, so buckets added later are covered too. A file
-- belongs to the business named by its first folder: <client_id>/... (jobs: job-photos,
-- <client_id>/<job_id>/<id>.jpg). The test puts its own files in every bucket (as postgres), one
-- per fake shop plus one outside any business folder, so it doesn't need seeded photos.
-- Listing a folder (the Storage API's list) runs on the same row rules as reading, so the read
-- checks cover it. Deletes: the Storage API sets storage.allow_delete_query before deleting, and
-- anyone can set it; it is a guard against mistakes, not a wall. So the delete checks set it too
-- and rely on the row rules alone.

select ok(exists (select 1 from storage.buckets where id = 'job-photos'),
          'the job-photos bucket exists (jobs, Phase 2 slice (i))');

select ok(not b.public, format('storage bucket %s is private (a public bucket has no wall)', b.id))
from storage.buckets b order by b.id;

create temp table storage_probe_files as
select b.id as bucket, f.client, f.name
from storage.buckets b
cross join lateral (values
  ('d1000000-0000-4000-8000-000000000000'::uuid,
   'd1000000-0000-4000-8000-000000000000/isolation-probe/grand-river.jpg'),
  ('d2000000-0000-4000-8000-000000000000'::uuid,
   'd2000000-0000-4000-8000-000000000000/isolation-probe/other-shop.jpg'),
  (null::uuid, 'isolation-probe-no-business.jpg')) f(client, name);
-- People can't read storage.buckets, so the checks below take the bucket list from here.
grant select on storage_probe_files to public;
insert into storage.objects (bucket_id, name) select bucket, name from storage_probe_files;

-- Files per bucket and first folder (run as postgres, which sees every file).
create function pg_temp.file_counts() returns table (bucket text, folder text, n bigint)
language sql as $$
  select o.bucket_id, coalesce((storage.foldername(o.name))[1], '(none)'), count(*)
  from storage.objects o group by 1, 2;
$$;
create temp table file_counts_before as select * from pg_temp.file_counts();
grant select on file_counts_before to public;

-- The wall in storage, from the signed-in user's side, for every bucket.
create function pg_temp.storage_wall_checks(me uuid, other uuid, who text) returns setof text
language plpgsql as $$
declare
  b text;
  n bigint;
begin
  perform set_config('storage.allow_delete_query', 'true', true);
  for b in select distinct p.bucket from storage_probe_files p order by 1 loop
    select count(*) into n from storage.objects o
    where o.bucket_id = b and (storage.foldername(o.name))[1] is distinct from me::text;
    return next is(n, 0::bigint,
      format('storage %s: %s reads (and lists) no file outside its own business''s folder', b, who));

    update storage.objects o set metadata = o.metadata
    where o.bucket_id = b and (storage.foldername(o.name))[1] is distinct from me::text;
    get diagnostics n = row_count;
    return next is(n, 0::bigint, format('storage %s: %s changes no file outside its own folder', b, who));

    delete from storage.objects o
    where o.bucket_id = b and (storage.foldername(o.name))[1] is distinct from me::text;
    get diagnostics n = row_count;
    return next is(n, 0::bigint, format('storage %s: %s deletes no file outside its own folder', b, who));

    return next throws_ok(
      format('insert into storage.objects (bucket_id, name) values (%L, %L)',
             b, other::text || '/isolation-probe/sneaky.jpg'),
      '42501', null,
      format('storage %s: %s can''t add a file under another business''s folder', b, who));

    return next throws_ok(
      format('insert into storage.objects (bucket_id, name) values (%L, %L)', b, 'sneaky-no-folder.jpg'),
      '42501', null,
      format('storage %s: %s can''t add a file outside any business folder', b, who));

    -- Moving its own file into the other folder (a rename): refused (42501) or nothing changed
    -- (a bucket with no change rule at all, like job-photos, changes 0 rows). Both are safe.
    begin
      execute format('update storage.objects set name = %L where bucket_id = %L and name like %L',
                     other::text || '/isolation-probe/moved.jpg', b, me::text || '/isolation-probe/%');
      get diagnostics n = row_count;
    exception when insufficient_privilege then
      n := 0;
    end;
    return next is(n, 0::bigint,
      format('storage %s: %s can''t move its own file into another business''s folder', b, who));
  end loop;
  perform set_config('storage.allow_delete_query', '', true);
end $$;

-- No file in any bucket is visible, and none can be added.
create function pg_temp.storage_sees_nothing(who text) returns setof text language plpgsql as $$
declare
  b text;
  n bigint;
begin
  for b in select distinct p.bucket from storage_probe_files p order by 1 loop
    select count(*) into n from storage.objects o where o.bucket_id = b;
    return next is(n, 0::bigint, format('storage %s: %s reads 0 files', b, who));
    return next throws_ok(
      format('insert into storage.objects (bucket_id, name) values (%L, %L)',
             b, 'd1000000-0000-4000-8000-000000000000/isolation-probe/sneaky.jpg'),
      '42501', null, format('storage %s: %s can''t add a file', b, who));
  end loop;
end $$;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select pg_temp.storage_wall_checks('d1000000-0000-4000-8000-000000000000',
                                   'd2000000-0000-4000-8000-000000000000', 'Grand River''s admin');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select pg_temp.storage_wall_checks('d1000000-0000-4000-8000-000000000000',
                                   'd2000000-0000-4000-8000-000000000000', 'Grand River''s tech');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select pg_temp.storage_wall_checks('d2000000-0000-4000-8000-000000000000',
                                   'd1000000-0000-4000-8000-000000000000', 'Other Shop''s admin');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select pg_temp.storage_wall_checks('d2000000-0000-4000-8000-000000000000',
                                   'd1000000-0000-4000-8000-000000000000', 'Other Shop''s tech');
select pg_temp.sign_out();

select pg_temp.sign_in_anon();
select pg_temp.storage_sees_nothing('anonymous');
select pg_temp.sign_out();
select pg_temp.sign_in('c0000000-0000-4000-8000-0000000000c1');
select pg_temp.storage_sees_nothing('a user with no users row');
select pg_temp.sign_out();
select pg_temp.sign_in('a0000000-0000-4000-8000-0000000000a3');
select pg_temp.storage_sees_nothing('a disabled user');
select pg_temp.sign_out();

select results_eq(
  'select bucket, folder, n from pg_temp.file_counts() order by 1, 2',
  'select bucket, folder, n from file_counts_before order by 1, 2',
  'Files per bucket and business folder are unchanged after every refused attempt');

-- job-photos from the inside: a person reads and adds in their own folder, and can't delete,
-- not even their own file (Grand River's tech, then Other Shop's admin). The expected counts come
-- from file_counts_before, so they hold whether or not the seed's photo files are uploaded
-- (tools/seed_photo_files.py): this test's own file, plus any the seed has.
create function pg_temp.photos_before(client text) returns bigint language sql as $$
  select coalesce(sum(n), 0)::bigint from file_counts_before
  where bucket = 'job-photos' and (client is null or folder = client);
$$;
select ok(pg_temp.photos_before('d1000000-0000-4000-8000-000000000000') >= 1
          and pg_temp.photos_before('d2000000-0000-4000-8000-000000000000') >= 1,
          'job-photos: both shops have a file to read (the checks below aren''t empty)');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is((select count(*) from storage.objects
           where bucket_id = 'job-photos' and name like 'd1000000-0000-4000-8000-000000000000/%'),
          pg_temp.photos_before('d1000000-0000-4000-8000-000000000000'),
          'job-photos: Grand River''s tech reads Grand River''s files (the wall isn''t just "see nothing")');
select lives_ok(
  $$insert into storage.objects (bucket_id, name)
    values ('job-photos', 'd1000000-0000-4000-8000-000000000000/isolation-probe/new.jpg')$$,
  'job-photos: Grand River''s tech adds a file under Grand River''s folder');
select set_config('storage.allow_delete_query', 'true', true);
delete from storage.objects where bucket_id = 'job-photos';
select set_config('storage.allow_delete_query', '', true);
select pg_temp.sign_out();
select is((select count(*) from storage.objects
           where bucket_id = 'job-photos' and name like 'd1000000-0000-4000-8000-000000000000/%'),
          pg_temp.photos_before('d1000000-0000-4000-8000-000000000000') + 1,
          'job-photos: Grand River''s tech deleted nothing, not even its own files');

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from storage.objects
           where bucket_id = 'job-photos' and name like 'd2000000-0000-4000-8000-000000000000/%'),
          pg_temp.photos_before('d2000000-0000-4000-8000-000000000000'),
          'job-photos: Other Shop''s admin reads Other Shop''s files');
select set_config('storage.allow_delete_query', 'true', true);
delete from storage.objects where bucket_id = 'job-photos';
select set_config('storage.allow_delete_query', '', true);
select pg_temp.sign_out();
select is((select count(*) from storage.objects where bucket_id = 'job-photos'),
          pg_temp.photos_before(null) + 1,
          'job-photos: Other Shop''s admin deleted nothing (admins can''t delete photos either)');

select * from finish();
rollback;
