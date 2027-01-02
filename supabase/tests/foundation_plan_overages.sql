-- Slice 5.10 (Derek approved 2026-12-23): past the plan's people limit is saved and recorded, and
-- Cancel invite.
--
-- 1. An invite or Turn back on that leaves the shop over its plan is saved, and writes one
--    foundation_plan_overages row in the same save (one per save, not one a day).
-- 2. No shop reads, adds, changes or deletes an overage row, its own included. Our side
--    (service key) reads them and sets emailed_at.
-- 3. foundation_plan_over_sentence: the sentence the admin sees, or null within the plan.
-- 4. foundation_cancel_invite_refusal: why an invite can't be cancelled, or null.
-- 5. foundation_undo_plan_overage: a rolled-back invite takes its overage row with it (design B).
--
-- Uses the seed: Grand River (8 people), Dana (admin), Priya (office), Tom (tech); Other Shop's
-- Olive (admin). Plus people and a test plan made here. Everything is rolled back.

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
    when 'gr'    then 'd1000000-0000-4000-8000-000000000000'
    when 'os'    then 'd2000000-0000-4000-8000-000000000000'
    when 'dana'  then 'd1000000-0000-4000-8000-000000000001'
    when 'priya' then 'd1000000-0000-4000-8000-000000000002'
    when 'tom'   then 'd1000000-0000-4000-8000-000000000005'
    when 'olive' then 'd2000000-0000-4000-8000-000000000001'
    when 'w1'    then '75100000-0000-4000-8000-000000000001'
    when 'o1'    then '75100000-0000-4000-8000-000000000002'
    when 'o2'    then '75100000-0000-4000-8000-000000000003'
    when 'seen'  then '75100000-0000-4000-8000-000000000004'
    when 'nobody' then '75100000-0000-4000-8000-0000000000ff'
  end::uuid
$$;

create function pg_temp.make_auth_user(uid uuid, mail text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail, '');
$$;
select pg_temp.make_auth_user(pg_temp.p(w), w || '@plan-overages.test') from unnest(array['w1', 'o1', 'o2', 'seen']) w;

-- The seed may hold overage rows of its own (shell's 5.10 seed: one emailed row per shop). Remember
-- them, so the counts below see only the rows this test makes. A transaction setting, so it reads
-- the same as service_role and when signed in.
select set_config('hbs.seeded_overages',
  coalesce((select string_agg(id::text, ',') from public.foundation_plan_overages), ''), true);
create function pg_temp.made_here(row_id uuid) returns boolean language sql stable as $$
  select not (row_id::text = any(string_to_array(current_setting('hbs.seeded_overages'), ',')))
$$;

create function pg_temp.overages() returns bigint language sql as $$
  select count(*) from public.foundation_plan_overages where client_id = 'd1000000-0000-4000-8000-000000000000' and pg_temp.made_here(id)
$$;

-- ================================================================ the table

select has_table('public', 'foundation_plan_overages', 'foundation_plan_overages exists');
select is((select array_agg(column_name::text order by column_name::text) from information_schema.columns
           where table_schema = 'public' and table_name = 'foundation_plan_overages'),
          array['at', 'by_user_id', 'client_id', 'email_claimed_at', 'emailed_at', 'id', 'people_count', 'person_id', 'plan_max_people'],
          'the overage table has its 9 columns (email_claimed_at since 0.14.1)');

-- ================================================================ 1. invite past the limit

select is((select count(*) from public.users where client_id = pg_temp.p('gr')
           and status in ('active', 'invited')), 8::bigint, 'seed: Grand River has 8 people');
insert into public.plans (code, name, price_cents, currency, max_people)
values ('zz_test_over', 'Test plan of 9', 0, 'CAD', 9);
update public.clients set plan_code = 'zz_test_over' where id = pg_temp.p('gr');

select pg_temp.sign_in_as('service_role');
select lives_ok($$select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('w1'),
                    'w1@plan-overages.test', 'Wendy Within', 'tech', pg_temp.p('dana'))$$,
                'within the plan (9 of 9): the invite is saved');
select pg_temp.sign_out();
select is(pg_temp.overages(), 0::bigint, 'within the plan: no overage row');
select is(public.foundation_plan_over_sentence(pg_temp.p('gr')), null, 'within the plan: no sentence');

select pg_temp.sign_in_as('service_role');
select lives_ok($$select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('o1'),
                    'o1@plan-overages.test', 'Oscar Over', 'tech', pg_temp.p('dana'))$$,
                'past the limit (10 of 9): the invite is saved');
select pg_temp.sign_out();
select is((select status from public.users where id = pg_temp.p('o1')), 'invited', 'Oscar is added, invited');
select results_eq(
  $$select client_id, person_id, people_count, plan_max_people, by_user_id, emailed_at is null
    from public.foundation_plan_overages where client_id = pg_temp.p('gr') and pg_temp.made_here(id)$$,
  $$values (pg_temp.p('gr'), pg_temp.p('o1'), 10, 9, pg_temp.p('dana'), true)$$,
  'one overage row: Grand River, Oscar, 10 people on a plan of 9, by Dana, not emailed yet');
select ok((select at from public.foundation_plan_overages where person_id = pg_temp.p('o1')) is not null,
          'the overage row has its time');
select is(public.foundation_plan_over_sentence(pg_temp.p('gr')),
          'You now have 10 people; your plan covers 9. We''ll contact you about your plan.',
          'our side: the sentence for 10 of 9');

-- The 5-argument call (our side's own tools) is recorded too, by nobody.
select pg_temp.sign_in_as('service_role');
select lives_ok($$select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('o2'),
                    'o2@plan-overages.test', 'Olga Over', 'tech')$$,
                'past the limit again (11 of 9), the 5-argument call: saved');
select pg_temp.sign_out();
select is(pg_temp.overages(), 2::bigint, 'one overage row each time a save goes past the plan, not one a day');
select is((select by_user_id from public.foundation_plan_overages where person_id = pg_temp.p('o2')), null,
          'the 5-argument call records no one as by_user_id');

-- ================================================================ 3. the sentence, for the admin

select pg_temp.sign_in(pg_temp.p('dana'));
select is(public.foundation_plan_over_sentence(),
          'You now have 11 people; your plan covers 9. We''ll contact you about your plan.',
          'Dana (admin) gets the sentence for her own shop');
select is(public.foundation_plan_over_sentence(pg_temp.p('gr')),
          'You now have 11 people; your plan covers 9. We''ll contact you about your plan.',
          'Dana may name her own shop too');
select throws_ok($$select public.foundation_plan_over_sentence(pg_temp.p('os'))$$, '42501', null,
                 'Dana can''t ask about another shop');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.p('priya'));
select throws_ok($$select public.foundation_plan_over_sentence()$$, '42501', null,
                 'Priya (office) can''t ask: admin only');
select pg_temp.sign_out();

-- ================================================================ 1. turn back on past the limit

select pg_temp.sign_in(pg_temp.p('dana'));
select is(public.foundation_set_person_status(pg_temp.p('tom'), 'disabled'), 'disabled', 'Dana turns Tom off (10 of 9)');
select pg_temp.sign_out();
select is(pg_temp.overages(), 2::bigint, 'turning off writes no overage row');
select pg_temp.sign_in(pg_temp.p('dana'));
select isnt(public.foundation_set_person_status(pg_temp.p('tom'), 'active'), 'disabled',
            'past the limit, Dana turns Tom back on: saved');
select is(public.foundation_plan_over_sentence(),
          'You now have 11 people; your plan covers 9. We''ll contact you about your plan.',
          'after Turn back on, Dana gets the sentence');
select pg_temp.sign_out();
select results_eq(
  $$select person_id, people_count, plan_max_people, by_user_id from public.foundation_plan_overages
    where client_id = pg_temp.p('gr') and person_id = pg_temp.p('tom')$$,
  $$values (pg_temp.p('tom'), 11, 9, pg_temp.p('dana'))$$,
  'Turn back on past the limit writes an overage row: Tom, 11 of 9, by Dana');
select is(pg_temp.overages(), 3::bigint, 'three overage rows now');

-- Within the plan, turning back on writes none.
update public.plans set max_people = 20 where code = 'zz_test_over';
select pg_temp.sign_in(pg_temp.p('dana'));
select is(public.foundation_set_person_status(pg_temp.p('tom'), 'disabled'), 'disabled', 'Tom off again');
select isnt(public.foundation_set_person_status(pg_temp.p('tom'), 'active'), 'disabled', 'Tom back on, within a plan of 20');
select is(public.foundation_plan_over_sentence(), null, 'within the plan: no sentence for Dana');
select pg_temp.sign_out();
select is(pg_temp.overages(), 3::bigint, 'within the plan, Turn back on writes no overage row');
update public.plans set max_people = 9 where code = 'zz_test_over';

-- ================================================================ 2. no shop reads or writes the rows

-- Other Shop gets a row of its own, so "its own included" is really tested.
insert into public.foundation_plan_overages (client_id, person_id, people_count, plan_max_people, by_user_id)
values (pg_temp.p('os'), pg_temp.p('olive'), 3, 2, pg_temp.p('olive'));

create function pg_temp.reads(uid uuid) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.sign_in(uid);
  select count(*) into n from public.foundation_plan_overages;
  perform pg_temp.sign_out();
  return n;
end $$;
select is(pg_temp.reads(pg_temp.p('dana')), 0::bigint, 'Dana (Grand River admin) reads 0 overage rows, her own shop''s included');
select is(pg_temp.reads(pg_temp.p('olive')), 0::bigint, 'Olive (Other Shop admin) reads 0 overage rows, her own shop''s included');
select is(pg_temp.reads(pg_temp.p('priya')), 0::bigint, 'Priya (office) reads 0 overage rows');
select is(pg_temp.reads(pg_temp.p('tom')), 0::bigint, 'Tom (tech) reads 0 overage rows');

select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$insert into public.foundation_plan_overages (people_count, plan_max_people) values (1, 1)$$,
                 '42501', null, 'Dana can''t add an overage row directly');
update public.foundation_plan_overages set emailed_at = now();
select is((select count(*) from public.foundation_plan_overages), 0::bigint, '(Dana still reads none)');
delete from public.foundation_plan_overages;
select pg_temp.sign_out();
select is(pg_temp.overages(), 3::bigint, 'Dana''s update and delete reached no row: all three are still there');
select is((select count(*) from public.foundation_plan_overages where client_id = pg_temp.p('gr') and emailed_at is not null and pg_temp.made_here(id)),
          0::bigint, 'and none was marked emailed by her');

select pg_temp.sign_in(pg_temp.p('olive'));
select throws_ok($$insert into public.foundation_plan_overages (people_count, plan_max_people) values (1, 1)$$,
                 '42501', null, 'Olive can''t add an overage row directly');
select pg_temp.sign_out();

select pg_temp.sign_in_as('anon');
select is((select count(*) from public.foundation_plan_overages), 0::bigint, 'a visitor reads 0 overage rows');
select throws_ok($$insert into public.foundation_plan_overages (client_id, people_count, plan_max_people)
                   values ('d1000000-0000-4000-8000-000000000000', 1, 1)$$,
                 '42501', null, 'a visitor can''t add an overage row');
select pg_temp.sign_out();

-- Our side (backoffice, with the service key) reads them all and marks them emailed.
select pg_temp.sign_in_as('service_role');
select is((select count(*) from public.foundation_plan_overages
           where client_id in (pg_temp.p('gr'), pg_temp.p('os')) and pg_temp.made_here(id)), 4::bigint,
          'our side reads every overage row (3 Grand River, 1 Other Shop)');
update public.foundation_plan_overages set emailed_at = now() where person_id = pg_temp.p('o2');
select pg_temp.sign_out();
select ok((select emailed_at from public.foundation_plan_overages where person_id = pg_temp.p('o2')) is not null,
          'our side marks a row emailed');

-- ================================================================ 5. a rolled-back invite takes its row with it

select pg_temp.sign_in_as('service_role');
select lives_ok($$select public.foundation_undo_plan_overage(pg_temp.p('o1'))$$,
                'our side removes a rolled-back invite''s overage row');
select lives_ok($$select public.foundation_undo_plan_overage(pg_temp.p('o2'))$$,
                'asking for an already-emailed row runs, and keeps it');
select pg_temp.sign_out();
select is((select count(*) from public.foundation_plan_overages where person_id = pg_temp.p('o1')), 0::bigint,
          'Oscar''s overage row (not emailed) is gone');
select is((select count(*) from public.foundation_plan_overages where person_id = pg_temp.p('o2')), 1::bigint,
          'Olga''s overage row (already emailed) stays: we were told');

-- ================================================================ 4. Cancel invite: can it be cancelled?

-- Seen: invited, but has signed in (followed the link) without choosing a password.
select pg_temp.sign_in_as('service_role');
select public.foundation_add_invited_user_within_plan(pg_temp.p('gr'), pg_temp.p('seen'),
         'seen@plan-overages.test', 'Sam Seen', 'tech', pg_temp.p('dana'));
select pg_temp.sign_out();
update auth.users set last_sign_in_at = now() where id = pg_temp.p('seen');
-- Olga has data: a menu choice points at her.
insert into public.person_menu (client_id, user_id, module_code, shown)
values (pg_temp.p('gr'), pg_temp.p('o2'), 'inventory', false);

select pg_temp.sign_in_as('service_role');
select is(public.foundation_cancel_invite_refusal(pg_temp.p('gr'), pg_temp.p('o1')), null,
          'Oscar (invited, never signed in, no data): his invite can be cancelled');
select is(public.foundation_cancel_invite_refusal(pg_temp.p('gr'), pg_temp.p('seen')),
          'Sam Seen has signed in. To change the email, contact us.',
          'Sam has signed in: refused, contact us');
select is(public.foundation_cancel_invite_refusal(pg_temp.p('gr'), pg_temp.p('priya')),
          'Only a person who is still invited can have the invite cancelled.',
          'Priya is active: refused');
select is(public.foundation_cancel_invite_refusal(pg_temp.p('gr'), pg_temp.p('o2')),
          'Olga Over already has work or records here, so the invite can''t be cancelled. Turn them off instead.',
          'Olga has data: refused, turn her off instead');
select is(public.foundation_cancel_invite_refusal(pg_temp.p('os'), pg_temp.p('o1')),
          'That person isn''t in this business.',
          'another shop asking about Oscar: not in this business');
select is(public.foundation_cancel_invite_refusal(pg_temp.p('gr'), pg_temp.p('nobody')),
          'That person isn''t in this business.',
          'nobody at all: the same answer (no probing)');
select pg_temp.sign_out();

-- And our side's undo does the cancel: Oscar is removed.
select pg_temp.sign_in_as('service_role');
select lives_ok($$select public.foundation_undo_invited_user(pg_temp.p('o1'))$$, 'our side''s undo removes Oscar''s invite');
select pg_temp.sign_out();
select is((select count(*) from public.users where id = pg_temp.p('o1')), 0::bigint, 'Oscar is gone');

-- ================================================================ who may call what

select is_empty(
  $$select f from unnest(array[
      'foundation_add_invited_user_within_plan(uuid,uuid,text,text,text,uuid)',
      'foundation_cancel_invite_refusal(uuid,uuid)', 'foundation_undo_plan_overage(uuid)']) f
    where has_function_privilege('anon', 'public.' || f, 'execute')
       or has_function_privilege('authenticated', 'public.' || f, 'execute')
       or not has_function_privilege('service_role', 'public.' || f, 'execute')$$,
  'the new our-side functions: service key only');
select ok(not has_function_privilege('anon', 'public.foundation_plan_over_sentence(uuid)', 'execute')
          and has_function_privilege('authenticated', 'public.foundation_plan_over_sentence(uuid)', 'execute')
          and has_function_privilege('service_role', 'public.foundation_plan_over_sentence(uuid)', 'execute'),
          'foundation_plan_over_sentence: closed to anon, open to signed-in people (it checks admin itself) and our side');

select pg_temp.sign_in(pg_temp.p('dana'));
select throws_ok($$select public.foundation_cancel_invite_refusal(pg_temp.p('gr'), pg_temp.p('seen'))$$,
                 '42501', null, 'Dana can''t call the cancel check directly (invite-user does)');
select pg_temp.sign_out();

-- ================================================================ the version

select is((select version from public.module_versions where module = 'foundation'), '0.17.2',
          'module_versions: foundation is 0.17.2 (0.13.0 over the plan and Cancel invite, 0.14.0 our side from the request, 0.14.1 the overage claim, 0.14.2 audit rows follow permissions, 0.14.3 every change needs a person, 0.14.4 certification audit rows, 0.14.5 saved certification warnings, 0.14.6 add a person words, 0.15.0 the manuals permission, 0.16.0 the stations and manufacturing permissions, 0.17.0 a scan station adds its scans, 0.17.1 audit rules for the Phase 6 tables, 0.17.2 the station keys audit rule)');

select * from finish();
rollback;
