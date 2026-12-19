-- The menu follows permissions (Phase 5 slice 5.1; shell's request, 2026-12-19): Money shows for
-- a person who may bill ('billing'), not for "office". Both ways: a tech with billing on sees
-- Money; an office person with billing off doesn't. With the default switches every menu is what
-- it was before (checked against the old rule for every seeded person). Customers and Scheduling
-- don't follow their permissions (a tech without them still sees them, as today).
--
-- Uses the seed: Dana (admin), Priya (office), Marcus and Tom (techs) of Grand River; Olive
-- (admin) and Otto (tech) of Other Shop. Everything is rolled back.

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
    when 'gr'     then 'd1000000-0000-4000-8000-000000000000'
    when 'dana'   then 'd1000000-0000-4000-8000-000000000001'
    when 'priya'  then 'd1000000-0000-4000-8000-000000000002'
    when 'marcus' then 'd1000000-0000-4000-8000-000000000003'
    when 'tom'    then 'd1000000-0000-4000-8000-000000000005'
    when 'olive'  then 'd2000000-0000-4000-8000-000000000001'
    when 'otto'   then 'd2000000-0000-4000-8000-000000000002'
  end::uuid
$$;

-- One person's menu (codes with in_menu), signed in as them.
create function pg_temp.menu_of(uid uuid) returns text[] language plpgsql as $$
declare m text[];
begin
  perform pg_temp.sign_out();
  perform pg_temp.sign_in(uid);
  select coalesce(array_agg(code order by code), '{}') into m from public.foundation_my_modules() where in_menu;
  perform pg_temp.sign_out();
  return m;
end $$;

create function pg_temp.has_money(uid uuid) returns boolean language sql as $$
  select 'money' = any (pg_temp.menu_of(uid))
$$;

-- Run a statement as Dana (Grand River's admin).
create function pg_temp.as_dana(stmt text) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(pg_temp.p('dana'));
  execute stmt;
  perform pg_temp.sign_out();
end $$;

-- Dana's view of one person's Money row: role_default, choice, shown, changeable, reason.
create function pg_temp.money_row(uid uuid) returns text language plpgsql as $$
declare out text;
begin
  perform pg_temp.sign_in(pg_temp.p('dana'));
  select format('%s/%s/%s/%s/%s', role_default::text, coalesce(choice::text, '-'), shown::text,
                changeable::text, coalesce(reason, '-'))
    into out from public.foundation_person_menu(uid) where module_code = 'money';
  perform pg_temp.sign_out();
  return out;
end $$;

-- ================================================================ defaults: nobody's menu changes

-- The rule before this change, for every active seeded person, from their stored menu choices
-- (the seed's own choices included): admin everything; tech never Money; else their choice, shown.
create temp table old_rule as
select u.id, coalesce(array_agg(m.code order by m.code) filter (where
         case when u.role = 'owner' then true
              when u.role = 'tech' and m.code = 'money' then false
              else coalesce(pm.shown, true) end), '{}') as menu
from public.users u
join public.modules m on m.code <> 'foundation' and m.built
  and (m.core or exists (select 1 from public.client_modules cm
                         where cm.client_id = u.client_id and cm.module = m.code and cm.is_on))
left join public.person_menu pm on pm.client_id = u.client_id and pm.user_id = u.id and pm.module_code = m.code
where u.status = 'active'
group by u.id;
grant select on old_rule to public;

select cmp_ok((select count(*) from old_rule), '>=', 10::bigint, 'the check covers every active seeded person (10+)');
select is_empty(
  $$select o.id from old_rule o where pg_temp.menu_of(o.id) is distinct from o.menu$$,
  'with the seed''s switches, every person''s menu is exactly what the old rule gave');
select is(pg_temp.has_money(pg_temp.p('priya')), true, 'default: office sees Money');
select is(pg_temp.has_money(pg_temp.p('tom')), false, 'default: a tech doesn''t see Money');
select is(pg_temp.has_money(pg_temp.p('dana')), true, 'default: an admin sees Money');
select is(pg_temp.money_row(pg_temp.p('tom')), 'false/-/false/false/Money is only for the office.',
          'default: Dana''s list for Tom: Money not changeable, today''s reason');
select is(pg_temp.money_row(pg_temp.p('priya')), 'true/-/true/true/-',
          'default: Dana''s list for Priya: Money shown and changeable');

-- Customers and Scheduling don't follow 'customers' / 'schedule': a tech without them sees them.
select ok(pg_temp.menu_of(pg_temp.p('tom')) @> array['customers', 'scheduling'],
          'a tech without customers or schedule still sees Customers and Scheduling');
select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('priya'), 'customers', false)$$);
select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('priya'), 'schedule', false)$$);
select ok(pg_temp.menu_of(pg_temp.p('priya')) @> array['customers', 'scheduling'],
          'office with customers and schedule off still sees Customers and Scheduling');
select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('priya'), 'customers', null)$$);
select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('priya'), 'schedule', null)$$);

-- ================================================================ a tech with billing on

select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('tom'), 'billing', true)$$);
select is(pg_temp.has_money(pg_temp.p('tom')), true, 'Tom (tech) with billing on sees Money');
select is(pg_temp.has_money(pg_temp.p('marcus')), false, 'Marcus (tech, default) still doesn''t');
select is(pg_temp.money_row(pg_temp.p('tom')), 'true/-/true/true/-',
          'Dana''s list for Tom: Money shown, changeable, no reason');
-- His own menu choice still works on top: hidden, then back.
select lives_ok($$select pg_temp.as_dana('select public.foundation_set_person_menu(pg_temp.p(''tom''), ''money'', false)')$$,
                'Dana hides Money for Tom');
select is(pg_temp.has_money(pg_temp.p('tom')), false, 'Tom''s own choice hides Money');
select is((select array_agg(module_code || '=' || shown) from public.person_menu where user_id = pg_temp.p('tom')
           and module_code = 'money'), array['money=false'], 'the choice is stored');
select lives_ok($$select pg_temp.as_dana('select public.foundation_set_person_menu(pg_temp.p(''tom''), ''money'', true)')$$,
                'Dana shows Money for Tom again');
select is(pg_temp.has_money(pg_temp.p('tom')), true, 'Tom sees Money again');
select is((select count(*) from public.person_menu where user_id = pg_temp.p('tom') and module_code = 'money'),
          0::bigint, 'shown is the default for someone who may bill: nothing stored');
-- Billing off again: Money goes, and can't be shown.
select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('tom'), 'billing', null)$$);
select is(pg_temp.has_money(pg_temp.p('tom')), false, 'Tom''s switch back to default: no Money');
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.foundation_set_person_menu(pg_temp.p('tom'), 'money', true)$$,
                 '23514', 'Money is only for the office.', 'a tech without billing can''t be shown Money');
select pg_temp.sign_out();

-- The shop's default for techs works too.
select pg_temp.as_dana($$select public.foundation_set_role_permission('tech', 'billing', true)$$);
select is(pg_temp.has_money(pg_temp.p('marcus')), true, 'techs'' shop default billing on: Marcus sees Money');
select is(pg_temp.has_money(pg_temp.p('otto')), false, 'Other Shop''s tech is unaffected');
select pg_temp.as_dana($$select public.foundation_set_role_permission('tech', 'billing', null)$$);
select is(pg_temp.has_money(pg_temp.p('marcus')), false, 'shop default back: Marcus doesn''t');

-- ================================================================ an office person with billing off

select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('priya'), 'billing', false)$$);
select is(pg_temp.has_money(pg_temp.p('priya')), false, 'Priya (office) with billing off doesn''t see Money');
select is(pg_temp.money_row(pg_temp.p('priya')),
          'false/-/false/false/Money needs the invoices and payments permission.',
          'Dana''s list for Priya: Money not changeable, with the reason');
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.foundation_set_person_menu(pg_temp.p('priya'), 'money', true)$$,
                 '23514', 'Money needs the invoices and payments permission.',
                 'Money can''t be shown to an office person without billing');
select lives_ok($$select public.foundation_set_person_menu(pg_temp.p('priya'), 'money', false)$$,
                'hiding it is fine (nothing to store: it''s already the default)');
select pg_temp.sign_out();
select is((select count(*) from public.person_menu where user_id = pg_temp.p('priya') and module_code = 'money'),
          0::bigint, 'nothing stored for Priya''s Money');
-- Our side can't store "shown" for her either.
select throws_ok(
  $$insert into public.person_menu (client_id, user_id, module_code, shown)
    values (pg_temp.p('gr'), pg_temp.p('priya'), 'money', true)$$,
  '23514', 'Money needs the invoices and payments permission.', 'the row rule holds for our side too');
-- The shop's default for office off: every office person loses Money; an admin never does.
select pg_temp.as_dana($$select public.foundation_set_person_permission(pg_temp.p('priya'), 'billing', null)$$);
select is(pg_temp.has_money(pg_temp.p('priya')), true, 'Priya''s switch back to default: Money is back');
select pg_temp.as_dana($$select public.foundation_set_role_permission('office', 'billing', false)$$);
select is(pg_temp.has_money(pg_temp.p('priya')), false, 'office shop default billing off: Priya doesn''t see Money');
select is(pg_temp.has_money(pg_temp.p('dana')), true, 'an admin always sees Money');
select pg_temp.as_dana($$select public.foundation_set_role_permission('office', 'billing', null)$$);

-- ================================================================ other people's switches

-- Other Shop's switches don't reach Grand River, and the other way round.
select pg_temp.sign_in(pg_temp.p('olive'));
select public.foundation_set_person_permission(pg_temp.p('otto'), 'billing', true);
select pg_temp.sign_out();
select is(pg_temp.has_money(pg_temp.p('otto')), true, 'Otto with billing on sees Money');
select is(pg_temp.has_money(pg_temp.p('tom')), false, 'Tom is unaffected by Other Shop''s switch');

-- An invited office person can't bill yet, so no Money.
update public.users set status = 'invited' where id = pg_temp.p('priya');
select is(pg_temp.has_money(pg_temp.p('priya')), false, 'an invited office person has no Money until they choose a password');
update public.users set status = 'active' where id = pg_temp.p('priya');

-- The two helpers are internal.
select is_empty(
  $$select f from unnest(array['foundation_person_can(uuid,uuid,text)', 'foundation_money_refusal(uuid,uuid)']) f
    where has_function_privilege('anon', 'public.' || f, 'execute')
       or has_function_privilege('authenticated', 'public.' || f, 'execute')
       or has_function_privilege('service_role', 'public.' || f, 'execute')$$,
  'foundation_person_can and foundation_money_refusal: internal only');

select * from finish();
rollback;
