-- A business that isn't active (suspended or closed) is locked out at the client wall, including
-- people already signed in; our side and other businesses are not affected; setting it active
-- again gives everything back. Also foundation_my_status(), which tells the app why.
--
-- Makes its own businesses inside the test (no seed needed); rolled back.
--   L = "Lockout Test L": l1 admin (owner code), l2 tech, l3 tech (disabled)
--   M = "Lockout Test M": m1 admin
-- Every client table is found from the catalog, so later modules' tables are covered.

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

create function pg_temp.sign_in_service() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text, status text)
returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, status);
$$;

create function pg_temp.client_tables() returns setof regclass language sql as $$
  select c.oid::regclass
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p')
    and exists (select 1 from pg_attribute a
                where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
  order by c.oid::regclass::text;
$$;

-- What the caller can see: rows per client table, plus their clients row.
create function pg_temp.visible_counts() returns table (tbl text, n bigint) language plpgsql as $$
declare t regclass;
begin
  for t in select * from pg_temp.client_tables() loop
    return query execute format('select %L::text, count(*) from %s', t::text, t);
  end loop;
  return query select 'public.clients'::text, count(*) from public.clients;
end $$;

-- What our side sees of one business: its rows per client table, plus its clients row. Run as
-- postgres (no row rules), so it's the truth to compare the signed-in caller against.
create function pg_temp.business_counts(client uuid) returns table (tbl text, n bigint) language plpgsql as $$
declare t regclass;
begin
  for t in select * from pg_temp.client_tables() loop
    return query execute format('select %L::text, count(*) from %s where client_id = %L', t::text, t, client);
  end loop;
  return query select 'public.clients'::text, count(*) from public.clients where id = client;
end $$;

create temp table seen (who text, phase text, tbl text, n bigint);
grant all on seen to public;

create function pg_temp.record(who text, phase text) returns void language sql as $$
  insert into seen select who, phase, tbl, n from pg_temp.visible_counts();
$$;

-- Every write the locked-out caller tries is refused or changes nothing.
create function pg_temp.write_checks(me uuid, label text) returns setof text language plpgsql as $$
declare
  t regclass;
  n bigint;
begin
  for t in select * from pg_temp.client_tables() loop
    return next throws_ok(format('insert into %s (client_id) values (%L)', t, me), '42501', null,
                          format('%s: %s can''t add a row with their own client_id', t, label));
    -- A refusal (an error) also means nothing changed: count it as 0 rows.
    begin
      execute format('update %s set client_id = client_id where client_id = %L', t, me);
      get diagnostics n = row_count;
    exception when others then n := 0;
    end;
    return next is(n, 0::bigint, format('%s: %s changes 0 rows', t, label));
    begin
      execute format('delete from %s where client_id = %L', t, me);
      get diagnostics n = row_count;
    exception when others then n := 0;
    end;
    return next is(n, 0::bigint, format('%s: %s deletes 0 rows', t, label));
  end loop;
  return next throws_ok('insert into public.lockout_probe (note) values (''new'')', '42501', null,
                        format('public.lockout_probe: %s can''t add a row with no client_id', label));
  begin
    update public.clients set name = name;
    get diagnostics n = row_count;
  exception when others then n := 0;
  end;
  return next is(n, 0::bigint, format('public.clients: %s changes 0 rows', label));
end $$;

-- ---------------------------------------------------------------- test businesses

insert into public.clients (id, name, plan_code) values
  ('60000000-0000-4000-8000-000000000000', 'Lockout Test L', 'team_5'),
  ('61000000-0000-4000-8000-000000000000', 'Lockout Test M', 'solo');
select pg_temp.make_user('60000000-0000-4000-8000-000000000001', '60000000-0000-4000-8000-000000000000',
                         'admin@lockout-l.test', 'Lee Admin', 'owner', 'active');
select pg_temp.make_user('60000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000000',
                         'tech@lockout-l.test', 'Lou Tech', 'tech', 'active');
select pg_temp.make_user('60000000-0000-4000-8000-000000000003', '60000000-0000-4000-8000-000000000000',
                         'gone@lockout-l.test', 'Lyn Gone', 'tech', 'disabled');
select pg_temp.make_user('61000000-0000-4000-8000-000000000001', '61000000-0000-4000-8000-000000000000',
                         'admin@lockout-m.test', 'Max Admin', 'owner', 'active');
select pg_temp.make_user('62000000-0000-4000-8000-000000000001', '61000000-0000-4000-8000-000000000000',
                         'invited@lockout-m.test', 'Mo Invited', 'tech', 'invited');

create table public.lockout_probe (
  id        bigint generated always as identity primary key,
  client_id uuid not null references public.clients (id),
  note      text
);
select public.foundation_protect_table('public.lockout_probe');
insert into public.lockout_probe (client_id, note) values
  ('60000000-0000-4000-8000-000000000000', 'L row'),
  ('61000000-0000-4000-8000-000000000000', 'M row');
-- client_modules rows for both businesses (our side turns modules on), so that table has rows too.
select public.foundation_turn_module_on('60000000-0000-4000-8000-000000000000', 'inventory');
select public.foundation_turn_module_on('61000000-0000-4000-8000-000000000000', 'reports');

-- ---------------------------------------------------------------- foundation_my_status, all active

select pg_temp.sign_in('60000000-0000-4000-8000-000000000002');
select is(public.foundation_my_status(), 'active', 'my_status: an active person in an active business');
select pg_temp.record('L tech', 'active');
select pg_temp.sign_out();
-- The admin too: only admins and office read the audit log (2026-12-10), so the audit checks below use L's admin.
select pg_temp.sign_in('60000000-0000-4000-8000-000000000001');
select pg_temp.record('L admin', 'active');
select pg_temp.sign_out();
select pg_temp.sign_in('60000000-0000-4000-8000-000000000003');
select is(public.foundation_my_status(), 'disabled', 'my_status: a disabled person');
select pg_temp.sign_out();
select pg_temp.sign_in('62000000-0000-4000-8000-000000000001');
select is(public.foundation_my_status(), 'active', 'my_status: an invited person (can use the app)');
select pg_temp.sign_out();
select pg_temp.sign_in('61000000-0000-4000-8000-000000000001');
select pg_temp.record('M admin', 'active');
select pg_temp.sign_out();
select is(public.foundation_my_status(), null, 'my_status: nobody signed in gets nothing');

-- Only the tables where L has rows (as our side sees them): other modules' tables may have none
-- for L. Foundation's own always do. The lock-out checks below still cover every client table.
insert into seen select 'our side', 'active', tbl, n from pg_temp.business_counts('60000000-0000-4000-8000-000000000000');
select ok((select count(*) from seen where who = 'our side' and n > 0
             and tbl in ('users', 'client_modules', 'lockout_probe', 'public.clients')) = 4
          and not exists (select 1 from seen o where o.who = 'our side' and o.n > 0
                          and o.tbl <> 'audit_log'  -- techs read no audit rows (2026-12-10); checked below
                          and not exists (select 1 from seen s where s.who = 'L tech' and s.phase = 'active'
                                                                 and s.tbl = o.tbl and s.n > 0)),
          'before: L''s tech sees rows in every client table where L has rows (but audit_log), and their business');
select ok((select n from seen where who = 'our side' and tbl = 'audit_log') > 0
          and coalesce((select n from seen where who = 'L tech' and phase = 'active' and tbl = 'audit_log'), 0) = 0
          and (select n from seen where who = 'L admin' and phase = 'active' and tbl = 'audit_log') > 0,
          'before: L has audit rows; L''s admin reads them, L''s tech reads none');

-- ---------------------------------------------------------------- suspended, then closed

create function pg_temp.lockout_round(new_status text) returns setof text language plpgsql as $$
declare n bigint;
begin
  update public.clients set status = new_status where id = '60000000-0000-4000-8000-000000000000';

  -- L's tech is still signed in (same session token), and sees nothing.
  perform pg_temp.sign_in('60000000-0000-4000-8000-000000000002');
  return next is(public.foundation_current_client_id(), null::uuid,
                 format('%s: L''s tech has no client', new_status));
  return next is(public.foundation_my_status(), 'client_not_active',
                 format('%s: my_status says client_not_active', new_status));
  perform pg_temp.record('L tech', new_status);
  return query select * from pg_temp.write_checks('60000000-0000-4000-8000-000000000000',
                                                  format('L''s tech (%s)', new_status));
  perform pg_temp.sign_out();

  perform pg_temp.sign_in('60000000-0000-4000-8000-000000000001');
  return next is(public.foundation_my_status(), 'client_not_active',
                 format('%s: my_status says client_not_active to L''s admin too', new_status));
  perform pg_temp.record('L admin', new_status);
  update public.users set role = 'office' where id = '60000000-0000-4000-8000-000000000002';
  get diagnostics n = row_count;
  return next is(n, 0::bigint, format('%s: L''s admin changes no role (0 rows)', new_status));
  perform pg_temp.sign_out();

  perform pg_temp.sign_in('60000000-0000-4000-8000-000000000003');
  return next is(public.foundation_my_status(), 'disabled',
                 format('%s: a disabled person is still told disabled', new_status));
  perform pg_temp.sign_out();

  perform pg_temp.sign_in('61000000-0000-4000-8000-000000000001');
  perform pg_temp.record('M admin', new_status);
  return next is(public.foundation_my_status(), 'active',
                 format('%s: M''s admin is unaffected', new_status));
  perform pg_temp.sign_out();

  perform pg_temp.sign_in_service();
  select count(*) into n from public.lockout_probe where client_id = '60000000-0000-4000-8000-000000000000';
  return next is(n, 1::bigint, format('%s: our side (service key) still sees L''s rows', new_status));
  perform pg_temp.sign_out();

  update public.clients set status = 'active' where id = '60000000-0000-4000-8000-000000000000';
  perform pg_temp.sign_in('60000000-0000-4000-8000-000000000002');
  perform pg_temp.record('L tech', 'back after ' || new_status);
  return next is(public.foundation_my_status(), 'active',
                 format('active again after %s: my_status says active', new_status));
  perform pg_temp.sign_out();
  perform pg_temp.sign_in('60000000-0000-4000-8000-000000000001');
  perform pg_temp.record('L admin', 'back after ' || new_status);
  perform pg_temp.sign_out();
end $$;

select pg_temp.lockout_round('suspended');
select pg_temp.lockout_round('closed');

select is((select count(*) from seen where who = 'L tech' and phase = 'suspended' and n <> 0), 0::bigint,
          'suspended: L''s tech reads 0 rows from every client table and clients');
select is((select count(*) from seen where who = 'L admin' and phase = 'suspended' and n <> 0), 0::bigint,
          'suspended: L''s admin reads 0 rows too');
select is((select count(*) from seen where who = 'L tech' and phase = 'closed' and n <> 0), 0::bigint,
          'closed: L''s tech reads 0 rows from every client table and clients');
-- audit_log is compared on its own: each status change (to suspended or closed, and back to
-- active) is itself audited, so it gains 2 rows per round.
select results_eq($$select tbl, n from seen where who = 'L tech' and phase = 'back after suspended'
                    and tbl <> 'audit_log' order by tbl$$,
                  $$select tbl, n from seen where who = 'L tech' and phase = 'active'
                    and tbl <> 'audit_log' order by tbl$$,
                  'active again after suspended: every row is back');
select results_eq($$select tbl, n from seen where who = 'L tech' and phase = 'back after closed'
                    and tbl <> 'audit_log' order by tbl$$,
                  $$select tbl, n from seen where who = 'L tech' and phase = 'active'
                    and tbl <> 'audit_log' order by tbl$$,
                  'active again after closed: every row is back');
select is((select n from seen where who = 'L admin' and phase = 'back after suspended' and tbl = 'audit_log'),
          (select n + 2 from seen where who = 'L admin' and phase = 'active' and tbl = 'audit_log'),
          'active again after suspended: the audit log is back for L''s admin, plus the 2 status changes');
select is((select n from seen where who = 'L admin' and phase = 'back after closed' and tbl = 'audit_log'),
          (select n + 4 from seen where who = 'L admin' and phase = 'active' and tbl = 'audit_log'),
          'active again after closed: the audit log is back for L''s admin, plus the 4 status changes');
select results_eq($$select tbl, n from seen where who = 'M admin' and phase = 'suspended' order by tbl$$,
                  $$select tbl, n from seen where who = 'M admin' and phase = 'active' order by tbl$$,
                  'suspended: the other business sees exactly what it saw before');
select results_eq($$select tbl, n from seen where who = 'M admin' and phase = 'closed' order by tbl$$,
                  $$select tbl, n from seen where who = 'M admin' and phase = 'active' order by tbl$$,
                  'closed: the other business sees exactly what it saw before');
select is((select count(*) from public.lockout_probe), 2::bigint, 'nothing was added or deleted by the locked-out tries');
select is((select role from public.users where id = '60000000-0000-4000-8000-000000000002'), 'tech',
          'no locked-out change was saved');

select * from finish();
rollback;
