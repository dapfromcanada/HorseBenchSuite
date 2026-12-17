-- A tech reads only their own certifications, in the database too (Derek, 2026-12-12, outside
-- audit C3: "Yes, own only"). Office and admin still read everyone's in their business. The
-- certification kinds stay readable by everyone in the business (a tech's screen names them).
-- Everything is rolled back.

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

-- What each person holds, counted as postgres (past the row rules).
create temporary table held as select
  (select count(*) from public.person_certifications
    where client_id = 'd1000000-0000-4000-8000-000000000000') as grand_river,
  (select count(*) from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000005') as tom,
  (select count(*) from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000003') as marcus,
  (select count(*) from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000') as kinds,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'CNC mill') as mill,
  (select (now() at time zone time_zone)::date from public.clients
    where id = 'd1000000-0000-4000-8000-000000000000') as day;
grant select on held to authenticated;

select ok((select tom from held) > 0 and (select marcus from held) > 0
          and (select grand_river from held) > (select tom from held) + (select marcus from held),
          'the seed gives Tom, Marcus and others certifications');

-- ---------------------------------------------------------------- Tom (tech): own only

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.person_certifications
            where user_id <> 'd1000000-0000-4000-8000-000000000005'), 0::bigint,
          'Tom reads no one else''s certifications from the table');
select is((select count(*) from public.person_certifications
            where user_id = 'd1000000-0000-4000-8000-000000000005'), (select tom from held),
          'Tom still reads all his own');
select is((select count(*) from public.person_certifications
            where user_id = 'd1000000-0000-4000-8000-000000000003'), 0::bigint,
          'Tom reads none of Marcus''s');
select is((select count(*) from public.people_certification_v1
            where user_id <> 'd1000000-0000-4000-8000-000000000005'), 0::bigint,
          'Tom reads no one else''s through people_certification_v1');
select is((select count(*) from public.people_certification_v1), (select tom from held),
          'people_certification_v1 gives Tom his own rows');
select is((select count(*) from public.certification_kinds), (select kinds from held),
          'Tom still reads every kind (his screen names them)');
-- Asking about someone else is never "certified" for a tech: the check reads as the caller, so
-- Marcus's CNC mill (which office sees as valid, below) comes back missing. The safe side.
select ok(exists (select 1 from public.people_missing_certifications(
                    'd1000000-0000-4000-8000-000000000003', array[(select mill from held)], (select day from held))),
          'Tom asking about Marcus''s CNC mill: never "certified"');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Marcus (tech): own only

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is((select count(*) from public.person_certifications), (select marcus from held),
          'Marcus reads exactly his own');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- office and admin: everyone

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.person_certifications), (select grand_river from held),
          'Priya (office) reads everyone''s in Grand River');
select is((select count(*) from public.people_certification_v1), (select grand_river from held),
          'Priya reads everyone''s through people_certification_v1');
select ok(not exists (select 1 from public.people_missing_certifications(
                        'd1000000-0000-4000-8000-000000000003', array[(select mill from held)], (select day from held))),
          'Priya asking about Marcus''s CNC mill: certified');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select count(*) from public.person_certifications), (select grand_river from held),
          'Dana (admin) reads everyone''s in Grand River');
select is((select count(*) from public.person_certifications
            where client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Dana still reads no other business''s');
select pg_temp.sign_out();

select * from finish();
rollback;
