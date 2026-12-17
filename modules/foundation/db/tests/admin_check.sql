-- One admin check (outside audit C10): foundation_caller_is_owner() is a thin wrapper of
-- foundation_caller_is_admin(), so both give the same answer for every caller.
-- foundation_client_is_owner(auth_id) stays separate on purpose (our side only, no JWT; see MODULE.md).
--
-- Uses the seed (Dana admin, Priya office, Tom tech; Olive admin of Other Shop) plus a suspended
-- business and a disabled admin made here. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.as_person(uid uuid) returns text language plpgsql as $$
declare a boolean; o boolean;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  a := public.foundation_caller_is_admin();
  o := public.foundation_caller_is_owner();
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return 'admin ' || a::text || ', owner ' || o::text;
end $$;

-- A suspended business with an active admin, and a disabled admin in Grand River.
insert into public.clients (id, name, plan_code, status) values
  ('ca100000-0000-4000-8000-000000000000', 'C10 Suspended', 'solo', 'suspended');
insert into auth.users (id, instance_id, aud, role, email) values
  ('ca100000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin@c10-suspended.test'),
  ('ca100000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'gone-admin@c10.test');
insert into public.users (id, client_id, full_name, email, role, status) values
  ('ca100000-0000-4000-8000-000000000001', 'ca100000-0000-4000-8000-000000000000', 'Sus Admin', 'admin@c10-suspended.test', 'owner', 'active'),
  ('ca100000-0000-4000-8000-000000000002', 'd1000000-0000-4000-8000-000000000000', 'Gone Admin', 'gone-admin@c10.test', 'owner', 'disabled');

select is(pg_temp.as_person('d1000000-0000-4000-8000-000000000001'), 'admin true, owner true',   'Dana (admin): both checks say yes');
select is(pg_temp.as_person('d2000000-0000-4000-8000-000000000001'), 'admin true, owner true',   'Olive (admin of Other Shop): both say yes');
select is(pg_temp.as_person('d1000000-0000-4000-8000-000000000002'), 'admin false, owner false', 'Priya (office): both say no');
select is(pg_temp.as_person('d1000000-0000-4000-8000-000000000005'), 'admin false, owner false', 'Tom (tech): both say no');
select is(pg_temp.as_person('ca100000-0000-4000-8000-000000000001'), 'admin false, owner false',
          'an admin of a suspended business: both say no (the owner check now asks about the business itself)');
select is(pg_temp.as_person('ca100000-0000-4000-8000-000000000002'), 'admin false, owner false', 'a disabled admin: both say no');
select is(pg_temp.as_person('c0000000-0000-4000-8000-0000000000c9'), 'admin false, owner false', 'someone with no person row: both say no');

-- The wrapper really is a wrapper: its body only asks foundation_caller_is_admin().
select matches(
  (select regexp_replace(prosrc, '\s+', ' ', 'g') from pg_proc
   where oid = 'public.foundation_caller_is_owner()'::regprocedure),
  '^ ?select public\.foundation_caller_is_admin\(\) ?$',
  'foundation_caller_is_owner() only calls foundation_caller_is_admin()');

-- The separate one stays our side only.
select is(has_function_privilege('authenticated', 'public.foundation_client_is_owner(uuid)', 'execute'), false,
          'foundation_client_is_owner(auth_id) is not open to signed-in people');

select * from finish();
rollback;
