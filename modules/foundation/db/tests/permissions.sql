-- Roles and switches (Phase 5 slice 5.1, approved by Derek 2026-12-19; SPEC "Phase 5, slice 5.1").
--
-- foundation_caller_can(permission): the person's switch, then the shop's default for the role,
-- then the built-in default; an admin always; an unknown name is an error, never a yes; inactive
-- people, inactive businesses, nobody signed in and the service key get false.
-- foundation_set_person_permission / foundation_set_role_permission: admin only, own business,
-- an audit row each.
--
-- Uses the seed: Dana (admin), Priya (office), Marcus and Tom (techs) of Grand River; Olive (admin)
-- and Otto (tech) of Other Shop. Plus people and a business made here. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_in_as(r text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('role', r)::text, true);
  execute format('set local role %I', r);
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- What one person may do: the permissions they have, comma separated, in code order.
create function pg_temp.can_list(uid uuid) returns text language plpgsql as $$
declare out text;
begin
  perform pg_temp.sign_in(uid);
  select string_agg(c, ',' order by c) into out
  from unnest(array['ai_approve', 'billing', 'certifications', 'customers', 'jobs', 'schedule',
                    'see_cost', 'see_others_time', 'see_sale_prices', 'stock']) c
  where public.foundation_caller_can(c);
  perform pg_temp.sign_out();
  return coalesce(out, '');
end $$;

create function pg_temp.can(uid uuid, perm text) returns boolean language plpgsql as $$
declare out boolean;
begin
  perform pg_temp.sign_in(uid);
  out := public.foundation_caller_can(perm);
  perform pg_temp.sign_out();
  return out;
end $$;

-- Run a statement as Dana (Grand River's admin).
create function pg_temp.as_dana(stmt text) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
  execute stmt;
  perform pg_temp.sign_out();
end $$;


-- The seed's people by first name.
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
-- ---------------------------------------------------------------- the fixed list

select results_eq(
  $$select code, label, office_default, tech_default from public.foundation_permissions order by code$$,
  $$values
    ('ai_approve',      'Approve or skip AI suggestions',                                  true, false),
    ('approve_quotes',  'Approve quotes to send',                                          false, false),
    ('billing',         'Invoices and payments: make, approve, void, record paid',        true, false),
    ('buy',             'Order and receive parts on the to-buy list',                     true, false),
    ('certifications',  'See and record other people''s certifications',                          true, false),
    ('customers',       'Add and change customers, sites, equipment; import',             true, false),
    ('jobs',            'Add and change jobs and job types; mark someone else''s job done', true, false),
    ('manuals',         'Add and archive manuals',                                        true, false),
    ('manufacturing',   'Plan production',                                                true, false),
    ('quotes',          'Write quotes and change orders',                                 true, false),
    ('schedule',        'Assign people, move and recall work',                            true, false),
    ('see_cost',        'See costs (parts, permits, outside work)',                       true, false),
    ('see_others_time', 'Read other people''s time entries',                              true, false),
    ('see_sale_prices', 'See part sale prices',                                           true, false),
    ('stations',        'Manage stations, keys and badges',                               true, false),
    ('stock',           'Receive stock, count stock, put parts on any job',               true, false),
    ('vendors',         'Add and change vendors',                                         true, false)$$,
  'foundation_permissions holds the fixed 17, with their labels and built-in office and tech defaults');

select ok(not has_table_privilege(r, 'public.foundation_permissions', 'INSERT, UPDATE, DELETE, TRUNCATE'),
          format('%s can''t change the permission list (migrations only)', r))
from unnest(array['anon', 'authenticated', 'service_role']) r;

select ok(has_table_privilege('authenticated', 'public.foundation_permissions', 'SELECT'),
          'signed-in people can read the permission list (for the screens)');

-- ---------------------------------------------------------------- defaults copy today

select is(pg_temp.can_list(pg_temp.p('dana')),
          'ai_approve,billing,certifications,customers,jobs,schedule,see_cost,see_others_time,see_sale_prices,stock',
          'Dana (admin), no switches: every permission');
select is(pg_temp.can_list(pg_temp.p('priya')),
          'ai_approve,billing,certifications,customers,jobs,schedule,see_cost,see_others_time,see_sale_prices,stock',
          'Priya (office), no switches: every permission (as today)');
select is(pg_temp.can_list(pg_temp.p('tom')), '', 'Tom (tech), no switches: none (as today)');
select is(pg_temp.can_list(pg_temp.p('olive')),
          'ai_approve,billing,certifications,customers,jobs,schedule,see_cost,see_others_time,see_sale_prices,stock',
          'Olive (Other Shop''s admin): every permission');
select is(pg_temp.can_list(pg_temp.p('otto')), '', 'Otto (Other Shop''s tech): none');

-- ---------------------------------------------------------------- refusals: unknown name, nobody, inactive

select pg_temp.sign_in(pg_temp.p('tom'));
select throws_ok($$select public.foundation_caller_can('stocks')$$, 'P0002', 'There is no such permission.',
                 'an unknown permission name is an error, never a yes');
select throws_ok($$select public.foundation_caller_can(null)$$, 'P0002', 'There is no such permission.',
                 'a missing permission name is an error');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.foundation_caller_can('owner')$$, 'P0002', 'There is no such permission.',
                 'an unknown name is an error for an admin too');
select pg_temp.sign_out();

select pg_temp.sign_in_as('anon');
select is(public.foundation_caller_can('customers'), false, 'nobody signed in: false');
select throws_ok($$select public.foundation_caller_can('nope')$$, 'P0002', 'There is no such permission.',
                 'nobody signed in, unknown name: still an error');
select pg_temp.sign_out();

select pg_temp.sign_in_as('service_role');
select is(public.foundation_caller_can('customers'), false, 'the service key: false');
select pg_temp.sign_out();

select is(public.foundation_caller_can('customers'), false, 'our side (postgres, no token): false');

-- An office person who is disabled, one who is invited, and the admin of a suspended business.
insert into public.clients (id, name, plan_code, status) values
  ('c5100000-0000-4000-8000-000000000000', '5.1 Suspended', 'solo', 'suspended');
insert into auth.users (id, instance_id, aud, role, email) values
  ('c5100000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin@s51-suspended.test'),
  ('c5100000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'gone-office@s51.test'),
  ('c5100000-0000-4000-8000-000000000003', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'new-office@s51.test');
insert into public.users (id, client_id, full_name, email, role, status) values
  ('c5100000-0000-4000-8000-000000000001', 'c5100000-0000-4000-8000-000000000000', 'Sus Admin', 'admin@s51-suspended.test', 'owner', 'active'),
  ('c5100000-0000-4000-8000-000000000002', 'd1000000-0000-4000-8000-000000000000', 'Gone Office', 'gone-office@s51.test', 'office', 'disabled'),
  ('c5100000-0000-4000-8000-000000000003', 'd1000000-0000-4000-8000-000000000000', 'New Office', 'new-office@s51.test', 'office', 'invited');

select is(pg_temp.can_list('c5100000-0000-4000-8000-000000000001'), '', 'an admin of a suspended business: none');
select is(pg_temp.can_list('c5100000-0000-4000-8000-000000000002'), '', 'a disabled office person: none');
select is(pg_temp.can_list('c5100000-0000-4000-8000-000000000003'), '', 'an invited (not yet active) office person: none');

-- ---------------------------------------------------------------- only admins switch

select pg_temp.sign_in(pg_temp.p('priya'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'stock', true)$$, pg_temp.p('tom')),
                 '42501', 'Only an admin can change this.', 'Priya (office) can''t set a person''s switch');
select throws_ok($$select public.foundation_set_role_permission('tech', 'stock', true)$$,
                 '42501', 'Only an admin can change this.', 'Priya (office) can''t set a shop default');
select throws_ok(format($$insert into public.person_permissions (client_id, user_id, permission, is_on)
                          values ('d1000000-0000-4000-8000-000000000000', %L, 'stock', true)$$, pg_temp.p('tom')),
                 '42501', 'Only an admin can change this.', 'Priya can''t write a switch straight into the table');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('tom'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'stock', true)$$, pg_temp.p('tom')),
                 '42501', 'Only an admin can change this.', 'Tom (tech) can''t switch himself on');
select throws_ok($$select public.foundation_set_role_permission('tech', 'stock', true)$$,
                 '42501', 'Only an admin can change this.', 'Tom (tech) can''t set a shop default');
select throws_ok($$insert into public.client_role_permissions (client_id, role, permission, is_on)
                   values ('d1000000-0000-4000-8000-000000000000', 'tech', 'stock', true)$$,
                 '42501', 'Only an admin can change this.', 'Tom can''t write a shop default straight into the table');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok(format($$insert into public.person_permissions (client_id, user_id, permission, is_on)
                          values ('d1000000-0000-4000-8000-000000000000', %L, 'stock', true)$$, pg_temp.p('tom')),
                 '42501', 'Only an admin can change this.', 'even Dana writes switches only through the functions');
select pg_temp.sign_out();

select ok(not has_function_privilege('anon', 'public.foundation_set_person_permission(uuid, text, boolean)', 'execute')
          and not has_function_privilege('anon', 'public.foundation_set_role_permission(text, text, boolean)', 'execute')
          and not has_function_privilege('anon', 'public.foundation_person_permissions(uuid)', 'execute'),
          'nobody signed in can''t call the set functions or the person list at all');

select pg_temp.sign_in_as('service_role');
select throws_ok($$select public.foundation_set_role_permission('tech', 'stock', true)$$,
                 '42501', 'Only an admin can change this.', 'the service key can''t set a shop default (no admin signed in)');
select pg_temp.sign_out();

select is((select count(*) from public.person_permissions where client_id = 'd1000000-0000-4000-8000-000000000000'
             and user_id = pg_temp.p('tom') and permission = 'stock'), 0::bigint, 'no refused attempt saved a switch');

-- ---------------------------------------------------------------- bad input

select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'stocks', true)$$, pg_temp.p('tom')),
                 'P0002', 'There is no such permission.', 'set a person''s switch: unknown permission');
select throws_ok($$select public.foundation_set_role_permission('tech', 'nope', true)$$,
                 'P0002', 'There is no such permission.', 'set a shop default: unknown permission');
select throws_ok($$select public.foundation_set_role_permission('boss', 'stock', true)$$,
                 'P0002', 'There is no such role.', 'set a shop default: unknown role');
select throws_ok($$select public.foundation_set_role_permission('owner', 'billing', false)$$,
                 '23514', 'An admin always has every permission.', 'the admin role has no shop default to change');
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'billing', false)$$, pg_temp.p('dana')),
                 '23514', 'An admin always has every permission.', 'Dana can''t switch off her own admin permissions');
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'billing', false)$$, pg_temp.p('otto')),
                 '42501', 'That person isn''t in this business.', 'Dana can''t set a switch for Otto (Other Shop)');
select throws_ok($$select public.foundation_set_person_permission('00000000-0000-4000-8000-000000000999', 'billing', false)$$,
                 '42501', 'That person isn''t in this business.', 'Dana can''t set a switch for nobody');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- three layers, first match wins

create temp table audit_mark as select coalesce(max(id), 0) as id from public.audit_log;

-- Layer 2 beats layer 3: Grand River's techs may handle stock; Grand River's office may not bill.
select pg_temp.as_dana($$select public.foundation_set_role_permission('tech', 'stock', true)$$);
select pg_temp.as_dana($$select public.foundation_set_role_permission('office', 'billing', false)$$);
select is(pg_temp.can(pg_temp.p('tom'), 'stock'), true, 'shop default beats built-in: Tom (tech) may handle stock');
select is(pg_temp.can(pg_temp.p('marcus'), 'stock'), true, 'shop default is for the role: Marcus (tech) may too');
select is(pg_temp.can(pg_temp.p('priya'), 'billing'), false, 'shop default beats built-in: Priya (office) may not bill');
select is(pg_temp.can(pg_temp.p('otto'), 'stock'), false, 'Grand River''s shop default doesn''t reach Otto (Other Shop)');
select is(pg_temp.can(pg_temp.p('dana'), 'billing'), true, 'Dana (admin) still bills: the office default doesn''t touch admins');
select is(pg_temp.can_list(pg_temp.p('tom')), 'stock', 'Tom gained only stock');

-- Layer 1 beats layer 2: Tom off for stock, Priya on for billing.
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'stock', false)$$, pg_temp.p('tom')));
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'billing', true)$$, pg_temp.p('priya')));
select is(pg_temp.can(pg_temp.p('tom'), 'stock'), false, 'person''s switch beats shop default: Tom off for stock');
select is(pg_temp.can(pg_temp.p('marcus'), 'stock'), true, 'Marcus keeps the shop default (on)');
select is(pg_temp.can(pg_temp.p('priya'), 'billing'), true, 'person''s switch beats shop default: Priya on for billing');

-- Layer 1 beats layer 3: Marcus may see others' time with no shop default set.
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'see_others_time', true)$$, pg_temp.p('marcus')));
select is(pg_temp.can(pg_temp.p('marcus'), 'see_others_time'), true, 'person''s switch beats built-in: Marcus sees others'' time');
select is(pg_temp.can(pg_temp.p('tom'), 'see_others_time'), false, 'Tom doesn''t');

-- Setting the same value twice is fine and changes nothing.
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'stock', false)$$, pg_temp.p('tom')));
select is((select count(*) from public.person_permissions where user_id = pg_temp.p('tom')), 1::bigint,
          'setting the same switch twice keeps one row');

-- "Use the default" (null) removes the switch.
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'stock', null)$$, pg_temp.p('tom')));
select is(pg_temp.can(pg_temp.p('tom'), 'stock'), true, 'Tom back to "use the default": the shop default (on) again');
select pg_temp.as_dana($$select public.foundation_set_role_permission('tech', 'stock', null)$$);
select is(pg_temp.can(pg_temp.p('tom'), 'stock'), false, 'shop default removed: the built-in default (off) again');
select is(pg_temp.can(pg_temp.p('marcus'), 'stock'), false, 'and for Marcus');

-- Every change has an audit row, with who.
select is((select count(*) from public.audit_log a
           where a.id > (select id from audit_mark)
             and a.table_name in ('person_permissions', 'client_role_permissions')
             and a.actor_user_id = pg_temp.p('dana')
             and a.client_id = 'd1000000-0000-4000-8000-000000000000'), 7::bigint,
          'seven changes (2 shop defaults, 3 switches, 2 removals), seven audit rows, each by Dana');
select results_eq(
  $$select a.table_name, a.action from public.audit_log a
    where a.id > (select id from audit_mark)
      and a.table_name in ('person_permissions', 'client_role_permissions') order by a.id$$,
  $$values ('client_role_permissions', 'insert'), ('client_role_permissions', 'insert'),
           ('person_permissions', 'insert'), ('person_permissions', 'insert'), ('person_permissions', 'insert'),
           ('person_permissions', 'delete'), ('client_role_permissions', 'delete')$$,
  'the audit rows say what happened, in order (the repeated switch wrote none)');

-- ---------------------------------------------------------------- admin always

-- Even a switch stored for someone who later becomes an admin doesn't hold them back.
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'billing', false)$$, pg_temp.p('marcus')));
update public.users set role = 'owner' where id = pg_temp.p('marcus');
select is(pg_temp.can(pg_temp.p('marcus'), 'billing'), true, 'an admin is allowed every permission, whatever the switches say');
select is(pg_temp.can_list(pg_temp.p('marcus')),
          'ai_approve,billing,certifications,customers,jobs,schedule,see_cost,see_others_time,see_sale_prices,stock',
          'Marcus as admin: every permission');
update public.users set role = 'tech' where id = pg_temp.p('marcus');

-- ---------------------------------------------------------------- the wall

select pg_temp.sign_in(pg_temp.p('olive'));
select is((select count(*) from public.person_permissions where client_id = 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'Olive (Other Shop''s admin) reads none of Grand River''s switches');
select is((select count(*) from public.client_role_permissions where client_id = 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'Olive reads none of Grand River''s shop defaults');
select throws_ok(format($$select public.foundation_set_person_permission(%L, 'stock', true)$$, pg_temp.p('tom')),
                 '42501', 'That person isn''t in this business.', 'Olive can''t set Tom''s switch');
select throws_ok(format($$select * from public.foundation_person_permissions(%L)$$, pg_temp.p('tom')),
                 '42501', 'That person isn''t in this business.', 'Olive can''t read Tom''s permissions');
select lives_ok($$select public.foundation_set_role_permission('tech', 'stock', true)$$,
                'Olive sets Other Shop''s tech default for stock');
select pg_temp.sign_out();
select is(pg_temp.can(pg_temp.p('otto'), 'stock'), true, 'Otto (Other Shop''s tech) now handles stock');
select is(pg_temp.can(pg_temp.p('tom'), 'stock'), false, 'Tom (Grand River) doesn''t: Other Shop''s default stays there');
select is((select client_id from public.client_role_permissions where role = 'tech' and permission = 'stock'),
          'd2000000-0000-4000-8000-000000000000'::uuid, 'Olive''s shop default was saved under Other Shop');

-- ---------------------------------------------------------------- reading

-- Tom reads his own switch; Priya (office) and Dana read everyone's in Grand River.
select pg_temp.sign_in(pg_temp.p('tom'));
select is((select count(*) from public.person_permissions), 0::bigint, 'Tom has no switches of his own now, and sees no one else''s');
select pg_temp.sign_out();
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'jobs', true)$$, pg_temp.p('tom')));
select pg_temp.sign_in(pg_temp.p('tom'));
select results_eq($$select user_id, permission, is_on from public.person_permissions$$,
                  format($$values (%L::uuid, 'jobs', true)$$, pg_temp.p('tom')),
                  'Tom reads his own switch and nobody else''s (Marcus has two)');
select pg_temp.sign_out();
create temp table gr_switches as
  select count(*) as n from public.person_permissions where client_id = 'd1000000-0000-4000-8000-000000000000';
grant select on gr_switches to public;
select pg_temp.sign_in(pg_temp.p('priya'));
select is((select count(*) from public.person_permissions), (select n from gr_switches),
          'Priya (office) reads every switch in Grand River');
select ok((select n from gr_switches) >= 4, 'and there are at least the 4 made here');
select pg_temp.sign_out();

-- The person list for the Permissions tab. The three add-ons with a permission of their own are off
-- first, whatever the seed says, so the list is the core one; "all on" is checked below.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', m)
from unnest(array['manuals', 'stations', 'manufacturing']) m;
select pg_temp.as_dana($$select public.foundation_set_role_permission('tech', 'customers', true)$$);
select pg_temp.sign_in(pg_temp.p('dana'));
select results_eq(
  format($$select permission, role_default, choice, allowed, changeable from public.foundation_person_permissions(%L)$$, pg_temp.p('tom')),
  $$values ('customers', true, null::boolean, true, true), ('vendors', false, null, false, true), ('jobs', false, true, true, true),
           ('schedule', false, null, false, true), ('stock', false, null, false, true),
           ('buy', false, null, false, true),
           ('billing', false, null, false, true), ('quotes', false, null, false, true),
           ('approve_quotes', false, null, false, true), ('certifications', false, null, false, true),
           ('see_others_time', false, null, false, true), ('see_sale_prices', false, null, false, true),
           ('see_cost', false, null, false, true), ('ai_approve', false, null, false, true)$$,
  'Dana reads Tom''s list: shop or built-in default, his own choice, what he may do; in the spec''s order');
select results_eq(
  format($$select distinct allowed, choice, changeable, reason from public.foundation_person_permissions(%L)$$, pg_temp.p('dana')),
  $$values (true, null::boolean, false, 'An admin always has every permission.')$$,
  'an admin''s list: every permission, none changeable, with the reason');
select is((select label from public.foundation_person_permissions(pg_temp.p('tom')) where permission = 'stock'),
          'Receive stock, count stock, put parts on any job', 'each row carries its plain label');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.p('tom'));
select is((select count(*) from public.foundation_person_permissions(pg_temp.p('tom'))), 14::bigint,
          'Tom reads his own list');
select throws_ok(format($$select * from public.foundation_person_permissions(%L)$$, pg_temp.p('marcus')),
                 '42501', 'Only an admin or the office can see other people''s permissions.',
                 'Tom can''t read Marcus''s list');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('priya'));
select is((select count(*) from public.foundation_person_permissions(pg_temp.p('tom'))), 14::bigint,
          'Priya (office) reads Tom''s list (read only)');
select pg_temp.sign_out();

-- All three add-ons on: the same list, plus their three rows at the end.
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', m)
from unnest(array['manuals', 'stations', 'manufacturing']) m;
select pg_temp.sign_in(pg_temp.p('dana'));
select results_eq(
  format($$select permission, label, role_default, choice, allowed, changeable
           from public.foundation_person_permissions(%L) offset 14$$, pg_temp.p('tom')),
  $$values ('manuals', 'Add and archive manuals', false, null::boolean, false, true),
           ('stations', 'Manage stations, keys and badges', false, null, false, true),
           ('manufacturing', 'Plan production', false, null, false, true)$$,
  'Manuals, Stations and Manufacturing on: Tom''s list gains their three permissions, after the 14');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the old office check is unchanged

select pg_temp.as_dana($$select public.foundation_set_role_permission('tech', 'billing', true)$$);
select pg_temp.as_dana(format($$select public.foundation_set_person_permission(%L, 'customers', false)$$, pg_temp.p('priya')));
select pg_temp.sign_in(pg_temp.p('tom'));
select is(public.foundation_caller_is_office(), false, 'foundation_caller_is_office(): Tom still false, whatever his switches');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('priya'));
select is(public.foundation_caller_is_office(), true, 'foundation_caller_is_office(): Priya still true, whatever her switches');
select pg_temp.sign_out();

select * from finish();
rollback;
