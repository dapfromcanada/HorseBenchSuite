-- The audit log: changes to clients and users are written to it, and it is add-only.
--
-- Makes its own two businesses inside the test (no seed needed); everything is rolled back.
--   F = "Audit Test F": f1 owner, f2 tech.   G = "Audit Test G": g1 owner.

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

-- ---------------------------------------------------------------- the test businesses

insert into public.clients (id, name, plan_code) values
  ('f0000000-0000-4000-8000-00000000000f', 'Audit Test F', 'team_5'),
  ('e0000000-0000-4000-8000-00000000000e', 'Audit Test G', 'solo');
select pg_temp.make_user('f0000000-0000-4000-8000-0000000000f1', 'f0000000-0000-4000-8000-00000000000f',
                         'owner@audit-f.test', 'Fay Owner', 'owner', 'active');
select pg_temp.make_user('f0000000-0000-4000-8000-0000000000f2', 'f0000000-0000-4000-8000-00000000000f',
                         'tech@audit-f.test', 'Finn Tech', 'tech', 'active');
select pg_temp.make_user('e0000000-0000-4000-8000-0000000000e1', 'e0000000-0000-4000-8000-00000000000e',
                         'owner@audit-g.test', 'Gil Owner', 'owner', 'active');

-- ---------------------------------------------------------------- what gets written

select results_eq(
  $$select table_name, action, row_id from public.audit_log
    where client_id = 'f0000000-0000-4000-8000-00000000000f' order by id$$,
  $$values ('clients', 'insert', 'f0000000-0000-4000-8000-00000000000f'),
           ('users',   'insert', 'f0000000-0000-4000-8000-0000000000f1'),
           ('users',   'insert', 'f0000000-0000-4000-8000-0000000000f2')$$,
  'adding a business and its users writes one audit row each');

select pg_temp.sign_in('f0000000-0000-4000-8000-0000000000f1');
update public.users set role = 'office' where id = 'f0000000-0000-4000-8000-0000000000f2';
update public.users set full_name = full_name where id = 'f0000000-0000-4000-8000-0000000000f2';
update public.clients set name = 'Audit Test F Ltd.';
select pg_temp.sign_out();

select is(
  (select count(*) from public.audit_log
   where table_name = 'users' and row_id = 'f0000000-0000-4000-8000-0000000000f2' and action = 'update'),
  1::bigint,
  'a role change writes exactly one audit row (a change that changes nothing writes none)');
select results_eq(
  $$select client_id, actor_user_id, changes -> 'old' ->> 'role', changes -> 'new' ->> 'role'
    from public.audit_log
    where table_name = 'users' and row_id = 'f0000000-0000-4000-8000-0000000000f2' and action = 'update'$$,
  $$values ('f0000000-0000-4000-8000-00000000000f'::uuid, 'f0000000-0000-4000-8000-0000000000f1'::uuid,
            'tech', 'office')$$,
  'the role change row says which business, who did it, and the old and new role');
select results_eq(
  $$select client_id, changes -> 'new' ->> 'name' from public.audit_log
    where table_name = 'clients' and action = 'update'
      and row_id = 'f0000000-0000-4000-8000-00000000000f'$$,
  $$values ('f0000000-0000-4000-8000-00000000000f'::uuid, 'Audit Test F Ltd.')$$,
  'a business settings change writes one audit row under that business');

-- ---------------------------------------------------------------- add-only, through the app

select pg_temp.sign_in('f0000000-0000-4000-8000-0000000000f1');
select ok((select count(*) from public.audit_log) >= 5, 'an owner can read their business''s audit log');
select throws_ok($$update public.audit_log set table_name = 'nothing to see'$$,
                 '42501', 'The audit log can''t be changed.', 'an owner can''t edit the audit log');
select throws_ok($$delete from public.audit_log$$,
                 '42501', 'The audit log can''t be changed.', 'an owner can''t delete from the audit log');
select throws_ok($$insert into public.audit_log (table_name, action, changes) values ('users', 'update', '{}')$$,
                 '42501', 'The audit log is written by the database only.', 'an owner can''t add a made-up audit row');
select throws_ok($$truncate public.audit_log$$, '42501', null, 'an owner can''t empty the audit log');
select pg_temp.sign_out();

select pg_temp.sign_in('e0000000-0000-4000-8000-0000000000e1');
select is((select count(*) from public.audit_log where client_id = 'f0000000-0000-4000-8000-00000000000f'),
          0::bigint, 'another business''s owner reads none of F''s audit rows');
select ok((select count(*) from public.audit_log) > 0, '... but does read their own');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- add-only, for our side too

select throws_ok($$update public.audit_log set table_name = 'x'$$,
                 '42501', 'The audit log can''t be changed.', 'our side can''t edit the audit log');
select throws_ok($$delete from public.audit_log$$,
                 '42501', 'The audit log can''t be changed.', 'our side can''t delete from the audit log');
select throws_ok($$truncate public.audit_log$$,
                 '42501', 'The audit log can''t be changed.', 'our side can''t empty the audit log');

select * from finish();
rollback;
