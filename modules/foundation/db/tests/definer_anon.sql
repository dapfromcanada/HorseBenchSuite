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

select * from finish();
rollback;
