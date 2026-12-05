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

-- Every client table and clients return 0 rows to the signed-in (or anonymous) caller.
create function pg_temp.sees_nothing(who text) returns setof text language plpgsql as $$
declare
  t regclass;
  n bigint;
begin
  for t in select * from pg_temp.client_tables() loop
    execute format('select count(*) from %s', t) into n;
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
select ok((select count(distinct client) from counts_before rc
           where rc.tbl = t::text
             and rc.client in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000')) = 2,
          format('%s has rows for both fake shops (so its wall checks have rows to check)', t))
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

select * from finish();
rollback;
