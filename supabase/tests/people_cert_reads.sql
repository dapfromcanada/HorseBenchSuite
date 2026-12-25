-- Who reads other people's certifications (Derek, 2026-12-24, outside audit D5: they are personal,
-- "HR and boss"): an admin, and anyone with the certifications permission. Everyone reads their own.
-- Before, any office person read everyone's, with the permission off too. Everything is rolled back.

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

-- Priya gets one certification of their own, so "still reads their own" can be tried.
insert into public.person_certifications (client_id, user_id, kind_id, issued_on)
  select c.id, 'd1000000-0000-4000-8000-000000000002', k.id, (now() at time zone c.time_zone)::date
  from public.clients c join public.certification_kinds k on k.client_id = c.id and k.name = 'Forklift'
  where c.id = 'd1000000-0000-4000-8000-000000000000'
  on conflict do nothing;

create temporary table held as select
  (select count(*) from public.person_certifications
    where client_id = 'd1000000-0000-4000-8000-000000000000') as grand_river,
  (select count(*) from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000002') as priya,
  (select count(*) from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000005') as tom,
  (select count(*) from public.person_certifications
    where client_id <> 'd1000000-0000-4000-8000-000000000000') as other_shops,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'CNC mill') as mill,
  (select id from public.users
    where client_id = 'd2000000-0000-4000-8000-000000000000' and status = 'active' limit 1) as other_person,
  (select (now() at time zone time_zone)::date from public.clients
    where id = 'd1000000-0000-4000-8000-000000000000') as day;
grant select on held to authenticated;
select ok((select priya > 0 and tom > 0 and other_shops > 0 and other_person is not null
                  and grand_river > priya + tom from held),
          'the seed has certifications for Priya, Tom, others, and another shop');

-- How scheduling asks on someone's behalf: from inside a function that runs as the database.
create function pg_temp.can_do(who uuid, kind uuid, day date) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.people_missing_certifications(who, array[kind], day))
$$;

-- ---------------------------------------------------------------- no switches: as before

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.person_certifications), (select grand_river from held),
          'Priya (office, no switch) reads everyone''s: the default is unchanged');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.person_certifications), (select tom from held),
          'Tom (tech, no switch) reads only their own: the default is unchanged');
select is(public.people_person_is_active('d1000000-0000-4000-8000-000000000003'), false,
          'Tom, without the permission, learns nothing about Marcus from people_person_is_active');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- an office person with it off

insert into public.person_permissions (client_id, user_id, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'certifications', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.person_certifications
           where user_id <> 'd1000000-0000-4000-8000-000000000002'), 0::bigint,
          'Priya (office, switched off) reads no one else''s certifications');
select is((select count(*) from public.people_certification_v1
           where user_id <> 'd1000000-0000-4000-8000-000000000002'), 0::bigint,
          'nor through people_certification_v1');
select is((select count(*) from public.person_certifications), (select priya from held),
          'Priya still reads their own');
select ok(exists (select 1 from public.people_missing_certifications(
                    'd1000000-0000-4000-8000-000000000003', array[(select mill from held)], (select day from held))),
          'Priya asking directly about Marcus''s CNC mill: never "certified"');
select is(pg_temp.can_do('d1000000-0000-4000-8000-000000000003', (select mill from held), (select day from held)),
          true, 'asked from a function that runs as the database, the answer is the true one: Marcus can');
select is(pg_temp.can_do('d1000000-0000-4000-8000-000000000005', (select mill from held), (select day from held)),
          false, 'and Tom, who holds no CNC mill, can''t');
select pg_temp.sign_out();

-- The shop's default for office, off, with no switch of Priya's own.
delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002'
  and permission = 'certifications';
insert into public.client_role_permissions (client_id, role, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'office', 'certifications', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.person_certifications
           where user_id <> 'd1000000-0000-4000-8000-000000000002'), 0::bigint,
          'the shop turns it off for office: Priya reads no one else''s');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a tech with it on

insert into public.person_permissions (client_id, user_id, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'certifications', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.person_certifications), (select grand_river from held),
          'Tom (tech, switched on) reads everyone''s in Grand River, and no other shop''s');
select is_empty(
  $$select * from public.people_missing_certifications(
      'd1000000-0000-4000-8000-000000000003', array[(select mill from held)], (select day from held))$$,
  'Tom asking about Marcus''s CNC mill: certified (it used to say "not active")');
select results_eq(
  $$select problem from public.people_missing_certifications(
      (select other_person from held), array[(select mill from held)], (select day from held))$$,
  $$values ('not_active')$$, 'another shop''s person is still never answered about');
select is(public.people_person_is_active((select other_person from held)), false,
          'nor by people_person_is_active');
select pg_temp.sign_out();

update public.users set status = 'disabled' where id = 'd1000000-0000-4000-8000-000000000003';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select results_eq(
  $$select problem from public.people_missing_certifications(
      'd1000000-0000-4000-8000-000000000003', array[(select mill from held)], (select day from held))$$,
  $$values ('not_active')$$, 'Marcus turned off: Tom is told "not active"');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- an admin, whatever is set

select throws_ok(
  $$insert into public.person_permissions (client_id, user_id, permission, is_on) values
    ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'certifications', false)$$,
  '23514', 'An admin always has every permission.', 'it can''t be switched off for an admin');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select count(*) from public.person_certifications), (select grand_river from held),
          'Dana (admin) reads everyone''s');
select pg_temp.sign_out();

select * from finish();
rollback;