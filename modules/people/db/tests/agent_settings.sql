-- An agent (a token with the hbs_agent mark) can't change or remove the "we don't track
-- certifications" choice, an admin's token included (Derek, 2026-12-24, outside audit D3: "All
-- changes AI makes need to be OK'd by us"). person.sql has the other people writes: certifications,
-- certification kinds, and making the choice. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent boolean) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', agent)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

delete from public.people_settings where client_id = 'd1000000-0000-4000-8000-000000000000';
insert into public.people_settings (client_id, tracks_certifications)
  values ('d1000000-0000-4000-8000-000000000000', true);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', true);
select throws_ok(
  $$update public.people_settings set tracks_certifications = false$$,
  '42501', 'A person has to do this.', 'an agent with Dana''s (admin) token can''t change the choice');
select throws_ok(
  $$delete from public.people_settings$$,
  '42501', 'A person has to do this.', 'an agent with Dana''s token can''t remove the choice');
select pg_temp.sign_out();
select is((select tracks_certifications from public.people_settings
           where client_id = 'd1000000-0000-4000-8000-000000000000'), true, 'the choice is unchanged');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', false);
select lives_ok(
  $$update public.people_settings set tracks_certifications = false$$, 'Dana changes the choice');
select pg_temp.sign_out();

select * from finish();
rollback;