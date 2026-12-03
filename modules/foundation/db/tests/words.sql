-- People see "Admin", never "owner" (Derek, 2026-12-02). The code 'owner' stays.
-- Checks the role name and every message raised by foundation's functions.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

select is((select name from public.roles where code = 'owner'), 'Admin',
          'the owner role is shown as Admin');
select results_eq('select code from public.roles order by code',
                  $$values ('office'), ('owner'), ('tech')$$,
                  'the role codes are unchanged (owner stays owner)');
select ok((select bool_and(name !~* 'owner' and description !~* 'owner') from public.roles),
          'no role name or description says owner');

-- Every message in a RAISE EXCEPTION / RAISE WARNING of a foundation_ function.
select is(
  array(select p.proname || ': ' || m[1]
        from pg_proc p join pg_namespace n on n.oid = p.pronamespace,
             regexp_matches(p.prosrc, 'raise\s+(?:exception|warning)\s+''((?:[^'']|'''')*)''', 'gi') as m
        where n.nspname = 'public' and p.proname like 'foundation\_%'
          and m[1] ~* 'owner'
        order by 1),
  '{}'::text[],
  'no message raised by a foundation function says owner');

select * from finish();
rollback;
