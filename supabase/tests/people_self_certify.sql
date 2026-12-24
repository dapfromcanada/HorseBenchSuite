-- Nobody adds, changes or removes their own certification, except an Admin, at any time (Derek,
-- 2026-12-24, audit D9: "Admin is god"; it replaces E1's "only a solo shop's admin", 2026-12-12).
-- Every such change is in the audit log. An agent is still refused. Everything is rolled back.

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

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- ---------------------------------------------------------------- Grand River (set up as postgres)
-- Priya (office) and Dana (admin) hold no certifications of their own in the seed; one Forklift each
-- is put in here so change and remove can be tried.

create temporary table ids as select
  (select (now() at time zone time_zone)::date from public.clients
    where id = 'd1000000-0000-4000-8000-000000000000') as day,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Forklift') as fork,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Welding') as weld,
  (select id from public.certification_kinds
    where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Lockout/tagout') as lot;
grant select on ids to authenticated;

-- A certification Priya already holds (entered by someone else), so change and remove can be tried.
delete from public.person_certifications
  where user_id in ('d1000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000002');
insert into public.person_certifications (client_id, user_id, kind_id, issued_on)
  select 'd1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', fork, day from ids;
insert into public.person_certifications (client_id, user_id, kind_id, issued_on)
  select 'd1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', fork, day from ids;

create temporary table rows as select
  (select id from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000002' and kind_id = (select fork from ids)) as priya_fork,
  (select id from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000001' and kind_id = (select fork from ids)) as dana_fork,
  (select id from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000005' and kind_id = (select lot from ids)) as tom_lot;
grant select on rows to authenticated;

select ok((select count(*) from public.users
           where client_id = 'd1000000-0000-4000-8000-000000000000' and status = 'active') > 1,
          'Grand River has more than one active person');

-- ---------------------------------------------------------------- Priya (office) for herself

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000002', weld, day from ids$$,
  '42501', 'You can''t enter your own certification. Ask another Admin or office person.',
  'Priya (office) can''t add their own certification');
select throws_ok(
  $$update public.person_certifications set expires_on = (select day from ids) + 3650
    where id = (select priya_fork from rows)$$,
  '42501', 'You can''t enter your own certification. Ask another Admin or office person.',
  'Priya can''t change their own certification');
select throws_ok(
  $$delete from public.person_certifications where id = (select priya_fork from rows)$$,
  '42501', 'You can''t enter your own certification. Ask another Admin or office person.',
  'Priya can''t remove their own certification');
select throws_ok(
  $$update public.person_certifications set user_id = 'd1000000-0000-4000-8000-000000000002'
    where id = (select tom_lot from rows)$$,
  '42501', 'You can''t enter your own certification. Ask another Admin or office person.',
  'Priya can''t move someone else''s certification onto themselves');
select lives_ok(
  $$update public.person_certifications set note = 'checked' where id = (select tom_lot from rows)$$,
  'Priya still changes Tom''s certification');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Dana (admin), others active

-- An agent with Dana's token first: refused (a person makes every change, C2 and audit D3).
select set_config('request.jwt.claims',
                  json_build_object('sub', 'd1000000-0000-4000-8000-000000000001', 'role', 'authenticated',
                                    'hbs_agent', true)::text, true);
set local role authenticated;
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000001', weld, day from ids$$,
  '42501', 'A person has to do this.', 'an agent with Dana''s token can''t add Dana''s certification');
select throws_ok(
  $$update public.person_certifications set expires_on = (select day from ids) + 3650
    where id = (select dana_fork from rows)$$,
  '42501', 'A person has to do this.', 'an agent with Dana''s token can''t change Dana''s certification');
select throws_ok(
  $$delete from public.person_certifications where id = (select dana_fork from rows)$$,
  '42501', 'A person has to do this.', 'an agent with Dana''s token can''t remove Dana''s certification');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000001', weld, day from ids$$,
  'Dana (admin) adds their own certification while others are active');
select lives_ok(
  $$update public.person_certifications set expires_on = (select day from ids) + 3650
    where user_id = 'd1000000-0000-4000-8000-000000000001' and kind_id = (select weld from ids)$$,
  'Dana changes their own certification while others are active');
select lives_ok(
  $$delete from public.person_certifications where id = (select dana_fork from rows)$$,
  'Dana removes their own certification while others are active');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'd1000000-0000-4000-8000-000000000002', weld, day from ids$$,
  'Dana adds a certification for Priya');
select lives_ok(
  $$update public.person_certifications set note = 'renewal booked' where id = (select priya_fork from rows)$$,
  'Dana changes Priya''s certification');
select lives_ok(
  $$delete from public.person_certifications where id = (select priya_fork from rows)$$,
  'Dana removes Priya''s certification');
select pg_temp.sign_out();

select results_eq(
  $$select kind_id, expires_on from public.person_certifications
    where user_id = 'd1000000-0000-4000-8000-000000000001'$$,
  $$select weld, day + 3650 from ids$$,
  'Dana now holds Welding, with the changed date, and no Forklift');
select results_eq(
  $$select a.action from public.audit_log a
    where a.table_name = 'person_certifications'
      and a.actor_user_id = 'd1000000-0000-4000-8000-000000000001'
      and (a.row_id::text = (select dana_fork::text from rows)
           or a.row_id::text = (select c.id::text from public.person_certifications c
                                where c.user_id = 'd1000000-0000-4000-8000-000000000001'))
    group by a.action order by lower(a.action)$$,
  $$select t.op from (values ('delete'), ('insert'), ('update')) t(op)$$,
  'Dana''s add, change and remove of their own certification are in the audit log, under Dana');

-- ---------------------------------------------------------------- a solo shop's admin

insert into public.clients (id, name, plan_code) values
  ('e1000000-0000-4000-8000-000000000000', 'Solo Test Shop', 'team_5');
insert into auth.users (id, instance_id, aud, role, email) values
  ('e1000000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-000000000000',
   'authenticated', 'authenticated', 'sam@solo.test'),
  ('e1000000-0000-4000-8000-000000000002', '00000000-0000-0000-0000-000000000000',
   'authenticated', 'authenticated', 'gone@solo.test');
insert into public.users (id, client_id, full_name, email, role, status) values
  ('e1000000-0000-4000-8000-000000000001', 'e1000000-0000-4000-8000-000000000000',
   'Sam Solo', 'sam@solo.test', 'owner', 'active'),
  ('e1000000-0000-4000-8000-000000000002', 'e1000000-0000-4000-8000-000000000000',
   'Gale Gone', 'gone@solo.test', 'tech', 'disabled');
select public.foundation_turn_module_on('e1000000-0000-4000-8000-000000000000', 'people');
insert into public.certification_kinds (client_id, name) values
  ('e1000000-0000-4000-8000-000000000000', 'Forklift');
create temporary table solo as select
  (select id from public.certification_kinds where client_id = 'e1000000-0000-4000-8000-000000000000') as fork;
grant select on solo to authenticated;

-- The solo admin's token with the agent mark is still refused (a person makes every change, C2).
select set_config('request.jwt.claims',
                  json_build_object('sub', 'e1000000-0000-4000-8000-000000000001', 'role', 'authenticated',
                                    'hbs_agent', true)::text, true);
set local role authenticated;
select throws_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'e1000000-0000-4000-8000-000000000001', fork, (select day from ids) from solo$$,
  '42501', 'A person has to do this.',
  'an agent with the solo admin''s token can''t add their certification');
select pg_temp.sign_out();

select pg_temp.sign_in('e1000000-0000-4000-8000-000000000001');
select lives_ok(
  $$insert into public.person_certifications (user_id, kind_id, issued_on)
    select 'e1000000-0000-4000-8000-000000000001', fork, (select day from ids) from solo$$,
  'a solo shop''s admin (one active person; a disabled one doesn''t count) adds their own certification');
select lives_ok(
  $$update public.person_certifications set expires_on = (select day from ids) + 1095
    where user_id = 'e1000000-0000-4000-8000-000000000001'$$,
  'the solo admin changes their own certification');
select is((select count(*) from public.person_certifications
           where user_id = 'e1000000-0000-4000-8000-000000000001'), 1::bigint,
          'the solo admin sees their own certification');
select lives_ok(
  $$delete from public.person_certifications where user_id = 'e1000000-0000-4000-8000-000000000001'$$,
  'the solo admin removes their own certification');
select pg_temp.sign_out();
select is((select count(*) from public.person_certifications
           where user_id = 'e1000000-0000-4000-8000-000000000001'), 0::bigint,
          'the solo admin''s certification is gone');

select * from finish();
rollback;
