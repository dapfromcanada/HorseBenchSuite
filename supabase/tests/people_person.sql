-- A person makes every change to certifications, certification kinds and the "we don't track
-- certifications" choice; an agent (a token with the hbs_agent mark) is refused with "A person has
-- to do this." Derek, outside audit C2 (2026-12-12); foundation SPEC "A person approves".
-- Each change tried as Priya (office) with the mark (refused) and without it (allowed).
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

-- The same person's token with the agent mark, at the top level or in app_metadata.
create function pg_temp.sign_in_agent(uid uuid, in_app_metadata boolean default false)
returns void language plpgsql as $$
begin
  if in_app_metadata then
    perform set_config('request.jwt.claims',
                       json_build_object('sub', uid, 'role', 'authenticated',
                                         'app_metadata', json_build_object('hbs_agent', true))::text, true);
  else
    perform set_config('request.jwt.claims',
                       json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)::text, true);
  end if;
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- ---------------------------------------------------------------- Grand River (read as postgres)

create temporary table ids as select
  (select (now() at time zone time_zone)::date from public.clients
    where id = 'd1000000-0000-4000-8000-000000000000') as day,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Welding') as weld,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Forklift') as fork,
  (select id from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000005'
      and kind_id = (select id from public.certification_kinds
                     where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Lockout/tagout')) as tom_lot;
grant select on ids to authenticated;

select ok((select tom_lot is not null and weld is not null and fork is not null from ids),
          'the seed has Tom''s Lockout/tagout and the Welding and Forklift kinds');
select is((select count(*) from public.person_certifications
           where user_id = 'd1000000-0000-4000-8000-000000000008' and kind_id = (select weld from ids)),
          0::bigint, 'Jordan has no Welding yet');

-- The settings row is made in the test, so "add" can be tried whatever the seed holds.
delete from public.people_settings where client_id = 'd1000000-0000-4000-8000-000000000000';

create temporary table counts as select
  (select count(*) from public.certification_kinds) as kinds,
  (select count(*) from public.person_certifications) as certs,
  (select count(*) from public.people_settings) as settings;

-- ---------------------------------------------------------------- an agent (Priya's token, marked)

select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, day from ids$$,
  '42501', 'A person has to do this.', 'an agent can''t add a certification');
select throws_ok(
  $$update public.person_certifications set expires_on = (select day from ids) + 3650
    where id = (select tom_lot from ids)$$,
  '42501', 'A person has to do this.', 'an agent can''t change a certification');
select throws_ok(
  $$delete from public.person_certifications where id = (select tom_lot from ids)$$,
  '42501', 'A person has to do this.', 'an agent can''t remove a certification');
select throws_ok(
  $$insert into public.certification_kinds (name) values ('Crane')$$,
  '42501', 'A person has to do this.', 'an agent can''t add a certification kind');
select throws_ok(
  $$update public.certification_kinds set notes = 'agent was here' where id = (select fork from ids)$$,
  '42501', 'A person has to do this.', 'an agent can''t change a certification kind');
select throws_ok(
  $$update public.certification_kinds set archived_at = now() where id = (select fork from ids)$$,
  '42501', 'A person has to do this.', 'an agent can''t archive a certification kind');
select throws_ok(
  $$delete from public.certification_kinds where id = (select fork from ids)$$,
  '42501', 'A person has to do this.', 'an agent can''t remove a certification kind');
select throws_ok(
  $$insert into public.people_settings (tracks_certifications) values (false)$$,
  '42501', 'A person has to do this.', 'an agent can''t choose "we don''t track certifications"');
select pg_temp.sign_out();

-- The mark in app_metadata counts the same; and an admin's token, marked, is refused too.
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002', true);
select throws_ok(
  $$update public.person_certifications set note = 'agent' where id = (select tom_lot from ids)$$,
  '42501', 'A person has to do this.', 'the mark in app_metadata: an agent can''t change a certification');
select pg_temp.sign_out();
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000001');
select throws_ok(
  $$insert into public.certification_kinds (name) values ('Crane')$$,
  '42501', 'A person has to do this.', 'an agent with Dana''s (admin) token can''t add a kind');
select pg_temp.sign_out();

select ok((select kinds = (select count(*) from public.certification_kinds)
              and certs = (select count(*) from public.person_certifications)
              and settings = (select count(*) from public.people_settings) from counts),
          'nothing changed after every refused try by an agent');
select is((select expires_on from public.person_certifications where id = (select tom_lot from ids))
            is distinct from (select day from ids) + 3650, true,
          'Tom''s Lockout/tagout dates are unchanged');
select is((select archived_at from public.certification_kinds where id = (select fork from ids)), null,
          'Forklift is not archived');

-- ---------------------------------------------------------------- Priya herself (no mark): as today

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, day from ids$$,
  'Priya adds a certification');
select lives_ok(
  $$update public.person_certifications set expires_on = (select day from ids) + 3650
    where id = (select tom_lot from ids)$$,
  'Priya changes a certification');
select lives_ok(
  $$delete from public.person_certifications where id = (select tom_lot from ids)$$,
  'Priya removes a certification');
select lives_ok(
  $$insert into public.certification_kinds (name) values ('Crane')$$,
  'Priya adds a certification kind');
select lives_ok(
  $$update public.certification_kinds set notes = 'yard only' where id = (select fork from ids)$$,
  'Priya changes a certification kind');
select lives_ok(
  $$update public.certification_kinds set archived_at = now() where id = (select fork from ids)$$,
  'Priya archives a certification kind');
select throws_ok(
  $$delete from public.certification_kinds where id = (select fork from ids)$$,
  '42501', 'Certifications can''t be deleted. Archive it instead.',
  'Priya still gets the usual answer for deleting a kind');
select lives_ok(
  $$insert into public.people_settings (tracks_certifications) values (false)$$,
  'Priya chooses "we don''t track certifications"');
select lives_ok(
  $$update public.people_settings set tracks_certifications = true$$,
  'Priya changes the choice back');
select pg_temp.sign_out();

select * from finish();
rollback;
