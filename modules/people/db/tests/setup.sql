-- People's setup step "Certifications" (modules/people/SPEC.md, "Setup step"; docs/CONTRACTS.md
-- §9): not done for a brand-new business, done after one kind or "we don't track", done for both
-- fake shops. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, 'active');
$$;

-- UNTIL THE SEED HAS THEM: the fake shops' certification kinds, as in
-- supabase/seed/data/certifications.json. Only where missing.
insert into public.certification_kinds (client_id, name)                                          -- UNTIL THE SEED HAS THEM
select v.c, v.n from (values                                                                     -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000'::uuid, 'CNC lathe'), ('d1000000-0000-4000-8000-000000000000', 'CNC mill'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Forklift'), ('d1000000-0000-4000-8000-000000000000', 'Hydraulics repair'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Lockout/tagout'), ('d1000000-0000-4000-8000-000000000000', 'Manual machining'), -- UNTIL THE SEED HAS THEM
  ('d1000000-0000-4000-8000-000000000000', 'Welding'), ('d2000000-0000-4000-8000-000000000000', 'Welding') -- UNTIL THE SEED HAS THEM
) v(c, n)                                                                                        -- UNTIL THE SEED HAS THEM
where not exists (select 1 from public.certification_kinds k where k.client_id = v.c and k.name = v.n); -- UNTIL THE SEED HAS THEM

-- ---------------------------------------------------------------- registered

select is((select array[title, screen] from public.setup_steps where module = 'people'),
          array['Certifications', '/m/people/certifications'], 'people''s setup step "Certifications" is registered');
select ok((select not required and not add_on and after = array['foundation'] from public.setup_steps where module = 'people'),
          'not required, not an add-on, after foundation');
select ok((select core from public.modules where code = 'people'), 'people is registered as core');
select is((select version from public.module_versions where module = 'people'), '0.1.0', 'module_versions: people 0.1.0');

-- ---------------------------------------------------------------- the fake shops: done

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select results_eq($$select done, missing from public.people_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Grand River: done');
select ok((select done from public.foundation_setup_overview() where module = 'people'),
          'Grand River''s setup list shows Certifications done');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select results_eq($$select done, missing from public.people_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Other Shop: done (asked by its tech)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a brand-new business

insert into public.clients (id, name, plan_code) values ('c5000000-0000-4000-8000-0000000000c5', 'People Setup P', 'team_5');
select public.foundation_turn_module_on('c5000000-0000-4000-8000-0000000000c5', m.code) from public.modules m where m.core;
select pg_temp.make_user('c5000000-0000-4000-8000-0000000005c1', 'c5000000-0000-4000-8000-0000000000c5',
                         'owner@people-p.test', 'Pat Owner', 'owner');
insert into public.clients (id, name, plan_code) values ('c6000000-0000-4000-8000-0000000000c6', 'People Setup Q', 'team_5');
select pg_temp.make_user('c6000000-0000-4000-8000-0000000006c1', 'c6000000-0000-4000-8000-0000000000c6',
                         'owner@people-q.test', 'Quinn Owner', 'owner');

select pg_temp.sign_in('c5000000-0000-4000-8000-0000000005c1');
select results_eq($$select done, missing from public.people_setup_status()$$,
                  $$values (false, array['Add the certifications your people hold, or say you don''t track them.'])$$,
                  'a brand-new business: not done, with the missing line');
select results_eq(
  $$select done, missing, required, can_start from public.foundation_setup_overview() where module = 'people'$$,
  $$values (false, array['Add the certifications your people hold, or say you don''t track them.'], false, false)$$,
  'the setup list carries it: not done, not required, can''t start before Business details');
select lives_ok($$insert into public.certification_kinds (name) values ('Forklift')$$, 'the admin adds one kind');
select results_eq($$select done, missing from public.people_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'after one kind: done');
update public.certification_kinds set archived_at = now();
select ok(not (select done from public.people_setup_status()), 'its only kind archived: not done again');
select pg_temp.sign_out();

select pg_temp.sign_in('c6000000-0000-4000-8000-0000000006c1');
select ok(not (select done from public.people_setup_status()), 'another brand-new business: not done');
select lives_ok($$insert into public.people_settings (tracks_certifications) values (true)$$,
                'it says it does track certifications (none added yet)');
select ok(not (select done from public.people_setup_status()), 'tracks them but none added: not done');
select lives_ok($$update public.people_settings set tracks_certifications = false$$,
                'it chooses "We don''t track certifications"');
select results_eq($$select done, missing from public.people_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'after "we don''t track": done');
select pg_temp.sign_out();

select pg_temp.sign_in('c5000000-0000-4000-8000-0000000005c1');
select ok(not (select done from public.people_setup_status()),
          'one business''s "we don''t track" doesn''t make another''s done');
select pg_temp.sign_out();

select is((select count(*) from public.people_setup_status()), 0::bigint, 'nobody signed in: no row');

select * from finish();
rollback;
