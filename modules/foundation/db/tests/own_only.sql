-- A tech reads only their own person record and their own menu choices (Derek, 2026-12-12,
-- outside audit C3: "Yes, own only"). Office and admin still read everyone in their business.
-- Straight from the tables, not only on screen. Uses the seed; everything is rolled back.
--   Grand River: Dana (admin) d1..01, Priya (office) d1..02, Marcus (tech) d1..03,
--                Tom (tech) d1..05, Jordan (tech) d1..08. Other Shop: Olive (admin) d2..01,
--                Otto (tech) d2..02.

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

-- ---------------------------------------------------------------- the rows to read

-- Menu choices for Tom and Marcus (our side writes them; the table's rules still apply).
insert into public.person_menu (client_id, user_id, module_code, shown) values
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'inventory', false),
  ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'scheduling', false)
on conflict (client_id, user_id, module_code) do update set shown = excluded.shown;

create temp table expected as
select (select count(*) from public.users where client_id = 'd1000000-0000-4000-8000-000000000000') as gr_users,
       (select count(*) from public.person_menu where client_id = 'd1000000-0000-4000-8000-000000000000') as gr_menu,
       (select count(*) from public.users where client_id = 'd2000000-0000-4000-8000-000000000000') as os_users,
       (select count(*) from public.person_menu where client_id = 'd2000000-0000-4000-8000-000000000000') as os_menu;
grant select on expected to public;

select ok((select gr_users from expected) >= 5 and (select gr_menu from expected) >= 3,
          'Grand River has several people and several menu choices (so "own only" has others to hide)');

-- What one signed-in person reads, as text: users (all, own, others with email),
-- foundation_user_v1 (all), person_menu (all, own).
create function pg_temp.reads(me uuid) returns text language sql as $$
  select format('users %s (own %s, others with email %s); user_v1 %s; menu %s (own %s)',
    (select count(*) from public.users),
    (select count(*) from public.users where id = me),
    (select count(*) from public.users where id <> me and email is not null),
    (select count(*) from public.foundation_user_v1),
    (select count(*) from public.person_menu),
    (select count(*) from public.person_menu where user_id = me));
$$;

-- ---------------------------------------------------------------- techs: own only

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000005'),
          'users 1 (own 1, others with email 0); user_v1 1; menu 1 (own 1)',
          'Tom (tech) reads only his own person record and his own menu choice');
select is((select email from public.users where id = 'd1000000-0000-4000-8000-000000000005'),
          'tom.kowalczyk@grandriver.test', 'Tom still reads his own email');
select is((select count(*) from public.users where id = 'd1000000-0000-4000-8000-000000000001'), 0::bigint,
          'Tom can''t read Dana''s record (email)');
select is((select count(*) from public.person_menu where user_id = 'd1000000-0000-4000-8000-000000000008'), 0::bigint,
          'Tom can''t read Jordan''s menu choices');
select is((select in_menu from public.foundation_my_modules() where code = 'inventory'), false,
          'Tom''s own choice still shapes his menu (inventory hidden)');
select is(public.foundation_current_client_id(), 'd1000000-0000-4000-8000-000000000000'::uuid,
          'Tom still belongs to Grand River');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000003'),
          'users 1 (own 1, others with email 0); user_v1 1; menu 1 (own 1)',
          'Marcus (tech) reads only his own person record and his own menu choice');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000008');
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000008'),
          format('users 1 (own 1, others with email 0); user_v1 1; menu %s (own %s)',
                 (select count(*) from public.person_menu where user_id = 'd1000000-0000-4000-8000-000000000008'),
                 (select count(*) from public.person_menu where user_id = 'd1000000-0000-4000-8000-000000000008')),
          'Jordan (tech) reads only his own person record and his own menu choices');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select is(pg_temp.reads('d2000000-0000-4000-8000-000000000002'),
          format('users 1 (own 1, others with email 0); user_v1 1; menu %s (own %s)',
                 (select count(*) from public.person_menu where user_id = 'd2000000-0000-4000-8000-000000000002'),
                 (select count(*) from public.person_menu where user_id = 'd2000000-0000-4000-8000-000000000002')),
          'Otto (Other Shop tech) reads only his own person record and his own menu choices');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- office and admin: everyone in their business

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000002'),
          format('users %s (own 1, others with email %s); user_v1 %s; menu %s (own 0)',
                 (select gr_users from expected), (select gr_users - 1 from expected),
                 (select gr_users from expected), (select gr_menu from expected)),
          'Priya (office) reads everyone''s record and every menu choice in Grand River');
select is((select count(*) from public.users where client_id = 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'Priya reads none of Other Shop''s people');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000001'),
          format('users %s (own 1, others with email %s); user_v1 %s; menu %s (own 0)',
                 (select gr_users from expected), (select gr_users - 1 from expected),
                 (select gr_users from expected), (select gr_menu from expected)),
          'Dana (admin) reads everyone''s record and every menu choice in Grand River');
select is((select count(*) from public.person_menu where client_id = 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'Dana reads none of Other Shop''s menu choices');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(pg_temp.reads('d2000000-0000-4000-8000-000000000001'),
          format('users %s (own 1, others with email %s); user_v1 %s; menu %s (own 0)',
                 (select os_users from expected), (select os_users - 1 from expected),
                 (select os_users from expected), (select os_menu from expected)),
          'Olive (Other Shop admin) reads everyone in Other Shop');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the rule uses the one office check

select ok(exists (select 1 from pg_policy p where p.polrelid = 'public.users'::regclass
                  and p.polname = 'foundation_users_own_or_office' and not p.polpermissive
                  and p.polcmd = 'r'
                  and pg_get_expr(p.polqual, p.polrelid) like '%foundation_caller_is_office()%'),
          'users: a restrictive read rule "own row, or office" using foundation_caller_is_office()');
select ok(exists (select 1 from pg_policy p where p.polrelid = 'public.person_menu'::regclass
                  and p.polname = 'foundation_person_menu_own_or_office' and not p.polpermissive
                  and p.polcmd = 'r'
                  and pg_get_expr(p.polqual, p.polrelid) like '%foundation_caller_is_office()%'),
          'person_menu: a restrictive read rule "own rows, or office" using foundation_caller_is_office()');

select * from finish();
rollback;
