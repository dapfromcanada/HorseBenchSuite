-- foundation_client_today(): today's date in the business's own time zone (finding #54).
--
-- Screens show the shop's date; the database's current_date is UTC. From 7 PM to midnight in
-- Toronto they are a day apart, so every "today" in a rule (past days, certs valid on the day,
-- done dates) must come from here, never from current_date.
--
-- Uses the seed's fake shops (Grand River, Other Shop) and makes two businesses of its own on
-- opposite sides of the date line. Everything is rolled back.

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

-- The shop's date worked out by hand (as postgres, which reads every row).
create function pg_temp.shop_date(client uuid) returns date language sql as $$
  select (now() at time zone c.time_zone)::date from public.clients c where c.id = client;
$$;

-- ---------------------------------------------------------------- the function itself

select has_function('public', 'foundation_client_today', array[]::text[], 'foundation_client_today() exists');
select has_function('public', 'foundation_client_today', array['uuid'], 'foundation_client_today(client_id) exists');
select is((select array_agg(distinct p.provolatile::text) from pg_proc p
           where p.proname = 'foundation_client_today' and p.pronamespace = 'public'::regnamespace),
          array['s'], 'both are stable (same answer all through one statement)');
select ok((select bool_and('search_path=""' = any(p.proconfig)) from pg_proc p
           where p.proname = 'foundation_client_today' and p.pronamespace = 'public'::regnamespace),
          'both set search_path to empty');
select is((select array_agg(distinct p.prorettype::regtype::text) from pg_proc p
           where p.proname = 'foundation_client_today' and p.pronamespace = 'public'::regnamespace),
          array['date'], 'both return a date');

-- ---------------------------------------------------------------- two businesses across the date line

-- Kiritimati is UTC+14, Pago Pago UTC-11: 25 hours apart, so their dates always differ, and at
-- any moment at least one of them differs from UTC's date.
insert into public.clients (id, name, plan_code, time_zone) values
  ('7a000000-0000-4000-8000-00000000007a', 'Today Test K', 'solo', 'Pacific/Kiritimati'),
  ('7b000000-0000-4000-8000-00000000007b', 'Today Test P', 'solo', 'Pacific/Pago_Pago');
select pg_temp.make_user('7a000000-0000-4000-8000-0000000007a1', '7a000000-0000-4000-8000-00000000007a',
                         'admin@today-k.test', 'Kai Admin', 'owner', 'active');
select pg_temp.make_user('7b000000-0000-4000-8000-0000000007b1', '7b000000-0000-4000-8000-00000000007b',
                         'admin@today-p.test', 'Pua Admin', 'owner', 'active');
select pg_temp.make_user('7a000000-0000-4000-8000-0000000007a2', '7a000000-0000-4000-8000-00000000007a',
                         'gone@today-k.test', 'Kim Gone', 'tech', 'disabled');
select pg_temp.make_user('7c000000-0000-4000-8000-0000000007c1', '7b000000-0000-4000-8000-00000000007b',
                         'idle@today-p.test', 'Pat Idle', 'tech', 'active');
insert into auth.users (id, instance_id, aud, role, email)
values ('7d000000-0000-4000-8000-0000000007d1', '00000000-0000-0000-0000-000000000000',
        'authenticated', 'authenticated', 'nobody@today.test');

create temp table expected as select
  pg_temp.shop_date('d1000000-0000-4000-8000-000000000000') as grand_river,
  pg_temp.shop_date('d2000000-0000-4000-8000-000000000000') as other_shop,
  pg_temp.shop_date('7a000000-0000-4000-8000-00000000007a') as k,
  pg_temp.shop_date('7b000000-0000-4000-8000-00000000007b') as p,
  (now() at time zone 'UTC')::date as utc;
grant select on expected to public;

select ok((select k - p between 1 and 2 from expected),
          'test setup: Kiritimati''s date is 1 or 2 days after Pago Pago''s');
select ok((select k <> utc or p <> utc from expected),
          'test setup: at least one of them is not UTC''s date right now');

-- ---------------------------------------------------------------- signed-in people get their own shop's date

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.foundation_client_today(), (select grand_river from expected),
          'Grand River''s admin gets Grand River''s date (its own time zone)');
select is(public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), (select grand_river from expected),
          'Grand River''s admin may name their own business');
select throws_ok($$select public.foundation_client_today('d2000000-0000-4000-8000-000000000000')$$,
                 '42501', 'This record belongs to another business.',
                 'Grand River''s admin can''t ask for Other Shop''s date');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select is(public.foundation_client_today(), (select other_shop from expected),
          'Other Shop''s tech gets Other Shop''s date (America/Edmonton)');
select pg_temp.sign_out();

select pg_temp.sign_in('7a000000-0000-4000-8000-0000000007a1');
select is(public.foundation_client_today(), (select k from expected), 'K''s admin gets Kiritimati''s date');
select pg_temp.sign_out();
select pg_temp.sign_in('7b000000-0000-4000-8000-0000000007b1');
select is(public.foundation_client_today(), (select p from expected), 'P''s admin gets Pago Pago''s date');
select pg_temp.sign_out();
select pg_temp.sign_in('7c000000-0000-4000-8000-0000000007c1');
select is(public.foundation_client_today(), (select p from expected), 'P''s tech gets the same date as P''s admin');
select pg_temp.sign_out();

-- The one that matters: the business's date, not the database's.
select ok((select (k <> utc and k = (select public.foundation_client_today('7a000000-0000-4000-8000-00000000007a')))
               or (p <> utc and p = (select public.foundation_client_today('7b000000-0000-4000-8000-00000000007b')))
           from expected),
          'a business far from UTC gets its own date, not current_date');

-- ---------------------------------------------------------------- nobody without a business gets a date

select pg_temp.sign_in_anon();
select throws_ok($$select public.foundation_client_today()$$, '42501',
                 'Sign in to your business first.', 'anonymous is refused');
select throws_ok($$select public.foundation_client_today('d1000000-0000-4000-8000-000000000000')$$, '42501',
                 'Sign in to your business first.', 'anonymous naming a business is refused');
select pg_temp.sign_out();

select pg_temp.sign_in('7d000000-0000-4000-8000-0000000007d1');
select throws_ok($$select public.foundation_client_today()$$, '42501',
                 'Sign in to your business first.', 'a signed-in user with no users row is refused');
select pg_temp.sign_out();

select pg_temp.sign_in('7a000000-0000-4000-8000-0000000007a2');
select throws_ok($$select public.foundation_client_today()$$, '42501',
                 'Sign in to your business first.', 'a disabled person is refused');
select pg_temp.sign_out();

update public.clients set status = 'suspended' where id = '7b000000-0000-4000-8000-00000000007b';
select pg_temp.sign_in('7b000000-0000-4000-8000-0000000007b1');
select throws_ok($$select public.foundation_client_today()$$, '42501',
                 'Sign in to your business first.', 'a person in a suspended business is refused');
select pg_temp.sign_out();
update public.clients set status = 'active' where id = '7b000000-0000-4000-8000-00000000007b';

-- ---------------------------------------------------------------- our side names the business

select pg_temp.sign_in_service();
select is(public.foundation_client_today('d2000000-0000-4000-8000-000000000000'), (select other_shop from expected),
          'our side (service key) gets any named business''s date');
select is(public.foundation_client_today('7a000000-0000-4000-8000-00000000007a'), (select k from expected),
          'our side gets K''s date');
select throws_ok($$select public.foundation_client_today()$$, '22023',
                 'Our side has no business of its own: use foundation_client_today(client_id).',
                 'our side without a business id is refused (it would otherwise guess)');
select throws_ok($$select public.foundation_client_today('00000000-0000-4000-8000-000000000999')$$, 'P0002',
                 'There is no such business.', 'our side naming an unknown business is refused');
select throws_ok($$select public.foundation_client_today(null)$$, 'P0002',
                 'There is no such business.', 'our side naming no business is refused');
select pg_temp.sign_out();

select is(public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), (select grand_river from expected),
          'postgres (migrations, triggers run by our side) gets the named business''s date');

select * from finish();
rollback;
