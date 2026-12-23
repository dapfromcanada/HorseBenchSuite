-- Our side from the request, not from current_user (AUDIT_LOG P5-3, overseer approved 2026-12-23).
-- Inside a security definer function current_user is the function's owner, so a check on
-- current_user alone counted every definer call as "our side", even one run for Tom or Olive.
-- "Our side" and the five guards now ask the request: an app request is current_user anon or
-- authenticated, OR a request.jwt.claims role that isn't service_role (unknown roles count as app:
-- fail closed). No claims at all (migrations, seed, the Auth server) and the service key stay ours.
--
-- pg_temp.via_definer(sql) runs a statement inside a security definer function (owner postgres),
-- the way any module's definer function would, then undoes it. Returns 'ok' or "<sqlstate> <message>".
-- Uses the seed: Grand River d1..000 (Dana d1..01 admin, Sofia d1..04, Tom d1..05, Mei d1..07),
-- Other Shop d2..000 (Olive d2..01 admin, Otto d2..02). Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select plan(54);

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.service_key() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  execute 'set local role service_role';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
-- Claims only, still postgres (what a definer function sees for an app user).
create function pg_temp.claims(c text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', c, true);
end $$;

create function pg_temp.via_definer(stmt text) returns text
language plpgsql security definer set search_path = '' as $$
begin
  execute stmt;
  raise exception 'undo' using errcode = 'HB000';
exception
  when sqlstate 'HB000' then return 'ok';
  when others then return sqlstate || ' ' || sqlerrm;
end $$;
create function pg_temp.value_via_definer(stmt text) returns text
language plpgsql security definer set search_path = '' as $$
declare v text;
begin
  execute stmt into v;
  return v;
exception
  when others then return sqlstate || ' ' || sqlerrm;
end $$;
grant execute on function pg_temp.via_definer(text), pg_temp.value_via_definer(text) to public;

-- ---------------------------------------------------------------- foundation_request_is_app()

select ok(not public.foundation_request_is_app(), 'postgres with no claims (migrations, seed) is not an app request');
select pg_temp.service_key();
select ok(not public.foundation_request_is_app(), 'the service key is not an app request');
select pg_temp.sign_out();
select pg_temp.claims('{"sub":"d1000000-0000-4000-8000-000000000005","role":"authenticated"}');
select ok(public.foundation_request_is_app(), 'claims role authenticated is an app request, even when current_user is postgres');
select pg_temp.claims('{"role":"anon"}');
select ok(public.foundation_request_is_app(), 'claims role anon is an app request');
select pg_temp.claims('{"role":"supabase_admin"}');
select ok(public.foundation_request_is_app(), 'an unknown claims role counts as an app request (fail closed)');
select pg_temp.claims('{"sub":"d1000000-0000-4000-8000-000000000005"}');
select ok(public.foundation_request_is_app(), 'claims with no role count as an app request (fail closed)');
select pg_temp.sign_out();
set local role authenticated;
select ok(public.foundation_request_is_app(), 'current_user authenticated with no claims is an app request');
reset role;

-- ---------------------------------------------------------------- foundation_is_our_side()

select ok(public.foundation_is_our_side(), 'postgres, no claims: our side');
select is(pg_temp.value_via_definer('select public.foundation_is_our_side()'), 'true',
          'inside a definer function, no claims: our side');
select pg_temp.service_key();
select ok(public.foundation_is_our_side(), 'the service key: our side');
select is(pg_temp.value_via_definer('select public.foundation_is_our_side()'), 'true',
          'inside a definer function, service key: our side');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select ok(not public.foundation_is_our_side(), 'Tom: not our side');
select is(pg_temp.value_via_definer('select public.foundation_is_our_side()'), 'false',
          'Tom, inside a definer function: not our side (was true)');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.value_via_definer('select public.foundation_is_our_side()'), 'false',
          'Olive, inside a definer function: not our side (was true)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- foundation_client_today from a definer

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.value_via_definer($$select public.foundation_client_today('d2000000-0000-4000-8000-000000000000')$$),
          '42501 This record belongs to another business.',
          'Tom, inside a definer function, can''t get another business''s today (finding #55)');
select is(pg_temp.value_via_definer($$select public.foundation_client_today('d1000000-0000-4000-8000-000000000000')$$),
          (select public.foundation_client_today('d1000000-0000-4000-8000-000000000000')::text),
          'Tom, inside a definer function, gets his own business''s today');
select is(pg_temp.value_via_definer('select public.foundation_client_today()'),
          (select public.foundation_client_today('d1000000-0000-4000-8000-000000000000')::text),
          'Tom, inside a definer function, the no-argument form gives his own business''s today');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.value_via_definer($$select public.foundation_client_today('d1000000-0000-4000-8000-000000000000')$$),
          '42501 This record belongs to another business.',
          'Olive, inside a definer function, can''t get Grand River''s today');
select pg_temp.sign_out();
select is(pg_temp.value_via_definer($$select public.foundation_client_today('d2000000-0000-4000-8000-000000000000')$$),
          (select public.foundation_client_today('d2000000-0000-4000-8000-000000000000')::text),
          'our side, inside a definer function, gets any business''s today');

-- ---------------------------------------------------------------- users: foundation_users_rules

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.via_definer($$insert into public.users (id, client_id, full_name, email, role, status)
            values (gen_random_uuid(), 'd1000000-0000-4000-8000-000000000000', 'Nobody', 'nobody@example.com', 'tech', 'invited')$$),
          '42501 New people are added with an invite.',
          'Tom, inside a definer function, can''t add a person');
select is(pg_temp.via_definer($$update public.users set role = 'owner' where id = 'd1000000-0000-4000-8000-000000000004'$$),
          '42501 Only an admin can change this.',
          'Tom, inside a definer function, can''t change Sofia''s role');
select is(pg_temp.via_definer($$update public.users set role = 'owner' where id = 'd1000000-0000-4000-8000-000000000005'$$),
          '42501 Only an admin can change this.',
          'Tom, inside a definer function, can''t make himself an admin');
select is(pg_temp.via_definer($$update public.users set email = 'tom.new@example.com' where id = 'd1000000-0000-4000-8000-000000000005'$$),
          '42501 Only HorseBenchSuite can change this.',
          'Tom, inside a definer function, can''t change his own email');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.via_definer($$update public.users set role = 'tech' where id = 'd1000000-0000-4000-8000-000000000001'$$),
          '42501 This record belongs to another business.',
          'Olive (an admin), inside a definer function, can''t change a Grand River person''s role');
select is(pg_temp.via_definer($$update public.users set full_name = 'Renamed' where id = 'd1000000-0000-4000-8000-000000000004'$$),
          '42501 This record belongs to another business.',
          'Olive, inside a definer function, can''t rename a Grand River person');
select is(pg_temp.via_definer($$update public.users set role = 'office' where id = 'd2000000-0000-4000-8000-000000000002'$$),
          'ok', 'Olive, inside a definer function, can change Otto''s role (an admin, her own shop)');
select pg_temp.sign_out();
select is(pg_temp.via_definer($$update public.users set role = 'office' where id = 'd1000000-0000-4000-8000-000000000004'$$),
          'ok', 'our side, inside a definer function, can change a role');
select pg_temp.service_key();
select is(pg_temp.via_definer($$update public.users set email = 'sofia.new@example.com' where id = 'd1000000-0000-4000-8000-000000000004'$$),
          'ok', 'the service key, inside a definer function, can change an email');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- clients: foundation_clients_rules

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.via_definer($$update public.clients set name = 'Tom''s Shop' where id = 'd1000000-0000-4000-8000-000000000000'$$),
          '42501 Only an admin can change this.',
          'Tom, inside a definer function, can''t rename the business');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(pg_temp.via_definer($$update public.clients set plan_code = plan_code || 'x' where id = 'd1000000-0000-4000-8000-000000000000'$$),
          '42501 Only HorseBenchSuite can change this.',
          'Dana (an admin), inside a definer function, can''t change the plan');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.via_definer($$update public.clients set name = 'Taken' where id = 'd1000000-0000-4000-8000-000000000000'$$),
          '42501 This record belongs to another business.',
          'Olive (an admin), inside a definer function, can''t rename Grand River');
select is(pg_temp.via_definer($$insert into public.clients (name, time_zone, plan_code, status)
            select 'New', time_zone, plan_code, status from public.clients where id = 'd2000000-0000-4000-8000-000000000000'$$),
          '42501 New businesses are set up by HorseBenchSuite.',
          'Olive, inside a definer function, can''t add a business');
select is(pg_temp.via_definer($$update public.clients set name = 'Other Shop Renamed' where id = 'd2000000-0000-4000-8000-000000000000'$$),
          'ok', 'Olive, inside a definer function, can rename her own business');
select pg_temp.sign_out();
select is(pg_temp.via_definer($$update public.clients set plan_code = plan_code where id = 'd1000000-0000-4000-8000-000000000000'$$),
          'ok', 'our side, inside a definer function, can change a business');

-- ---------------------------------------------------------------- client_modules: foundation_client_modules_rules

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.via_definer($$insert into public.client_modules (client_id, module, is_on) values ('d2000000-0000-4000-8000-000000000000', 'inventory', true)$$),
          '42501 Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
          'Olive, inside a definer function, can''t turn on an add-on');
select is(pg_temp.via_definer($$update public.client_modules set is_on = is_on where client_id = 'd2000000-0000-4000-8000-000000000000'$$),
          '42501 Add-ons are turned on by HorseBenchSuite. Ask us to add it.',
          'Olive, inside a definer function, can''t change her modules');
select pg_temp.sign_out();
select is(pg_temp.via_definer($$update public.client_modules set is_on = is_on where client_id = 'd2000000-0000-4000-8000-000000000000'$$),
          'ok', 'our side, inside a definer function, can change modules');

-- ---------------------------------------------------------------- audit_log: foundation_audit_log_guard

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.via_definer($$insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
            values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'users', 'x', 'update', '{}')$$),
          '42501 The audit log is written by the database only.',
          'Tom, inside a definer function, can''t write the audit log');
select throws_ok($$insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
            values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'users', 'x', 'update', '{}')$$,
                 '42501', null, 'Tom''s direct insert into the audit log is still refused');
select pg_temp.sign_out();
select is(pg_temp.via_definer($$insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
            values ('d1000000-0000-4000-8000-000000000000', null, 'users', 'x', 'update', '{}')$$),
          'ok', 'our side, inside a definer function, can still add an audit row');

-- A real definer function for an admin still works, and its audit row is still written.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$select public.foundation_set_person_role('d1000000-0000-4000-8000-000000000004', 'office')$$,
                'Dana changes Sofia''s role with foundation_set_person_role (a definer function)');
select is(public.foundation_set_person_status('d1000000-0000-4000-8000-000000000007', 'disabled'), 'disabled',
          'Dana turns Mei off with foundation_set_person_status (a definer function)');
select pg_temp.sign_out();
select ok(exists (select 1 from public.audit_log a
                  where a.table_name = 'users' and a.row_id = 'd1000000-0000-4000-8000-000000000004'
                    and a.actor_user_id = 'd1000000-0000-4000-8000-000000000001' and a.action = 'update'
                    and a.changes::text like '%office%'),
          'the audit log has Dana''s change to Sofia (foundation_audit still writes for app requests)');

-- The client_id guard's one exception (an audit_log row from inside a trigger) never lets an app
-- request write a row naming another business. A security definer trigger on a test table writes
-- an audit row with whatever client_id it's given, the way foundation_audit would.
create temp table audit_probe (client_id uuid);
grant insert on audit_probe to authenticated;
create function pg_temp.audit_probe_writes() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
  values (new.client_id, auth.uid(), 'audit_probe', 'x', 'insert', '{}');
  return null;
end $$;
create trigger audit_probe_writes after insert on audit_probe
  for each row execute function pg_temp.audit_probe_writes();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok($$insert into audit_probe values ('d1000000-0000-4000-8000-000000000000')$$,
                 '42501', 'This record belongs to another business.',
                 'Olive: an audit row from inside a trigger naming Grand River is refused');
select lives_ok($$insert into audit_probe values ('d2000000-0000-4000-8000-000000000000')$$,
                'Olive: an audit row from inside a trigger naming her own shop is written');
select is(pg_temp.via_definer($$update public.users set full_name = 'Renamed' where id = 'd1000000-0000-4000-8000-000000000004'$$),
          '42501 This record belongs to another business.',
          'Olive, inside a definer function, still can''t touch a Grand River person');
select throws_ok($$insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
            values ('d2000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000001', 'users', 'x', 'update', '{}')$$,
                 '42501', null, 'Olive''s direct insert into the audit log naming her own shop is refused');
select throws_ok($$insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
            values ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000001', 'users', 'x', 'update', '{}')$$,
                 '42501', null, 'Olive''s direct insert into the audit log naming Grand River is refused');
select throws_ok($$insert into public.audit_log (actor_user_id, table_name, row_id, action, changes)
            values ('d2000000-0000-4000-8000-000000000001', 'users', 'x', 'update', '{}')$$,
                 '42501', null, 'Olive''s direct insert into the audit log with no client_id is refused');
select pg_temp.sign_out();
select is((select count(*)::int from public.audit_log
           where client_id = 'd1000000-0000-4000-8000-000000000000'
             and actor_user_id = 'd2000000-0000-4000-8000-000000000001'),
          0, 'no audit row anywhere names Grand River with Olive as the actor');

-- ---------------------------------------------------------------- foundation_client_id_guard

-- Tom turned off: he has no business, so a definer function inserting with Grand River named
-- outright is refused (before, current_user postgres let it through).
update public.users set status = 'disabled' where id = 'd1000000-0000-4000-8000-000000000005';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.via_definer($$insert into public.foundation_plan_overages (client_id, person_id, people_count, plan_max_people)
            values ('d1000000-0000-4000-8000-000000000000', null, 2, 1)$$),
          '42501 This record belongs to another business.',
          'turned-off Tom, inside a definer function, can''t add a row for Grand River');
select pg_temp.sign_out();
select is(pg_temp.via_definer($$insert into public.foundation_plan_overages (client_id, person_id, people_count, plan_max_people)
            values ('d1000000-0000-4000-8000-000000000000', null, 2, 1)$$),
          'ok', 'our side, inside a definer function, can add a row for any business');

-- ---------------------------------------------------------------- app users can't run within_plan

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select public.foundation_add_invited_user_within_plan(null::uuid, null::uuid, null::text, null::text, null::text)$$,
                 '42501', null, 'an admin can''t run foundation_add_invited_user_within_plan (5 arguments)');
select throws_ok($$select public.foundation_add_invited_user_within_plan(null::uuid, null::uuid, null::text, null::text, null::text, null::uuid)$$,
                 '42501', null, 'an admin can''t run foundation_add_invited_user_within_plan (6 arguments)');
select pg_temp.sign_out();

select * from finish();
rollback;
