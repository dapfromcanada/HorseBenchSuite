-- Backoffice's claim on foundation_plan_overages (request 2026-12-23, overseer approved): so two
-- runs of the overage email never send the same row. email_claimed_at is stamped by
-- foundation_claim_overages(p_limit), which only the service key may run; a claim older than 10
-- minutes may be taken again (a send that failed). Two claimers at once are kept apart by
-- FOR UPDATE SKIP LOCKED; a real second connection holding the lock is in
-- modules/foundation/tests/test_overage_claim.py (one transaction can't block itself).
-- Uses the seed's two shops: Grand River d1..000 (Dana d1..01), Other Shop d2..000. Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select plan(27);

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

-- ---------------------------------------------------------------- the column and who may touch it

select has_column('public', 'foundation_plan_overages', 'email_claimed_at', 'foundation_plan_overages has email_claimed_at');
select col_type_is('public', 'foundation_plan_overages', 'email_claimed_at', 'timestamp with time zone',
                   'email_claimed_at is a timestamptz');
select col_hasnt_default('public', 'foundation_plan_overages', 'email_claimed_at', 'email_claimed_at is empty when a row is written');
select ok(has_column_privilege('service_role', 'public.foundation_plan_overages', 'email_claimed_at', 'UPDATE'),
          'the service key may set email_claimed_at');
select ok(not has_column_privilege('service_role', 'public.foundation_plan_overages', 'people_count', 'UPDATE'),
          'the service key still can''t change anything else (people_count)');

-- Test rows, alone: every other unsent row is marked sent for this test only.
update public.foundation_plan_overages set emailed_at = now() where emailed_at is null;
create temp table t (k text primary key, id uuid);
grant select on t to public;
insert into t (k, id) values ('r1', gen_random_uuid()), ('r2', gen_random_uuid()), ('r3', gen_random_uuid()),
                             ('r4', gen_random_uuid()), ('r5', gen_random_uuid());
insert into public.foundation_plan_overages (id, client_id, people_count, plan_max_people, at, emailed_at, email_claimed_at)
values
  ((select id from t where k = 'r1'), 'd1000000-0000-4000-8000-000000000000', 6, 5, now() - interval '3 hours', null, null),
  ((select id from t where k = 'r2'), 'd2000000-0000-4000-8000-000000000000', 4, 3, now() - interval '2 hours', null, null),
  ((select id from t where k = 'r3'), 'd1000000-0000-4000-8000-000000000000', 7, 5, now() - interval '1 hour',  null, now() - interval '5 minutes'),
  ((select id from t where k = 'r4'), 'd1000000-0000-4000-8000-000000000000', 8, 5, now() - interval '4 hours', now() - interval '1 hour', null),
  ((select id from t where k = 'r5'), 'd2000000-0000-4000-8000-000000000000', 5, 3, now() - interval '30 minutes', null, now() - interval '11 minutes');

-- ---------------------------------------------------------------- app users get nothing

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select count(*)::int from public.foundation_plan_overages), 0,
          'an admin still reads no overage rows (so never email_claimed_at)');
select throws_ok($$select * from public.foundation_claim_overages(10)$$, '42501', null,
                 'an admin can''t run foundation_claim_overages');
select pg_temp.sign_out();
select ok(not has_function_privilege('authenticated', 'public.foundation_claim_overages(integer)', 'execute'),
          'authenticated can''t execute foundation_claim_overages');
select ok(not has_function_privilege('anon', 'public.foundation_claim_overages(integer)', 'execute'),
          'anon can''t execute foundation_claim_overages');
select ok(has_function_privilege('service_role', 'public.foundation_claim_overages(integer)', 'execute'),
          'the service key can execute foundation_claim_overages');
select ok(not has_function_privilege('public', 'public.foundation_claim_overages(integer)', 'execute'),
          'public can''t execute foundation_claim_overages');
set local role anon;
select throws_ok($$select * from public.foundation_claim_overages(10)$$, '42501', null,
                 'anon can''t run foundation_claim_overages');
reset role;

-- ---------------------------------------------------------------- the claim

select pg_temp.service_key();
select is((select array_agg(c.id) from public.foundation_claim_overages(1) c),
          array[(select id from t where k = 'r1')],
          'a claim of 1 returns only the oldest unsent, unclaimed row');
select is((select array_agg(c.id) from public.foundation_claim_overages(10) c),
          array[(select id from t where k = 'r2'), (select id from t where k = 'r5')],
          'the next claim returns the rest, oldest first: not the row just claimed, not one claimed 5 minutes ago, not a sent one; a claim 11 minutes old is taken again');
select is((select count(*)::int from public.foundation_claim_overages(10)), 0,
          'a third claim right away returns nothing: no row comes back twice');
select pg_temp.sign_out();

select is((select email_claimed_at from public.foundation_plan_overages where id = (select id from t where k = 'r1')), now(),
          'the claimed row is stamped with the claim time');
select is((select email_claimed_at from public.foundation_plan_overages where id = (select id from t where k = 'r5')), now(),
          'a retaken row gets a new stamp');
select is((select email_claimed_at from public.foundation_plan_overages where id = (select id from t where k = 'r3')), now() - interval '5 minutes',
          'a row claimed 5 minutes ago keeps its claim');
select is((select email_claimed_at from public.foundation_plan_overages where id = (select id from t where k = 'r4')), null,
          'a sent row is never claimed');
select is((select emailed_at from public.foundation_plan_overages where id = (select id from t where k = 'r1')), null,
          'claiming doesn''t mark a row sent (backoffice sets emailed_at after the send)');

-- The claim gives the table's own columns, so backoffice reads each row as it is.
select is((select pg_catalog.format_type(p.prorettype, null) || ' setof=' || p.proretset::text
           from pg_proc p where p.oid = 'public.foundation_claim_overages(integer)'::regprocedure),
          'foundation_plan_overages setof=true', 'the claim returns setof foundation_plan_overages');
select ok((select pg_catalog.pg_get_functiondef('public.foundation_claim_overages(integer)'::regprocedure) ~* 'for\s+update\s+skip\s+locked'),
          'the claim locks its rows with FOR UPDATE SKIP LOCKED (a second claimer skips them instead of waiting)');

-- The service key can also set the stamp itself (backoffice could release a claim).
select pg_temp.service_key();
select lives_ok($$update public.foundation_plan_overages set email_claimed_at = null where id = (select id from t where k = 'r3')$$,
                'the service key can update email_claimed_at');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- p_limit 1 to 500

select pg_temp.service_key();
select throws_ok($$select * from public.foundation_claim_overages(0)$$, '22023', 'Claim between 1 and 500 rows.',
                 'a limit of 0 is refused');
select throws_ok($$select * from public.foundation_claim_overages(501)$$, '22023', 'Claim between 1 and 500 rows.',
                 'a limit of 501 is refused');
select throws_ok($$select * from public.foundation_claim_overages(null)$$, '22023', 'Claim between 1 and 500 rows.',
                 'no limit is refused');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'foundation'), '0.17.2',
          'module_versions: foundation is 0.17.2 (0.13.0 over the plan and Cancel invite, 0.14.0 our side from the request, 0.14.1 the overage claim, 0.14.2 audit rows follow permissions, 0.14.3 every change needs a person, 0.14.4 certification audit rows, 0.14.5 saved certification warnings, 0.14.6 add a person words, 0.15.0 the manuals permission, 0.16.0 the stations and manufacturing permissions, 0.17.0 a scan station adds its scans, 0.17.1 audit rules for the Phase 6 tables, 0.17.2 the station keys audit rule)');

select * from finish();
rollback;
