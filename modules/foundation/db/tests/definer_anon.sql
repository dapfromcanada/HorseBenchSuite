-- Security-definer functions and anonymous callers (outside audit T4).
--
-- A security-definer function runs as its owner and skips the row rules, so an anonymous caller
-- (no sign-in) must not be able to run it. Every one in public is closed to anon, apart from a
-- short named list that is open on purpose: each answers "who am I / what may I do" and gives an
-- anonymous caller nothing (null, false, empty or a refusal). A new definer function that forgets
-- to revoke anon fails here by name.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create temp table open_to_anon (fn text primary key, why text);
insert into open_to_anon values
  ('foundation_current_client_id()',                     'the wall itself: null for anon'),
  ('foundation_current_role()',                          'null for anon'),
  ('foundation_caller_is_office()',                      'false for anon'),
  ('foundation_caller_is_admin()',                       'false for anon'),
  ('foundation_person_menu(uuid)',                       'admin only; refuses anon'),
  ('foundation_set_person_menu(uuid,text,boolean)',      'admin only; refuses anon'),
  ('foundation_reset_person_menu(uuid)',                 'admin only; refuses anon'),
  ('directory_lookup(text)',                             'the sign-in page looks up a business address before sign-in'),
  ('money_caller_is_office()',                           'false for anon'),
  ('people_caller_is_solo_admin()',                      'false for anon'),
  ('ai_check_ask()',                                     'refuses anon'),
  ('ai_my_usage()',                                      'nothing for anon'),
  ('ai_usage_by_person()',                               'nothing for anon');
-- A scan point or kiosk isn't signed in: it sends its own device key (slice 6.2, overseer approved
-- 2026-12-31). The line applies once a stations_scan exists, and only with exactly these inputs.
insert into open_to_anon
select 'stations_scan(text,text,text,text,timestamp with time zone)',
       'needs a device key; a wrong key gets the key words and adds no row'
where exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname = 'public' and p.proname = 'stations_scan');

select is_empty(
  $$select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef and has_function_privilege('anon', p.oid, 'execute')
      and p.oid::regprocedure::text not in (select fn from open_to_anon)
    order by 1$$,
  'every security-definer function in public is closed to anon, except the named list');

select is_empty(
  $$select fn from open_to_anon
    where to_regprocedure('public.' || fn) is null
       or not (select prosecdef from pg_proc where oid = to_regprocedure('public.' || fn))$$,
  'every function on the open-to-anon list exists and is security definer');

select cmp_ok((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'public' and p.prosecdef), '>=', 40::bigint,
              'the sweep sees the security-definer functions (at least 40)');

-- What the open ones give an anonymous caller: nothing.
set local role anon;
select is(public.foundation_current_client_id(), null, 'anon: foundation_current_client_id() is null');
select is(public.foundation_current_role(), null, 'anon: foundation_current_role() is null');
select is(public.foundation_caller_is_office(), false, 'anon: foundation_caller_is_office() is false');
select is(public.foundation_caller_is_admin(), false, 'anon: foundation_caller_is_admin() is false');
select is(public.money_caller_is_office(), false, 'anon: money_caller_is_office() is false');
select is(public.people_caller_is_solo_admin(), false, 'anon: people_caller_is_solo_admin() is false');
select throws_ok($$select * from public.foundation_person_menu('d1000000-0000-4000-8000-000000000002')$$,
                 null, null, 'anon: foundation_person_menu() refuses');
select throws_ok($$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000002', 'jobs', false)$$,
                 null, null, 'anon: foundation_set_person_menu() refuses');
select throws_ok($$select public.foundation_reset_person_menu('d1000000-0000-4000-8000-000000000002')$$,
                 null, null, 'anon: foundation_reset_person_menu() refuses');
reset role;

-- stations_scan with a made-up key: 'bad_key', nothing else about any business, and no scan kept.
create function pg_temp.scan_checks() returns setof text language plpgsql as $$
declare
  answer jsonb;
  before bigint;
  after bigint;
begin
  if not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and p.proname = 'stations_scan') then
    return next skip('stations_scan is not built yet', 3);
    return;
  end if;
  execute 'select count(*) from public.scans' into before;
  execute 'set local role anon';
  execute $q$select public.stations_scan('hbs_st_nope', 'X', '1', 'start', now())::jsonb$q$ into answer;
  execute 'reset role';
  execute 'select count(*) from public.scans' into after;
  return next is(answer ->> 'result', 'bad_key', 'anon: stations_scan() with a made-up key is refused');
  return next is(answer - 'result' - 'message', '{}'::jsonb,
                 'anon: a made-up key is told only the result and its message');
  return next is(after, before, 'anon: a made-up key adds no scan');
end $$;
select pg_temp.scan_checks();

select * from finish();
rollback;
