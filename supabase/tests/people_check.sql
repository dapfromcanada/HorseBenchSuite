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

-- UNTIL THE SEED HAS THEM: the same values as supabase/seed/data/certifications.json (day
-- offsets from today). Only where missing; these lines come out once shell loads the data file.
insert into public.certification_kinds (client_id, name)                                          -- UNTIL THE SEED HAS THEM
select v.c, v.n from (values                                                                     -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000'::uuid, 'CNC lathe'), ('d1000000-0000-4000-8000-000000000000', 'CNC mill'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Forklift'), ('d1000000-0000-4000-8000-000000000000', 'Hydraulics repair'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Lockout/tagout'), ('d1000000-0000-4000-8000-000000000000', 'Manual machining'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Welding'), ('d2000000-0000-4000-8000-000000000000', 'Welding') -- UNTIL THE SEED HAS THEM
) v(c, n)                                                                                        -- UNTIL THE SEED HAS THEM
where not exists (select 1 from public.certification_kinds k where k.client_id = v.c and k.name = v.n); -- UNTIL THE SEED HAS THEM
insert into public.person_certifications (client_id, user_id, kind_id, issued_on, expires_on)      -- UNTIL THE SEED HAS THEM
select v.c, v.u, k.id, current_date + v.i, current_date + v.e from (values                       -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000'::uuid, 'd1000000-0000-4000-8000-000000000001'::uuid, 'CNC lathe', -1460, 365), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'CNC mill', -1460, 365),             -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'CNC lathe', -900, 560),             -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'CNC mill', -900, 560),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'Lockout/tagout', -700, 395),        -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000004', 'Welding', -1200, 260),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000004', 'Lockout/tagout', -600, 495),        -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000004', 'Forklift', -500, 595),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'Hydraulics repair', -800, 300),     -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'Lockout/tagout', -1088, 7),         -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000006', 'Manual machining', -2000, 700),     -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000006', 'Forklift', -400, 695),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000007', 'CNC mill', -750, 345),              -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000007', 'Welding', -650, 445),               -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000007', 'CNC lathe', -1125, -30),            -- UNTIL THE SEED HAS THEM
  ('d2000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000002', 'Welding', -300, 795)                -- UNTIL THE SEED HAS THEM
) v(c, u, n, i, e)                                                                               -- UNTIL THE SEED HAS THEM
join public.certification_kinds k on k.client_id = v.c and k.name = v.n                          -- UNTIL THE SEED HAS THEM
where not exists (select 1 from public.person_certifications p where p.user_id = v.u and p.kind_id = k.id); -- UNTIL THE SEED HAS THEM

select is((select count(*) from public.person_certifications
           where client_id in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000')),
          16::bigint, 'the fake shops hold the 16 certifications from certifications.json');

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
select 'd1000000-0000-4000-8000-000000000000', 'c4000000-0000-4000-8000-0000000000c1', lot, current_date - 10, null from ids;

-- One problem list as text, for compact checks: "kind:problem:expires" rows in order.
create function pg_temp.check(who uuid, kinds uuid[], on_day date) returns text[] language sql as $$
  select coalesce(array_agg(coalesce(kind_name, '-') || ':' || problem || ':' || coalesce(expires_on::text, '-')), '{}')
  from public.people_missing_certifications(who, kinds, on_day)
$$;

-- ---------------------------------------------------------------- asked by the office (Priya)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');

-- Tom Kowalczyk: Hydraulics repair + Lockout/tagout (known-answer 4b and 4c).
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), current_date + 2),
          '{}'::text[], 'Tom, Hydraulics repair + Lockout/tagout, today + 2: no rows (certified)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), current_date + 10),
          array['Lockout/tagout:expired:' || (current_date + 7)::text],
          'Tom, today + 10: one row, Lockout/tagout, expired, expires today + 7');
select results_eq(
  format($$select kind_id, kind_name, problem, expires_on from public.people_missing_certifications(
            'd1000000-0000-4000-8000-000000000005', array[%L, %L]::uuid[], current_date + 10)$$,
         (select hyd from ids), (select lot from ids)),
  format($$values (%L::uuid, 'Lockout/tagout'::text, 'expired'::text, current_date + 7)$$, (select lot from ids)),
  'Tom, today + 10: the row carries the kind id, name, problem and expiry date');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), current_date + 7),
          '{}'::text[], 'the day of expiry itself is valid (Tom, today + 7)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[lot] from ids), current_date + 8),
          array['Lockout/tagout:expired:' || (current_date + 7)::text], 'the day after expiry is expired');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[lot] from ids), current_date - 1089),
          array['Lockout/tagout:not_yet_valid:' || (current_date + 7)::text],
          'a day before issued_on: not_yet_valid');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[lot] from ids), current_date - 1088),
          '{}'::text[], 'the issue day itself is valid');

-- Jordan Price holds nothing (known-answer 4a).
select is(pg_temp.check('d1000000-0000-4000-8000-000000000008', (select array[hyd, lot] from ids), current_date + 2),
          array['Hydraulics repair:missing:-', 'Lockout/tagout:missing:-'],
          'Jordan, Hydraulics repair + Lockout/tagout: two rows, both missing');

-- Mei Chen's CNC lathe expired 30 days ago.
select is(pg_temp.check('d1000000-0000-4000-8000-000000000007', (select array[lathe] from ids), current_date),
          array['CNC lathe:expired:' || (current_date - 30)::text], 'Mei, CNC lathe, today: expired');

-- The list itself.
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], current_date),
          '{}'::text[], 'an empty list of kinds: no rows (nothing needed)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, hyd, lot] from ids), current_date + 10),
          array['Lockout/tagout:expired:' || (current_date + 7)::text], 'a kind asked for twice is answered once');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000004', (select array[other_weld] from ids), current_date),
          array['-:missing:-'], 'a kind from another business counts as missing (its name never shown)');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000004', array[gen_random_uuid()], current_date),
          array['-:missing:-'], 'a kind that doesn''t exist counts as missing');

-- People who aren't active members.
select is(pg_temp.check('c4000000-0000-4000-8000-0000000000c1', (select array[lot] from ids), current_date),
          array['-:not_active:-'], 'a disabled person: not_active (even holding a valid cert)');
select is(pg_temp.check('c4000000-0000-4000-8000-0000000000c1', '{}'::uuid[], current_date),
          array['-:not_active:-'], 'a disabled person with an empty list: still not_active');
select is(pg_temp.check('c4000000-0000-4000-8000-0000000000c2', '{}'::uuid[], current_date),
          array['-:not_active:-'], 'an invited person (not active yet): not_active');
select is(pg_temp.check('d2000000-0000-4000-8000-000000000002', (select array[other_weld] from ids), current_date),
          array['-:not_active:-'], 'a person from the other business: not_active, never their certs');
select is(pg_temp.check(gen_random_uuid(), '{}'::uuid[], current_date),
          array['-:not_active:-'], 'a person who doesn''t exist: not_active');
select is(pg_temp.check(null, '{}'::uuid[], current_date),
          array['-:not_active:-'], 'no person: not_active');

-- Refusals.
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], null)$$,
  '22004', 'A day is needed to check certifications.', 'a null day is refused with its message, never treated as today');
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', null, current_date)$$,
  '22004', 'The certifications to check are needed (an empty list means none).', 'a null list is refused');
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[null]::uuid[], current_date)$$,
  '22004', 'The certifications to check are needed (an empty list means none).', 'a list with an empty entry is refused');
select pg_temp.sign_out();

-- An archived kind still asked for is a problem.
update public.certification_kinds set archived_at = now() where id = (select lot from ids);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), current_date + 2),
          array['Lockout/tagout:archived:' || (current_date + 7)::text], 'an archived kind still asked for: archived');
select pg_temp.sign_out();
update public.certification_kinds set archived_at = null where id = (select lot from ids);

-- A tech may ask too (the answer is the same for every caller).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), current_date + 10),
          array['Lockout/tagout:expired:' || (current_date + 7)::text], 'asked by a tech: the same answer');
select pg_temp.sign_out();

-- Other Shop's admin asking about Grand River's Tom sees nothing of him.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.check('d1000000-0000-4000-8000-000000000005', (select array[hyd, lot] from ids), current_date + 2),
          array['-:not_active:-'], 'another business asking about Tom: not_active (never "certified")');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- nobody signed in

select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], current_date)$$,
  '42501', 'Sign in to check certifications.', 'nobody signed in (postgres, no user): refused');
select pg_temp.sign_in_service();
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], current_date)$$,
  '42501', 'Sign in to check certifications.', 'the service key with no user: refused');
select pg_temp.sign_out();
set local role anon;
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], current_date)$$,
  '42501', null, 'anonymous: refused');
reset role;
select pg_temp.sign_in('c4000000-0000-4000-8000-0000000000c1');
select throws_ok(
  $$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', '{}'::uuid[], current_date)$$,
  '42501', 'Sign in to check certifications.', 'a disabled person asking: refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the views

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select results_eq(
  $$select kind_name, issued_on, expires_on, archived from public.people_certification_v1
    where user_id = 'd1000000-0000-4000-8000-000000000005' order by kind_name$$,
  $$values ('Hydraulics repair'::text, current_date - 800, current_date + 300, false),
           ('Lockout/tagout'::text, current_date - 1088, current_date + 7, false)$$,
  'people_certification_v1: Tom''s two certifications with dates');
select is((select count(*) from public.people_certification_v1), 16::bigint,
          'people_certification_v1: Grand River''s rows only (the 15 seed rows and the test''s disabled person)');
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
