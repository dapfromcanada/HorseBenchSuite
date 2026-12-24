-- Phase 5 slice 5.1 (Derek, 2026-12-19; SPEC "Phase 5, slice 5.1: roles and switches"): recording
-- other people's certifications asks foundation_caller_can('certifications') instead of "is this
-- person admin or office?". With no switches set, everyone can do what they could before (the
-- other test files, unchanged, prove that). Here: both ways, first match wins, and the rules that
-- don't move: no self-certify, a person (not an agent), the certification list and the "We don't
-- track certifications" choice stay admin and office, and the read rule stays own or office.
-- Switches are put in as postgres (the database's own path); everything is rolled back.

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

-- Grand River: Dana admin ...0001, Priya office ...0002, Marcus tech ...0003, Tom tech ...0005.
create temporary table ids as select
  (select (now() at time zone time_zone)::date from public.clients
    where id = 'd1000000-0000-4000-8000-000000000000') as day,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Welding') as weld,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Forklift') as fork,
  (select id from public.people_settings
    where client_id = 'd1000000-0000-4000-8000-000000000000') as settings;
grant select on ids to authenticated;

-- Nobody starts with Welding, so each add below is new.
delete from public.person_certifications where kind_id = (select weld from ids);
-- One certification of Tom's for Priya to try to change and remove.
delete from public.person_certifications
  where user_id = 'd1000000-0000-4000-8000-000000000005' and kind_id = (select fork from ids);
insert into public.person_certifications (client_id, user_id, kind_id, issued_on)
  select 'd1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', fork, day from ids;
create temporary table rows as select
  (select id from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000005' and kind_id = (select fork from ids)) as tom_fork;
grant select on rows to authenticated;

select is((select count(*) from public.person_permissions
           where client_id = 'd1000000-0000-4000-8000-000000000000' and permission = 'certifications')
          + (select count(*) from public.client_role_permissions
           where client_id = 'd1000000-0000-4000-8000-000000000000' and permission = 'certifications'),
          0::bigint, 'the fake shop starts with no certifications switches or shop defaults');

-- ---------------------------------------------------------------- a tech with it on

insert into public.person_permissions (client_id, user_id, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'certifications', true);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select ok(public.foundation_caller_can('certifications'), 'Tom (tech) has certifications switched on');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000003', weld, day from ids$$,
  'Tom (tech, switched on) records Marcus''s certification');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000005', weld, day from ids$$,
  '42501', 'You can''t enter your own certification. Ask another Admin or office person.',
  'Tom still can''t record their own certification');
select throws_ok(
  $$insert into public.certification_kinds (name) values ('Rigging')$$,
  '42501', 'Only an admin or office staff can change certifications.',
  'Tom can''t add to the certification list (it stays admin and office)');
select throws_ok(
  $$update public.people_settings set tracks_certifications = false where id = (select settings from ids)$$,
  '42501', 'Only an admin or office staff can change certifications.',
  'Tom can''t turn the certification check off (it stays admin and office)');
select ok((select count(*) from public.person_certifications
           where user_id = 'd1000000-0000-4000-8000-000000000003') > 0,
          'Tom reads Marcus''s certifications too (reading them needs the permission; Derek, D5)');
select pg_temp.sign_out();

select is((select count(*) from public.person_certifications
           where user_id = 'd1000000-0000-4000-8000-000000000003' and kind_id = (select weld from ids)), 1::bigint,
          'Marcus''s Welding is saved');
select is((select updated_by from public.person_certifications
           where user_id = 'd1000000-0000-4000-8000-000000000003' and kind_id = (select weld from ids)),
          'd1000000-0000-4000-8000-000000000005'::uuid, 'and it says Tom entered it');

-- The agent mark on Tom's token is still refused (a person makes every change, C2).
select set_config('request.jwt.claims',
                  json_build_object('sub', 'd1000000-0000-4000-8000-000000000005', 'role', 'authenticated',
                                    'hbs_agent', true)::text, true);
set local role authenticated;
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, day from ids$$,
  '42501', 'A person has to do this.',
  'an agent with Tom''s token is still refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- an office person with it off

insert into public.person_permissions (client_id, user_id, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'certifications', false);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(not public.foundation_caller_can('certifications'), 'Priya (office) has certifications switched off');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000006', weld, day from ids$$,
  '42501', 'You can''t record certifications. Ask an admin to turn it on for you.',
  'Priya (office, switched off) can''t record Aaron''s certification');
-- Priya can't see Tom's row any more (D5), so changing or removing it matches nothing.
select is_empty(
  $$update public.person_certifications set note = 'checked' where id = (select tom_fork from rows) returning id$$,
  'Priya can''t change Tom''s certification (it matches no row)');
select is_empty(
  $$delete from public.person_certifications where id = (select tom_fork from rows) returning id$$,
  'Priya can''t remove Tom''s certification (it matches no row)');
select is((select count(*) from public.person_certifications
           where user_id = 'd1000000-0000-4000-8000-000000000005'), 0::bigint,
          'Priya no longer reads Tom''s certifications (reading them needs the permission; Derek, D5)');
select lives_ok(
  $$insert into public.certification_kinds (name) values ('Rigging')$$,
  'Priya still adds to the certification list (it stays admin and office)');
select pg_temp.sign_out();

select is((select count(*) from public.person_certifications where id = (select tom_fork from rows)), 1::bigint,
          'Tom''s Forklift is still there');
select is((select note from public.person_certifications where id = (select tom_fork from rows)),
          null::text, 'Tom''s Forklift is unchanged');

-- Dana (admin) is always allowed, whatever is set.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000006', weld, day from ids$$,
  'Dana (admin) records Aaron''s certification');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- first match wins

-- The shop's default for techs turned on: Marcus (no switch of their own) may record.
insert into public.client_role_permissions (client_id, role, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'tech', 'certifications', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, day from ids$$,
  'Marcus (tech) records Jordan''s certification when the shop turns it on for techs');
select pg_temp.sign_out();

-- Marcus's own switch off beats the shop default.
insert into public.person_permissions (client_id, user_id, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'certifications', false);
delete from public.person_certifications where kind_id = (select weld from ids)
  and user_id = 'd1000000-0000-4000-8000-000000000008';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, day from ids$$,
  '42501', 'Only an admin or office staff can change certifications.',
  'Marcus''s own switch (off) beats the shop default (on)');
select pg_temp.sign_out();

-- An office person with the shop default for office off, and no switch of their own.
delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002';
insert into public.client_role_permissions (client_id, role, permission, is_on) values
  ('d1000000-0000-4000-8000-000000000000', 'office', 'certifications', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000008', weld, day from ids$$,
  '42501', 'You can''t record certifications. Ask an admin to turn it on for you.',
  'Priya is refused when the shop turns it off for office');
select pg_temp.sign_out();

select * from finish();
rollback;
