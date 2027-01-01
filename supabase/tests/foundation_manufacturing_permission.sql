-- The `manufacturing` permission (Phase 6 slice 6.3, modules/manufacturing/SPEC.md; overseer 2026-12-31).
--
-- On the fixed list with label "Plan production": admin on, office on, tech off. Both ways: a tech
-- with the switch on can, an office person with it off can't; one shop's switch doesn't reach the
-- other; only that shop's admin sets it. It belongs to the Manufacturing add-on: a person's list (the
-- Permissions tab) shows it only while their business has Manufacturing on.
--
-- Uses the seed: Dana (admin), Priya (office), Marcus and Tom (techs) of Grand River; Olive (admin)
-- and Otto (tech) of Other Shop. Turns Manufacturing on and off here. Everything is rolled back.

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
  out := public.foundation_caller_can('manufacturing');
  perform pg_temp.sign_out();
  return out;
end $$;

create function pg_temp.as_who(uid uuid, stmt text) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(uid);
  execute stmt;
  perform pg_temp.sign_out();
end $$;

-- How many `manufacturing` rows are in a person's list, as read by someone.
create function pg_temp.listed(reader uuid, person uuid) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.sign_in(reader);
  select count(*) into n from public.foundation_person_permissions(person) where permission = 'manufacturing';
  perform pg_temp.sign_out();
  return n;
end $$;

-- ---------------------------------------------------------------- on the list

select results_eq(
  $$select code, label, office_default, tech_default from public.foundation_permissions where code = 'manufacturing'$$,
  $$values ('manufacturing', 'Plan production', true, false)$$,
  'manufacturing is on the fixed list: "Plan production", office on, tech off');
select results_eq(
  $$select code, add_on from public.foundation_permissions where code = 'manufacturing'$$,
  $$values ('manufacturing', 'manufacturing')$$,
  'it belongs to the Manufacturing add-on');

-- ---------------------------------------------------------------- defaults

select ok(pg_temp.can(pg_temp.p('dana')),       'Dana (admin) can plan production');
select ok(pg_temp.can(pg_temp.p('priya')),      'Priya (office) can by default');
select ok(not pg_temp.can(pg_temp.p('tom')),    'Tom (tech) can''t by default');
select ok(not pg_temp.can(pg_temp.p('marcus')), 'Marcus (tech) can''t by default');
select ok(pg_temp.can(pg_temp.p('olive')),      'Olive (Other Shop''s admin) can');
select ok(not pg_temp.can(pg_temp.p('otto')),   'Otto (Other Shop''s tech) can''t');

-- ---------------------------------------------------------------- shown only with the add-on

select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_off('d2000000-0000-4000-8000-000000000000', 'manufacturing');
select is(pg_temp.listed(pg_temp.p('dana'), pg_temp.p('tom')), 0::bigint,
          'Manufacturing off: Tom''s list doesn''t show the switch');
select is(pg_temp.listed(pg_temp.p('dana'), pg_temp.p('dana')), 0::bigint,
          'Manufacturing off: nor does an admin''s');

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manuals');
select is(pg_temp.listed(pg_temp.p('dana'), pg_temp.p('tom')), 0::bigint,
          'another add-on (manuals) on: still not shown');

select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select is(pg_temp.listed(pg_temp.p('olive'), pg_temp.p('otto')), 0::bigint,
          'Manufacturing on at Grand River only: Other Shop''s list still doesn''t show it');

select pg_temp.sign_in(pg_temp.p('dana'));
select results_eq(
  format($$select permission, label, role_default, choice, allowed, changeable
           from public.foundation_person_permissions(%L) where permission in ('ai_approve', 'manufacturing')$$, pg_temp.p('tom')),
  $$values ('ai_approve', 'Approve or skip AI suggestions', false, null::boolean, false, true),
           ('manufacturing', 'Plan production', false, null, false, true)$$,
  'Manufacturing on: Dana sees the switch on Tom''s list, after the AI one, off by default, hers to change');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- both ways: a person's switch

create temp table audit_mark as select coalesce(max(id), 0) as id from public.audit_log;

select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'manufacturing', true)$$, pg_temp.p('tom')));
select ok(pg_temp.can(pg_temp.p('tom')),        'Dana turns it on for Tom: he can');
select ok(not pg_temp.can(pg_temp.p('marcus')), 'Marcus still can''t (Tom''s switch is his own)');

select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'manufacturing', false)$$, pg_temp.p('priya')));
select ok(not pg_temp.can(pg_temp.p('priya')),  'Priya with the switch off: can''t');
select pg_temp.as_who(pg_temp.p('dana'),
  format($$select public.foundation_set_person_permission(%L, 'manufacturing', null)$$, pg_temp.p('priya')));
select ok(pg_temp.can(pg_temp.p('priya')),      'Priya back to the default: can');

select is((select count(*) from public.audit_log a
           where a.id > (select id from audit_mark)
             and a.table_name = 'person_permissions'
             and a.actor_user_id = pg_temp.p('dana')
             and a.client_id = 'd1000000-0000-4000-8000-000000000000'), 3::bigint,
          'each change (2 switches, 1 removal) left an audit row, by Dana');

-- ---------------------------------------------------------------- the shop default

select pg_temp.as_who(pg_temp.p('dana'), $$select public.foundation_set_role_permission('tech', 'manufacturing', true)$$);
select ok(pg_temp.can(pg_temp.p('marcus')),     'techs'' shop default on: Marcus can');
select ok(not pg_temp.can(pg_temp.p('otto')),   'Otto (Other Shop) still can''t: one shop''s default stays there');

-- ---------------------------------------------------------------- only that shop's admin sets it

select pg_temp.sign_in(pg_temp.p('priya'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'manufacturing', true)$$, pg_temp.p('marcus')),
                 '42501', 'Only an admin can change this.', 'Priya (office) can''t give it to someone');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('olive'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'manufacturing', false)$$, pg_temp.p('tom')),
                 '42501', 'That person isn''t in this business.',
                 'Olive (Other Shop''s admin) can''t switch it for Grand River''s Tom');
select pg_temp.sign_out();
select ok(pg_temp.can(pg_temp.p('tom')),        'and Tom still can');

-- ---------------------------------------------------------------- the add-on goes off and on again

select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select is(pg_temp.listed(pg_temp.p('dana'), pg_temp.p('tom')), 0::bigint,
          'Manufacturing off again: the switch leaves the list');
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select pg_temp.sign_in(pg_temp.p('dana'));
select is((select choice from public.foundation_person_permissions(pg_temp.p('tom')) where permission = 'manufacturing'), true,
          'back on: Tom''s switch is as Dana left it');
select pg_temp.sign_out();

select * from finish();
rollback;
