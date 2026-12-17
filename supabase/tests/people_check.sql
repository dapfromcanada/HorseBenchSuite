-- The check other modules call: people_missing_certifications(user_id, kind_ids, on_day)
-- (modules/people/SPEC.md, "Functions and views offered", "Tests: The check"). Its answers are
-- fixed: the known-answer steps 4a and 4b depend on them. Everything is rolled back.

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

-- ---------------------------------------------------------------- the fake shops' certifications


select is((select count(*) from public.person_certifications
           where client_id in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000')),
          16::bigint, 'the fake shops hold the 16 certifications from certifications.json');

-- The shop's own date (Grand River, in its time zone), read once as postgres. The seed dates
-- certifications from it (certifications.json day offsets), and the screens count from it too;
-- current_date is UTC and a day ahead in the evening in Toronto.
create temporary table shop as
  select (now() at time zone time_zone)::date as day from public.clients
  where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop to authenticated, service_role;
create function pg_temp.shop_day() returns date language sql stable as $$ select day from shop $$;
-- Kind ids by name, for Grand River (read as postgres, before signing in).
create function pg_temp.k(n text) returns uuid language sql as $$
  select id from public.certification_kinds
  where client_id = 'd1000000-0000-4000-8000-000000000000' and name = n
$$;
create temporary table ids as select
  pg_temp.k('Hydraulics repair') as hyd, pg_temp.k('Lockout/tagout') as lot,
  pg_temp.k('CNC lathe') as lathe, pg_temp.k('Welding') as weld,
  (select id from public.certification_kinds where client_id = 'd2000000-0000-4000-8000-000000000000'
     and name = 'Welding') as other_weld;
grant select on ids to authenticated, service_role;

-- A disabled and an invited person in Grand River, for not_active.
insert into auth.users (id, instance_id, aud, role, email) values
  ('c4000000-0000-4000-8000-0000000000c1', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'gone@grandriver.test'),
  ('c4000000-0000-4000-8000-0000000000c2', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'new@grandriver.test');
insert into public.users (id, client_id, full_name, email, role, status) values
  ('c4000000-0000-4000-8000-0000000000c1', 'd1000000-0000-4000-8000-000000000000', 'Gus Gone', 'gone@grandriver.test', 'tech', 'disabled'),
  ('c4000000-0000-4000-8000-0000000000c2', 'd1000000-0000-4000-8000-000000000000', 'Nina New', 'new@grandriver.test', 'tech', 'invited');
insert into public.person_certifications (client_id, user_id, kind_id, issued_on, expires_on)
select 'd1000000-0000-4000-8000-000000000000', 'c4000000-0000-4000-8000-0000000000c1', lot, pg_temp.shop_day() - 10, null from ids;

-- One problem list as text, for compact checks: "kind:problem:expires" rows in order.
create function pg_temp.check(who uuid, kinds uuid[], on_day date) returns text[] language sql as $$
  select coalesce(array_agg(coalesce(kind_name, '-') || ':' || problem || ':' || coalesce(expires_on::text, '-')), '{}')
  from public.people_missing_certifications(who, kinds, on_day)
$$;

-- ---------------------------------------------------------------- asked by the office (Priya)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');

-- Tom Kowalczyk: Hydraulics repair + Lockout/tagout (known-answer 4b and 4c).
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), pg_temp.shop_day() + 2),
          '{}'::text[], 'Tom, Hydraulics repair + Lockout/tagout, today + 2: no rows (certified)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), pg_temp.shop_day() + 10),
          array['Lockout/tagout:expired:' || (pg_temp.shop_day() + 7)::text],
          'Tom, today + 10: one row, Lockout/tagout, expired, expires today + 7');
select results_eq(
  format($$select kind_id, kind_name, problem, expires_on from public.people_missing_certifications(
            'd1000000-0000-4000-8000-000000000005', array[%L, %L]::uuid[], pg_temp.shop_day() + 10)$$,
         (select hyd from ids), (select lot from ids)),
  format($$values (%L::uuid, 'Lockout/tagout'::text, 'expired'::text, pg_temp.shop_day() + 7)$$, (select lot from ids)),
  'Tom, today + 10: the row carries the kind id, name, problem and expiry date');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), pg_temp.shop_day() + 7),
          '{}'::text[], 'the day of expiry itself is valid (Tom, today + 7)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[lot] from ids), pg_temp.shop_day() + 8),
          array['Lockout/tagout:expired:' || (pg_temp.shop_day() + 7)::text], 'the day after expiry is expired');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[lot] from ids), pg_temp.shop_day() - 1089),
          array['Lockout/tagout:not_yet_valid:' || (pg_temp.shop_day() + 7)::text],
          'a day before issued_on: not_yet_valid');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[lot] from ids), pg_temp.shop_day() - 1088),
          '{}'::text[], 'the issue day itself is valid');

-- Jordan Price holds nothing (known-answer 4a).
select is(pg_temp.check('d1000000-0000-4000-8000-000000000008', (select array[hyd, lot] from ids), pg_temp.shop_day() + 2),
          array['Hydraulics repair:missing:-', 'Lockout/tagout:missing:-'],
          'Jordan, Hydraulics repair + Lockout/tagout: two rows, both missing');

-- Mei Chen's CNC lathe expired 30 days ago.
select is(pg_temp.check('d1000000-0000-4000-8000-000000000007', (select array[lathe] from ids), pg_temp.shop_day()),
          array['CNC lathe:expired:' || (pg_temp.shop_day() - 30)::text], 'Mei, CNC lathe, today: expired');

-- The list itself.
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], pg_temp.shop_day()),
          '{}'::text[], 'an empty list of kinds: no rows (nothing needed)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, hyd, lot] from ids), pg_temp.shop_day() + 10),
          array['Lockout/tagout:expired:' || (pg_temp.shop_day() + 7)::text], 'a kind asked for twice is answered once');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000004', (select array[other_weld] from ids), pg_temp.shop_day()),
          array['-:missing:-'], 'a kind from another business counts as missing (its name never shown)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000004', array[gen_random_uuid()], pg_temp.shop_day()),
          array['-:missing:-'], 'a kind that doesn''t exist counts as missing');

-- People who aren't active members.
select is(pg_temp.check('c4000000-0000-4000-8000-0000000000c1', (select array[lot] from ids), pg_temp.shop_day()),
          array['-:not_active:-'], 'a disabled person: not_active (even holding a valid cert)');
select is(pg_temp.check('c4000000-0000-4000-8000-0000000000c1', '{}'::uuid[], pg_temp.shop_day()),
          array['-:not_active:-'], 'a disabled person with an empty list: still not_active');
select is(pg_temp.check('c4000000-0000-4000-8000-0000000000c2', '{}'::uuid[], pg_temp.shop_day()),
          array['-:not_active:-'], 'an invited person (not active yet): not_active');
select is(pg_temp.check('d2000000-0000-4000-8000-000000000002', (select array[other_weld] from ids), pg_temp.shop_day()),
          array['-:not_active:-'], 'a person from the other business: not_active, never their certs');
select is(pg_temp.check(gen_random_uuid(), '{}'::uuid[], pg_temp.shop_day()),
          array['-:not_active:-'], 'a person who doesn''t exist: not_active');
select is(pg_temp.check(null, '{}'::uuid[], pg_temp.shop_day()),
          array['-:not_active:-'], 'no person: not_active');

-- Refusals.
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], null)$$,
  '22004', 'A day is needed to check certifications.', 'a null day is refused with its message, never treated as today');
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', null, pg_temp.shop_day())$$,
  '22004', 'The certifications to check are needed (an empty list means none).', 'a null list is refused');
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[null]::uuid[], pg_temp.shop_day())$$,
  '22004', 'The certifications to check are needed (an empty list means none).', 'a list with an empty entry is refused');
select pg_temp.sign_out();

-- An archived kind still asked for is a problem.
update public.certification_kinds set archived_at = now() where id = (select lot from ids);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), pg_temp.shop_day() + 2),
          array['Lockout/tagout:archived:' || (pg_temp.shop_day() + 7)::text], 'an archived kind still asked for: archived');
select pg_temp.sign_out();
update public.certification_kinds set archived_at = null where id = (select lot from ids);

-- A tech may ask too (the answer is the same for every caller).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), pg_temp.shop_day() + 10),
          array['Lockout/tagout:expired:' || (pg_temp.shop_day() + 7)::text], 'asked by a tech: the same answer');
select pg_temp.sign_out();

-- Other Shop's admin asking about Grand River's Tom sees nothing of him.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), pg_temp.shop_day() + 2),
          array['-:not_active:-'], 'another business asking about Tom: not_active (never "certified")');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- nobody signed in

select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], pg_temp.shop_day())$$,
  '42501', 'Sign in to check certifications.', 'nobody signed in (postgres, no user): refused');
select pg_temp.sign_in_service();
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], pg_temp.shop_day())$$,
  '42501', 'Sign in to check certifications.', 'the service key with no user: refused');
select pg_temp.sign_out();
set local role anon;
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], pg_temp.shop_day())$$,
  '42501', null, 'anonymous: refused');
reset role;
select pg_temp.sign_in('c4000000-0000-4000-8000-0000000000c1');
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], pg_temp.shop_day())$$,
  '42501', 'Sign in to check certifications.', 'a disabled person asking: refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the views

-- Office reads everyone's (a tech reads only their own since 2026-12-12, C3: own_only.sql).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq(
  $$select kind_name, issued_on, expires_on, archived from public.people_certification_v1
    where user_id = 'd1000000-0000-4000-8000-000000000005' order by kind_name$$,
  $$values ('Hydraulics repair'::text, pg_temp.shop_day() - 800, pg_temp.shop_day() + 300, false),
           ('Lockout/tagout'::text, pg_temp.shop_day() - 1088, pg_temp.shop_day() + 7, false)$$,
  'people_certification_v1: Tom''s two certifications with dates');
select is((select count(*) from public.people_certification_v1), 16::bigint,
          'people_certification_v1: Grand River''s rows only (the 15 seed rows and the test''s disabled person)');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is((select count(*) from public.people_certification_v1
            where user_id <> 'd1000000-0000-4000-8000-000000000003'), 0::bigint,
          'people_certification_v1: a tech (Marcus) reads only his own');
select is((select count(*) from public.people_certification_kind_v1), 7::bigint,
          'people_certification_kind_v1: Grand River''s 7 kinds only');
select throws_ok($$update public.people_certification_kind_v1 set name = 'x'$$, '42501', null, 'the views are read-only');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select results_eq($$select name, archived from public.people_certification_kind_v1$$,
                  $$values ('Welding'::text, false)$$, 'Other Shop sees only its own kind');
select pg_temp.sign_out();

select * from finish();
rollback;
