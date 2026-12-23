-- What people's screens need from foundation (Phase 5 slice 5.1 step 2; mail from people,
-- 2026-12-19; SPEC_DRAFT_5_1 Screens and tests: "Invite limit", Person page actions).
--
-- 1. The plan's people limit. A seat is a person who is active or invited; a disabled person
--    holds none. foundation_add_invited_user_within_plan (our side, called by invite-user)
--    saves past the limit and records it (slice 5.10); foundation_plan_refusal still says when
--    the shop is at its limit (or null when there's room).
-- 2. foundation_set_person_role(user_id, role): admin only, own business, audited.
-- 3. foundation_set_person_status(user_id, 'active' | 'disabled'): the same. Turning back on a
--    person who never chose a password puts them back to 'invited'; it takes a seat, so past
--    the limit it is saved and recorded too (slice 5.10).
-- 4. foundation_person_in_business(client_id, user_id): our side's lookup for "Send invite again".
--
-- Uses the seed: Dana (admin), Priya (office), Marcus and Tom (techs) of Grand River (8 people,
-- team_10); Olive (admin) and Otto (tech) of Other Shop. Plus people and a plan made here.
-- Everything is rolled back.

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

create function pg_temp.p(who text) returns uuid language sql immutable as $$
  select case who
    when 'gr'     then 'd1000000-0000-4000-8000-000000000000'
    when 'os'     then 'd2000000-0000-4000-8000-000000000000'
    when 'dana'   then 'd1000000-0000-4000-8000-000000000001'
    when 'priya'  then 'd1000000-0000-4000-8000-000000000002'
    when 'marcus' then 'd1000000-0000-4000-8000-000000000003'
    when 'tom'    then 'd1000000-0000-4000-8000-000000000005'
    when 'olive'  then 'd2000000-0000-4000-8000-000000000001'
    when 'otto'   then 'd2000000-0000-4000-8000-000000000002'
    when 'new1'   then '73000000-0000-4000-8000-000000000001'
    when 'new2'   then '73000000-0000-4000-8000-000000000002'
    when 'new3'   then '73000000-0000-4000-8000-000000000003'
    when 'over1'  then '73000000-0000-4000-8000-000000000004'
  end::uuid
$$;

-- An Auth user with no business yet (a future invitee), no password.
create function pg_temp.make_auth_user(uid uuid, mail text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail, '');
$$;

-- Passwords as this test needs them (the full run gives the seed people test passwords first):
-- Tom has none, so turned back on he is invited again.
update auth.users set encrypted_password = '' where id = pg_temp.p('tom');

select pg_temp.make_auth_user(pg_temp.p('new1'), 'new1@people-actions.test');
select pg_temp.make_auth_user(pg_temp.p('new2'), 'new2@people-actions.test');
select pg_temp.make_auth_user(pg_temp.p('new3'), 'new3@people-actions.test');
select pg_temp.make_auth_user(pg_temp.p('over1'), 'over1@people-actions.test');

-- Our side's invite, through the limit.
create function pg_temp.invite(who text) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in_as('service_role');
  perform public.foundation_add_invited_user_within_plan(
    pg_temp.p('gr'), pg_temp.p(who), who || '@people-actions.test', 'New ' || who, 'tech');
  perform pg_temp.sign_out();
end $$;

create function pg_temp.audit_rows(target uuid) returns bigint language sql as $$
  select count(*) from public.audit_log where table_name = 'users' and row_id = target::text
    and action = 'update'
$$;

-- ================================================================ 1. the plan's people limit

select is((select count(*) from public.users where client_id = pg_temp.p('gr')
           and status in ('active', 'invited')), 8::bigint,
          'seed: Grand River has 8 people (active or invited)');
select is(public.foundation_plan_refusal(pg_temp.p('gr')), null,
          'Grand River (team_10, 8 people): there is room');

-- A plan with room for exactly one more.
insert into public.plans (code, name, price_cents, currency, max_people)
values ('zz_test_9', 'Test plan of 9', 0, 'CAD', 9);
update public.clients set plan_code = 'zz_test_9' where id = pg_temp.p('gr');

select lives_ok($$select pg_temp.invite('new1')$$, 'one under the limit (8 of 9): the invite is allowed');
select is((select status from public.users where id = pg_temp.p('new1')), 'invited',
          'the person is added, invited');
select is(public.foundation_plan_refusal(pg_temp.p('gr')),
          'Your plan allows 9 people. Contact us to add more.',
          'at the limit (9 of 9): foundation_plan_refusal says why');

select pg_temp.sign_in_as('service_role');
select lives_ok(
  $$select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('over1'),
      'over1@people-actions.test', 'New over1', 'tech')$$,
  'past the limit (10 of 9): the invite is saved');
select pg_temp.sign_out();
select is((select status from public.users where id = pg_temp.p('over1')), 'invited',
          'the person past the limit is added, invited');
select is((select count(*) from public.foundation_plan_overages where person_id = pg_temp.p('over1')), 1::bigint,
          'one overage row is written');
-- Slice 5.10: take over1 out again, so the rest of this file runs as before.
delete from public.foundation_plan_overages where person_id = pg_temp.p('over1');
delete from public.users where id = pg_temp.p('over1');

-- A disabled person holds no seat.
update public.users set status = 'disabled' where id = pg_temp.p('tom');
select is(public.foundation_plan_refusal(pg_temp.p('gr')), null,
          'a disabled person holds no seat: room again');
select lives_ok($$select pg_temp.invite('new2')$$, 'with Tom turned off, the next invite is allowed');

-- One person: the sentence says "person".
update public.plans set max_people = 1 where code = 'zz_test_9';
select is(public.foundation_plan_refusal(pg_temp.p('gr')),
          'Your plan allows 1 person. Contact us to add more.',
          'a plan for one person: "1 person"');
update public.plans set max_people = 9 where code = 'zz_test_9';

select is(public.foundation_plan_refusal('79999999-0000-4000-8000-000000000000'), null,
          'no such business: no limit sentence (the add itself refuses it)');

-- Only our side can add within the plan; the app can't run either function.
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok(
  $$select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('new3'),
      'new3@people-actions.test', 'New new3', 'tech')$$,
  '42501', null, 'an admin can''t call the our-side add directly');
select throws_ok($$select public.foundation_plan_refusal(pg_temp.p('gr'))$$,
                 '42501', null, 'an admin can''t call foundation_plan_refusal directly');
select pg_temp.sign_out();
select pg_temp.sign_in_as('anon');
select throws_ok(
  $$select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('new3'),
      'new3@people-actions.test', 'New new3', 'tech')$$,
  '42501', null, 'anon can''t call the our-side add');
select pg_temp.sign_out();

-- Back to the real plan for the rest (Grand River: 9 people of 10; Tom is off).
update public.clients set plan_code = 'team_10' where id = pg_temp.p('gr');

-- With room, the within-plan add keeps every check of the plain add.
select pg_temp.sign_in_as('service_role');
select throws_ok(
  $$select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('new1'),
      'new1@people-actions.test', 'New new1', 'tech')$$,
  '23505', 'This person already belongs to a business.', 'within plan: the same person twice is refused');
select throws_ok(
  $$select public.foundation_add_invited_user_within_plan('79999999-0000-4000-8000-000000000000',
      pg_temp.p('new3'), 'new3@people-actions.test', 'New new3', 'tech')$$,
  'P0002', 'There is no such business.', 'within plan: no such business');
select pg_temp.sign_out();

-- ================================================================ 4. our side's lookup

select pg_temp.sign_in_as('service_role');
select results_eq(
  $$select email, full_name, status from public.foundation_person_in_business(pg_temp.p('gr'), pg_temp.p('new1'))$$,
  $$values ('new1@people-actions.test'::text, 'New new1'::text, 'invited'::text)$$,
  'lookup: a person in the business');
select is_empty(
  $$select * from public.foundation_person_in_business(pg_temp.p('gr'), pg_temp.p('otto'))$$,
  'lookup: a person of another business gives nothing');
select is_empty(
  $$select * from public.foundation_person_in_business(pg_temp.p('gr'), '79999999-0000-4000-8000-000000000009')$$,
  'lookup: nobody with that id gives nothing');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select * from public.foundation_person_in_business(pg_temp.p('gr'), pg_temp.p('new1'))$$,
                 '42501', null, 'the app can''t run the lookup');
select pg_temp.sign_out();

-- ================================================================ 2. change role

-- Who may: only an admin, only in their own business.
select pg_temp.sign_in(pg_temp.p('priya'));
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), 'office')$$,
                 '42501', 'Only an admin can change this.', 'office can''t change a role');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('marcus'));
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), 'owner')$$,
                 '42501', 'Only an admin can change this.', 'a tech can''t make themself admin');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('otto'), 'office')$$,
                 '42501', 'That person isn''t in this business.', 'an admin can''t change another business''s person');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('olive'));
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('dana'), 'tech')$$,
                 '42501', 'That person isn''t in this business.', 'the other admin can''t reach Grand River');
select pg_temp.sign_out();
select pg_temp.sign_in_as('anon');
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), 'office')$$,
                 '42501', null, 'anon can''t run it');
select pg_temp.sign_out();
select pg_temp.sign_in_as('service_role');
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), 'office')$$,
                 '42501', 'Only an admin can change this.', 'the service key is nobody''s admin');
select pg_temp.sign_out();
select is((select role from public.users where id = pg_temp.p('marcus')), 'tech',
          'after the refusals Marcus is still a tech');

-- Bad input.
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), 'boss')$$,
                 'P0002', 'There is no such role.', 'an unknown role is refused');
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), null)$$,
                 'P0002', 'There is no such role.', 'no role is refused');
select pg_temp.sign_out();

-- It works, and it's audited with who did it.
select is(pg_temp.audit_rows(pg_temp.p('marcus')), 0::bigint, 'no change rows for Marcus yet');
select pg_temp.sign_in(pg_temp.p('dana'));
select lives_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), 'office')$$,
                'Dana makes Marcus office');
select pg_temp.sign_out();
select is((select role from public.users where id = pg_temp.p('marcus')), 'office', 'Marcus is office now');
select results_eq(
  $$select actor_user_id, action, changes -> 'old' ->> 'role', changes -> 'new' ->> 'role'
    from public.audit_log where table_name = 'users' and row_id = pg_temp.p('marcus')::text
      and action = 'update'$$,
  $$values (pg_temp.p('dana'), 'update'::text, 'tech'::text, 'office'::text)$$,
  'one audit row: Dana changed Marcus from tech to office');
select pg_temp.sign_in(pg_temp.p('dana'));
select lives_ok($$select public.foundation_set_person_role(pg_temp.p('marcus'), 'office')$$,
                'the same role again is fine');
select pg_temp.sign_out();
select is(pg_temp.audit_rows(pg_temp.p('marcus')), 1::bigint, 'the same role again adds no audit row');

-- An admin can make another admin, and an invited person's role can change too.
select pg_temp.sign_in(pg_temp.p('dana'));
select lives_ok($$select public.foundation_set_person_role(pg_temp.p('priya'), 'owner')$$, 'Dana makes Priya an admin');
select lives_ok($$select public.foundation_set_person_role(pg_temp.p('new1'), 'office')$$, 'an invited person''s role can change');
select pg_temp.sign_out();
select is((select role from public.users where id = pg_temp.p('priya')), 'owner', 'Priya is an admin');

-- At least one admin: Olive is Other Shop's only admin.
select pg_temp.sign_in(pg_temp.p('olive'));
select throws_ok($$select public.foundation_set_person_role(pg_temp.p('olive'), 'office')$$,
                 '23514', 'This business needs at least one admin.', 'the only admin can''t step down');
select pg_temp.sign_out();
-- With two admins, one may step down.
select pg_temp.sign_in(pg_temp.p('dana'));
select lives_ok($$select public.foundation_set_person_role(pg_temp.p('priya'), 'office')$$,
                'with two admins, one can go back to office');
select pg_temp.sign_out();

-- ================================================================ 3. turn off, turn back on

select pg_temp.sign_in(pg_temp.p('priya'));
select throws_ok($$select public.foundation_set_person_status(pg_temp.p('marcus'), 'disabled')$$,
                 '42501', 'Only an admin can change this.', 'office can''t turn someone off');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.foundation_set_person_status(pg_temp.p('otto'), 'disabled')$$,
                 '42501', 'That person isn''t in this business.', 'an admin can''t turn off another business''s person');
select throws_ok($$select public.foundation_set_person_status(pg_temp.p('marcus'), 'invited')$$,
                 'P0002', 'There is no such status.', '''invited'' can''t be chosen');
select throws_ok($$select public.foundation_set_person_status(pg_temp.p('marcus'), 'gone')$$,
                 'P0002', 'There is no such status.', 'an unknown status is refused');
select throws_ok($$select public.foundation_set_person_status(pg_temp.p('marcus'), null)$$,
                 'P0002', 'There is no such status.', 'no status is refused');
select pg_temp.sign_out();
select pg_temp.sign_in_as('anon');
select throws_ok($$select public.foundation_set_person_status(pg_temp.p('marcus'), 'disabled')$$,
                 '42501', null, 'anon can''t run it');
select pg_temp.sign_out();

-- Turn off, audited.
select pg_temp.sign_in(pg_temp.p('dana'));
select is(public.foundation_set_person_status(pg_temp.p('marcus'), 'disabled'), 'disabled',
          'Dana turns Marcus off: the answer is ''disabled''');
select pg_temp.sign_out();
select is((select status from public.users where id = pg_temp.p('marcus')), 'disabled', 'Marcus is off');
select results_eq(
  $$select actor_user_id, changes -> 'old' ->> 'status', changes -> 'new' ->> 'status'
    from public.audit_log where table_name = 'users' and row_id = pg_temp.p('marcus')::text
    order by id desc limit 1$$,
  $$values (pg_temp.p('dana'), 'active'::text, 'disabled'::text)$$,
  'audit: Dana turned Marcus off');

-- Back on: with a password, active; without one, invited.
update auth.users set encrypted_password = 'a-password-hash' where id = pg_temp.p('marcus');
select pg_temp.sign_in(pg_temp.p('dana'));
select is(public.foundation_set_person_status(pg_temp.p('marcus'), 'active'), 'active',
          'Marcus (has a password) back on: active');
select is(public.foundation_set_person_status(pg_temp.p('marcus'), 'active'), 'active',
          'turning on someone already on: still active');
select is(public.foundation_set_person_status(pg_temp.p('new1'), 'disabled'), 'disabled',
          'an invited person can be turned off');
select is(public.foundation_set_person_status(pg_temp.p('new1'), 'active'), 'invited',
          'turned back on, a person who never chose a password is invited again');
select is(public.foundation_set_person_status(pg_temp.p('new1'), 'active'), 'invited',
          'turning on an invited person: still invited');
select pg_temp.sign_out();
select is((select status from public.users where id = pg_temp.p('new1')), 'invited', 'new1 is invited');
select is(pg_temp.audit_rows(pg_temp.p('marcus')), 3::bigint,
          'Marcus has 3 audit rows: the role change, off, on ("already on" adds none)');

-- At least one admin: the only admin can't turn themself off.
select pg_temp.sign_in(pg_temp.p('olive'));
select throws_ok($$select public.foundation_set_person_status(pg_temp.p('olive'), 'disabled')$$,
                 '23514', 'This business needs at least one admin.', 'the only admin can''t turn themself off');
select pg_temp.sign_out();

-- Turning back on takes a seat: past the limit it's saved and recorded. Fill Grand River's plan of 10 (Tom off).
select lives_ok($$select pg_temp.invite('new3')$$, 'a 10th person is invited');
select is((select count(*) from public.users where client_id = pg_temp.p('gr')
           and status in ('active', 'invited')), 10::bigint, 'Grand River: 10 people of 10, Tom off');
select pg_temp.sign_in(pg_temp.p('dana'));
select is(public.foundation_set_person_status(pg_temp.p('tom'), 'active'), 'invited',
          'at the limit, turning someone back on is saved (no password yet: invited)');
select pg_temp.sign_out();
select is((select status from public.users where id = pg_temp.p('tom')), 'invited', 'Tom is back: 11 people on a plan of 10');
select pg_temp.sign_in(pg_temp.p('dana'));
select is(public.foundation_set_person_status(pg_temp.p('new2'), 'disabled'), 'disabled', 'Dana turns off new2: a seat frees');
select is(public.foundation_set_person_status(pg_temp.p('tom'), 'active'), 'invited',
          'Tom is already back on: no change (invited)');
select pg_temp.sign_out();

-- ================================================================ grants

select is_empty(
  $$select f from unnest(array[
      'foundation_set_person_role(uuid,text)', 'foundation_set_person_status(uuid,text)']) f
    where has_function_privilege('anon', 'public.' || f, 'execute')
       or not has_function_privilege('authenticated', 'public.' || f, 'execute')$$,
  'the two admin functions: closed to anon, open to signed-in people (they check admin themselves)');
select is_empty(
  $$select f from unnest(array[
      'foundation_plan_refusal(uuid)', 'foundation_person_in_business(uuid,uuid)',
      'foundation_add_invited_user_within_plan(uuid,uuid,text,text,text)']) f
    where has_function_privilege('anon', 'public.' || f, 'execute')
       or has_function_privilege('authenticated', 'public.' || f, 'execute')
       or not has_function_privilege('service_role', 'public.' || f, 'execute')$$,
  'the three our-side functions: service key only');

select * from finish();
rollback;
