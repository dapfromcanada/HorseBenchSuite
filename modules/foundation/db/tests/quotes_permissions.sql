-- The `quotes` and `approve_quotes` permissions (Phase 5 slice 5.5, approved by Derek 2026-12-21;
-- SPEC "Slice 5.5").
--
-- quotes: "Write quotes and change orders", admin on, office on, tech off.
-- approve_quotes: "Approve quotes to send", admin on, office off, tech off.
-- Both ways for each: a switch on lets someone in who was out, a switch off shuts out someone who
-- was in; the shop defaults work and stay in their shop; only an admin sets them.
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

create function pg_temp.can(uid uuid, perm text) returns boolean language plpgsql as $$
declare out boolean;
begin
  perform pg_temp.sign_in(uid);
  out := public.foundation_caller_can(perm);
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
  $$select code, label, office_default, tech_default from public.foundation_permissions
    where code in ('quotes', 'approve_quotes') order by sort_order$$,
  $$values ('quotes', 'Write quotes and change orders', true, false),
           ('approve_quotes', 'Approve quotes to send', false, false)$$,
  'quotes (office on, tech off) and approve_quotes (office off, tech off) are on the fixed list, with their labels');
select results_eq(
  $$select code from public.foundation_permissions where sort_order between 50 and 60 order by sort_order$$,
  $$values ('billing'), ('quotes'), ('approve_quotes'), ('certifications')$$,
  'they sit right after billing');
select is((select count(*) from public.foundation_permissions), 17::bigint, 'the list holds 17 since slice 6.3');
select is((select version from public.module_versions where module = 'foundation'), '0.17.2',
          'module_versions: foundation is 0.17.2 (0.11.0 the quotes permissions, 0.11.1 the buy permission, 0.12.0 the names view, 0.13.0 over the plan and Cancel invite, 0.14.0 our side from the request, 0.14.1 the overage claim, 0.14.2 audit rows follow permissions, 0.14.3 every change needs a person, 0.14.4 certification audit rows, 0.14.5 saved certification warnings, 0.14.6 add a person words, 0.15.0 the manuals permission, 0.16.0 the stations and manufacturing permissions, 0.17.0 a scan station adds its scans, 0.17.1 audit rules for the Phase 6 tables, 0.17.2 the station keys audit rule)');

-- ---------------------------------------------------------------- defaults

select ok(pg_temp.can(pg_temp.p('dana'), 'quotes'),               'Dana (admin) can write quotes');
select ok(pg_temp.can(pg_temp.p('dana'), 'approve_quotes'),       'Dana (admin) can approve quotes');
select ok(pg_temp.can(pg_temp.p('priya'), 'quotes'),              'Priya (office) can write quotes by default');
select ok(not pg_temp.can(pg_temp.p('priya'), 'approve_quotes'),  'Priya (office) can''t approve quotes by default');
select ok(not pg_temp.can(pg_temp.p('tom'), 'quotes'),            'Tom (tech) can''t write quotes by default');
select ok(not pg_temp.can(pg_temp.p('tom'), 'approve_quotes'),    'Tom (tech) can''t approve quotes by default');
select ok(not pg_temp.can(pg_temp.p('marcus'), 'quotes'),         'Marcus (tech) can''t write quotes by default');
select ok(pg_temp.can(pg_temp.p('olive'), 'approve_quotes'),      'Olive (Other Shop''s admin) can approve quotes');
select ok(not pg_temp.can(pg_temp.p('otto'), 'quotes'),           'Otto (Other Shop''s tech) can''t write quotes');

-- ---------------------------------------------------------------- both ways: a person's switch

create temp table audit_mark as select coalesce(max(id), 0) as id from public.audit_log;

-- approve_quotes: on for Priya lets her in; quotes: on for Tom lets him in.
select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'approve_quotes', true)$$, pg_temp.p('priya')));
select ok(pg_temp.can(pg_temp.p('priya'), 'approve_quotes'), 'Priya with the approve_quotes switch on: can approve');
select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'quotes', true)$$, pg_temp.p('tom')));
select ok(pg_temp.can(pg_temp.p('tom'), 'quotes'),           'Tom with the quotes switch on: can write quotes');
select ok(not pg_temp.can(pg_temp.p('tom'), 'approve_quotes'), 'and still can''t approve them (a separate switch)');
select ok(not pg_temp.can(pg_temp.p('marcus'), 'quotes'),    'Marcus still can''t (Tom''s switch is his own)');

-- quotes: off for Priya shuts her out; approve_quotes is untouched.
select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'quotes', false)$$, pg_temp.p('priya')));
select ok(not pg_temp.can(pg_temp.p('priya'), 'quotes'),     'Priya with the quotes switch off: can''t write quotes');
select ok(pg_temp.can(pg_temp.p('priya'), 'approve_quotes'), 'and her approve_quotes switch still holds');

-- Back to the defaults.
select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'quotes', null)$$, pg_temp.p('priya')));
select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'approve_quotes', null)$$, pg_temp.p('priya')));
select ok(pg_temp.can(pg_temp.p('priya'), 'quotes'),             'Priya back to the defaults: can write quotes');
select ok(not pg_temp.can(pg_temp.p('priya'), 'approve_quotes'), 'and can''t approve them');

select is((select count(*) from public.audit_log a
           where a.id > (select id from audit_mark)
             and a.table_name = 'person_permissions'
             and a.actor_user_id = pg_temp.p('dana')
             and a.client_id = 'd1000000-0000-4000-8000-000000000000'), 5::bigint,
          'each change (3 switches, 2 removals) left an audit row, by Dana');

-- ---------------------------------------------------------------- both ways: the shop defaults

select pg_temp.as_who(pg_temp.p('dana'), $$select public.foundation_set_role_permission('office', 'approve_quotes', true)$$);
select ok(pg_temp.can(pg_temp.p('priya'), 'approve_quotes'),  'office shop default for approve_quotes on: Priya can approve');
select pg_temp.as_who(pg_temp.p('dana'), $$select public.foundation_set_role_permission('office', 'quotes', false)$$);
select ok(not pg_temp.can(pg_temp.p('priya'), 'quotes'),      'office shop default for quotes off: Priya can''t write quotes');
select pg_temp.as_who(pg_temp.p('dana'), $$select public.foundation_set_role_permission('tech', 'quotes', true)$$);
select ok(pg_temp.can(pg_temp.p('marcus'), 'quotes'),         'techs'' shop default for quotes on: Marcus can');
select ok(not pg_temp.can(pg_temp.p('otto'), 'quotes'),       'Otto (Other Shop) still can''t: one shop''s default stays there');
select ok(pg_temp.can(pg_temp.p('dana'), 'quotes') and pg_temp.can(pg_temp.p('dana'), 'approve_quotes'),
          'an admin always can');

-- ---------------------------------------------------------------- only an admin sets them

select pg_temp.sign_in(pg_temp.p('priya'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'approve_quotes', true)$$, pg_temp.p('marcus')),
                 '42501', 'Only an admin can change this.', 'Priya (office) can''t give approve_quotes to someone');
select throws_ok($$select public.foundation_set_role_permission('office', 'approve_quotes', true)$$,
                 '42501', 'Only an admin can change this.', 'Priya can''t change the shop default');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('olive'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'quotes', true)$$, pg_temp.p('marcus')),
                 '42501', null, 'Olive (Other Shop''s admin) can''t switch it for Grand River''s Marcus');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the lists show them

select pg_temp.sign_in(pg_temp.p('dana'));
select results_eq(
  format($$select permission, label from public.foundation_person_permissions(%L)
           where permission in ('billing', 'quotes', 'approve_quotes', 'certifications')$$, pg_temp.p('tom')),
  $$values ('billing', 'Invoices and payments: make, approve, void, record paid'),
           ('quotes', 'Write quotes and change orders'),
           ('approve_quotes', 'Approve quotes to send'),
           ('certifications', 'See and record other people''s certifications')$$,
  'a person''s list carries both, between billing and certifications');
select pg_temp.sign_out();

select * from finish();
rollback;
