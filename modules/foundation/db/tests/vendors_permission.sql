-- The `vendors` permission (Phase 5 slice 5.4, approved by Derek 2026-12-21; SPEC "Slice 5.4").
--
-- On the fixed list with label "Add and change vendors": admin on, office on, tech off. Then both
-- ways: a tech with the switch on can, an office person with it off can't; the shop default for
-- techs works; one shop's switch doesn't reach the other; only an admin sets it.
--
-- Uses the seed: Dana (admin), Priya (office), Marcus and Tom (techs) of Grand River; Olive (admin)
-- and Otto (tech) of Other Shop. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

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

create function pg_temp.p(who text) returns uuid language sql immutable as $$
  select case who
    when 'dana'   then 'd1000000-0000-4000-8000-000000000001'
    when 'priya'  then 'd1000000-0000-4000-8000-000000000002'
    when 'marcus' then 'd1000000-0000-4000-8000-000000000003'
    when 'tom'    then 'd1000000-0000-4000-8000-000000000005'
    when 'olive'  then 'd2000000-0000-4000-8000-000000000001'
    when 'otto'   then 'd2000000-0000-4000-8000-000000000002'
  end::uuid
$$;

create function pg_temp.can(uid uuid) returns boolean language plpgsql as $$
declare out boolean;
begin
  perform pg_temp.sign_in(uid);
  out := public.foundation_caller_can('vendors');
  perform pg_temp.sign_out();
  return out;
end $$;

create function pg_temp.as_who(uid uuid, stmt text) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(uid);
  execute stmt;
  perform pg_temp.sign_out();
end $$;

-- ---------------------------------------------------------------- on the list

select results_eq(
  $$select code, label, office_default, tech_default from public.foundation_permissions where code = 'vendors'$$,
  $$values ('vendors', 'Add and change vendors', true, false)$$,
  'vendors is on the fixed list: "Add and change vendors", office on, tech off');
select is((select sort_order from public.foundation_permissions where code = 'vendors'), 15,
          'it sits right after customers');
select is((select count(*) from public.foundation_permissions), 17::bigint, 'the list holds 17 since slice 6.3');
select is((select version from public.module_versions where module = 'foundation'), '0.17.2',
          'module_versions: foundation is 0.17.2 (0.10.0 the vendors permission, 0.11.0 the quotes permissions, 0.11.1 the buy permission, 0.12.0 the names view, 0.13.0 over the plan and Cancel invite, 0.14.0 our side from the request, 0.14.1 the overage claim, 0.14.2 audit rows follow permissions, 0.14.3 every change needs a person, 0.14.4 certification audit rows, 0.14.5 saved certification warnings, 0.14.6 add a person words, 0.15.0 the manuals permission, 0.16.0 the stations and manufacturing permissions, 0.17.0 a scan station adds its scans, 0.17.1 audit rules for the Phase 6 tables, 0.17.2 the station keys audit rule)');

-- ---------------------------------------------------------------- defaults

select ok(pg_temp.can(pg_temp.p('dana')),       'Dana (admin) can change vendors');
select ok(pg_temp.can(pg_temp.p('priya')),      'Priya (office) can change vendors by default');
select ok(not pg_temp.can(pg_temp.p('tom')),    'Tom (tech) can''t change vendors by default');
select ok(not pg_temp.can(pg_temp.p('marcus')), 'Marcus (tech) can''t change vendors by default');
select ok(pg_temp.can(pg_temp.p('olive')),      'Olive (Other Shop''s admin) can');
select ok(not pg_temp.can(pg_temp.p('otto')),   'Otto (Other Shop''s tech) can''t');

-- ---------------------------------------------------------------- both ways: a person's switch

create temp table audit_mark as select coalesce(max(id), 0) as id from public.audit_log;

select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'vendors', true)$$, pg_temp.p('tom')));
select ok(pg_temp.can(pg_temp.p('tom')),        'Tom with the vendors switch on: can');
select ok(not pg_temp.can(pg_temp.p('marcus')), 'Marcus still can''t (Tom''s switch is his own)');

select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'vendors', false)$$, pg_temp.p('priya')));
select ok(not pg_temp.can(pg_temp.p('priya')),  'Priya with the vendors switch off: can''t');

select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'vendors', null)$$, pg_temp.p('priya')));
select ok(pg_temp.can(pg_temp.p('priya')),      'Priya back to the default: can');

select is((select count(*) from public.audit_log a
           where a.id > (select id from audit_mark)
             and a.table_name = 'person_permissions'
             and a.actor_user_id = pg_temp.p('dana')
             and a.client_id = 'd1000000-0000-4000-8000-000000000000'), 3::bigint,
          'each change (2 switches, 1 removal) left an audit row, by Dana');

-- ---------------------------------------------------------------- both ways: the shop default

select pg_temp.as_who(pg_temp.p('dana'), $$select public.foundation_set_role_permission('tech', 'vendors', true)$$);
select ok(pg_temp.can(pg_temp.p('marcus')),     'techs'' shop default on: Marcus can');
select ok(not pg_temp.can(pg_temp.p('otto')),   'Otto (Other Shop) still can''t: one shop''s default stays there');

select pg_temp.as_who(pg_temp.p('dana'), $$select public.foundation_set_role_permission('office', 'vendors', false)$$);
select ok(not pg_temp.can(pg_temp.p('priya')),  'office shop default off: Priya can''t');
select ok(pg_temp.can(pg_temp.p('dana')),       'an admin always can');

-- ---------------------------------------------------------------- only an admin sets it

select pg_temp.sign_in(pg_temp.p('priya'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'vendors', true)$$, pg_temp.p('marcus')),
                 '42501', 'Only an admin can change this.', 'Priya (office) can''t give vendors to someone');
select throws_ok($$select public.foundation_set_role_permission('tech', 'vendors', true)$$,
                 '42501', 'Only an admin can change this.', 'Priya can''t change the shop default');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('olive'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'vendors', true)$$, pg_temp.p('marcus')),
                 '42501', null, 'Olive (Other Shop''s admin) can''t switch it for Grand River''s Marcus');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the lists show it

select pg_temp.sign_in(pg_temp.p('dana'));
select results_eq(
  format($$select permission, label from public.foundation_person_permissions(%L) where permission in ('customers', 'vendors', 'jobs')$$,
         pg_temp.p('tom')),
  $$values ('customers', 'Add and change customers, sites, equipment; import'),
           ('vendors', 'Add and change vendors'),
           ('jobs', 'Add and change jobs and job types; mark someone else''s job done')$$,
  'a person''s list carries vendors, between customers and jobs');
select pg_temp.sign_out();

select * from finish();
rollback;
