-- Slice 5.9 (Derek approved 2026-12-23): techs see names, names only.
-- foundation_person_name_v1 gives user_id and full_name for the people in the signed-in person's
-- own shop, and nothing else. A tech still reads only their own users row (own_only.sql, unchanged):
-- the view runs as its owner and filters on the caller's shop itself, as a security barrier.
-- Uses the seed: Grand River Dana d1..01, Priya d1..02 (office), Marcus d1..03, Sofia d1..04,
-- Tom d1..05 (techs); Other Shop Olive d2..01 (admin), Otto d2..02 (tech). Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select plan(27);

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

-- Each shop's people, read as postgres, for comparing.
create temp table shop_names as
  select client_id, id as user_id, full_name from public.users
  where client_id in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000');
grant select on shop_names to public;

-- What one signed-in person sees in the view, as text: "own N of M, other K".
create function pg_temp.sees(uid uuid) returns text language plpgsql as $$
declare mine uuid; own bigint; total bigint; other bigint;
begin
  select client_id into mine from public.users where id = uid;
  perform pg_temp.sign_in(uid);
  select count(*) filter (where s.client_id = mine), count(*) filter (where s.client_id is distinct from mine)
    into own, other
    from public.foundation_person_name_v1 v left join shop_names s on s.user_id = v.user_id;
  perform pg_temp.sign_out();
  select count(*) into total from shop_names where client_id = mine;
  return format('own %s of %s, other %s', own, total, other);
end $$;

-- ---------------------------------------------------------------- the view's shape

select has_view('public', 'foundation_person_name_v1', 'foundation_person_name_v1 exists');

select is((select array_agg(column_name::text order by ordinal_position) from information_schema.columns
           where table_schema = 'public' and table_name = 'foundation_person_name_v1'),
          array['user_id', 'full_name'],
          'the names view has only user_id and full_name (no email, phone, role or status)');

select ok(coalesce((select 'security_barrier=true' = any (c.reloptions) from pg_class c
                    where c.oid = 'public.foundation_person_name_v1'::regclass), false),
          'the names view is a security barrier (its shop filter always runs first)');

select ok((select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000') >= 8
          and (select count(*) from shop_names where client_id = 'd2000000-0000-4000-8000-000000000000') >= 2,
          'both shops have several people (so "own shop only" has others to hide)');

-- ---------------------------------------------------------------- each person: own shop, every name

select is(pg_temp.sees('d1000000-0000-4000-8000-000000000005'),
          format('own %s of %1$s, other 0', (select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000')),
          'Tom (Grand River tech) sees every Grand River name, and no other shop''s');
select is(pg_temp.sees('d1000000-0000-4000-8000-000000000003'),
          format('own %s of %1$s, other 0', (select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000')),
          'Marcus (Grand River tech) sees every Grand River name, and no other shop''s');
select is(pg_temp.sees('d1000000-0000-4000-8000-000000000002'),
          format('own %s of %1$s, other 0', (select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000')),
          'Priya (Grand River office) sees every Grand River name, and no other shop''s');
select is(pg_temp.sees('d2000000-0000-4000-8000-000000000001'),
          format('own %s of %1$s, other 0', (select count(*) from shop_names where client_id = 'd2000000-0000-4000-8000-000000000000')),
          'Olive (Other Shop admin) sees every Other Shop name, and none of Grand River''s');
select is(pg_temp.sees('d2000000-0000-4000-8000-000000000002'),
          format('own %s of %1$s, other 0', (select count(*) from shop_names where client_id = 'd2000000-0000-4000-8000-000000000000')),
          'Otto (Other Shop tech) sees every Other Shop name, and none of Grand River''s');

-- ---------------------------------------------------------------- the names are right

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');   -- Marcus
create temp table marcus_saw as select user_id, full_name from public.foundation_person_name_v1;
select pg_temp.sign_out();

select is((select full_name from marcus_saw where user_id = 'd1000000-0000-4000-8000-000000000004'), 'Sofia Duarte',
          'Marcus sees Sofia''s full name');
select is((select full_name from marcus_saw where user_id = 'd1000000-0000-4000-8000-000000000002'), 'Priya Raman',
          'Marcus sees Priya''s full name (an office person''s name too)');
select is_empty($$select 1 from marcus_saw m join shop_names s on s.user_id = m.user_id
                  where m.full_name is distinct from s.full_name$$,
                'every name Marcus sees is the person''s own full name');

-- ---------------------------------------------------------------- names only: a tech still can't read the rest

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');   -- Tom
select is((select count(*) from public.users), 1::bigint,
          'Tom still reads only his own users row (no one else''s email, role or status)');
select is((select count(*) from public.foundation_user_v1), 1::bigint,
          'Tom still reads only his own row in foundation_user_v1');
select throws_ok($$select email from public.foundation_person_name_v1$$, '42703', null,
                 'the names view has no email to ask for');
select throws_ok($$select role from public.foundation_person_name_v1$$, '42703', null,
                 'the names view has no role to ask for');
select throws_ok($$select status from public.foundation_person_name_v1$$, '42703', null,
                 'the names view has no status to ask for');
select throws_ok($$update public.foundation_person_name_v1 set full_name = 'Changed'
                   where user_id = 'd1000000-0000-4000-8000-000000000004'$$, '42501', null,
                 'Tom can''t change a name through the view');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the filter runs first

create temp table leaked (id uuid);
grant insert, select on leaked to public;
create function pg_temp.peek(id uuid) returns boolean language plpgsql volatile cost 0.0000001 as $$
begin
  insert into leaked values (id);
  return true;
end $$;
grant execute on function pg_temp.peek(uuid) to public;

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');   -- Otto, Other Shop tech
select count(*) from public.foundation_person_name_v1 where pg_temp.peek(user_id);
select pg_temp.sign_out();

select ok((select count(*) from leaked) > 0, 'Otto''s own filter function was run on his own shop''s names');
select is((select count(*) from leaked l join shop_names s on s.user_id = l.id
           where s.client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Otto''s own filter function is never shown a Grand River name');

-- ---------------------------------------------------------------- nobody signed in

select ok(not has_table_privilege('anon', 'public.foundation_person_name_v1', 'select'),
          'a visitor who isn''t signed in can''t read the names view');

select is((select count(*) from public.foundation_person_name_v1), 0::bigint,
          'our side with no signed-in person (postgres) sees no names: there is no shop to show');

-- ---------------------------------------------------------------- turned off or locked out: no names

update public.users set status = 'disabled' where id = 'd1000000-0000-4000-8000-000000000005';
select is(pg_temp.sees('d1000000-0000-4000-8000-000000000005'),
          format('own 0 of %s, other 0', (select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000')),
          'Tom, turned off but still holding a sign-in, reads no names');
select is(pg_temp.sees('d1000000-0000-4000-8000-000000000003'),
          format('own %s of %1$s, other 0', (select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000')),
          'Marcus, still on, reads every Grand River name (Tom''s name among them)');
update public.users set status = 'active' where id = 'd1000000-0000-4000-8000-000000000005';

update public.clients set status = 'suspended' where id = 'd1000000-0000-4000-8000-000000000000';
select is(pg_temp.sees('d1000000-0000-4000-8000-000000000002'),
          format('own 0 of %s, other 0', (select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000')),
          'Grand River suspended: Priya reads no names');
update public.clients set status = 'closed' where id = 'd1000000-0000-4000-8000-000000000000';
select is(pg_temp.sees('d1000000-0000-4000-8000-000000000005'),
          format('own 0 of %s, other 0', (select count(*) from shop_names where client_id = 'd1000000-0000-4000-8000-000000000000')),
          'Grand River closed: Tom reads no names');
update public.clients set status = 'active' where id = 'd1000000-0000-4000-8000-000000000000';
-- ---------------------------------------------------------------- the version

select is((select version from public.module_versions where module = 'foundation'), '0.17.2',
          'module_versions: foundation is 0.17.2 (0.12.0 the names view, 0.13.0 over the plan and Cancel invite, 0.14.0 our side from the request, 0.14.1 the overage claim, 0.14.2 audit rows follow permissions, 0.14.3 every change needs a person, 0.14.4 certification audit rows, 0.14.5 saved certification warnings, 0.14.6 add a person words, 0.15.0 the manuals permission, 0.16.0 the stations and manufacturing permissions, 0.17.0 a scan station adds its scans, 0.17.1 audit rules for the Phase 6 tables, 0.17.2 the station keys audit rule)');

select * from finish();
rollback;
