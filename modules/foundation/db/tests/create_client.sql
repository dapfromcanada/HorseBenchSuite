-- Only our side creates a business or adds a person; undo is all or nothing; invited -> active.
--
-- Makes its own businesses and Auth users inside the test (no seed needed); rolled back.
--   X = "Create Test X": x1 owner, x2 office, x3 tech (active), x4 tech (disabled, no password)
--   n1..n6: Auth users with no business yet (future owners); i1..i4: future invitees.
-- "Our side" is signed in as service_role (the service key), the way backoffice and the
-- invite-user Edge Function call these helpers.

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

create function pg_temp.sign_in_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;

create function pg_temp.sign_in_service() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.make_auth_user(uid uuid, mail text, signed_in boolean default false)
returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, last_sign_in_at)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail, '',
          case when signed_in then now() end);
$$;

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text, status text)
returns void language sql as $$
  select pg_temp.make_auth_user(uid, mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, status);
$$;

-- Ids of businesses made during the test; readable and writable by every role.
create temp table ids (name text primary key, id uuid);
grant all on ids to public;
create function pg_temp.id(n text) returns uuid language sql as $$ select id from ids where name = n $$;

-- Every helper refuses an app user (anonymous or signed in through the app).
create function pg_temp.app_refusals(who text) returns setof text language plpgsql as $$
begin
  return next throws_ok(
    $q$select public.foundation_create_client_rows('Sneaky Shop', 'America/Toronto', 'solo',
         '71000000-0000-4000-8000-000000000001', 'new-owner-1@create.test', 'Nia New')$q$,
    '42501', 'New businesses are set up by HorseBenchSuite.',
    format('%s can''t create a business', who));
  return next throws_ok(
    $q$select public.foundation_add_invited_user('70000000-0000-4000-8000-000000000000',
         '72000000-0000-4000-8000-000000000001', 'invitee-1@create.test', 'Ivy Invitee', 'tech')$q$,
    '42501', 'Only an admin can add people, by sending an invite.',
    format('%s can''t add an invited person', who));
  return next throws_ok(
    $q$select * from public.foundation_client_is_owner('70000000-0000-4000-8000-000000000001')$q$,
    '42501', null, format('%s can''t run foundation_client_is_owner', who));
  return next throws_ok(
    $q$select public.foundation_undo_create_client('70000000-0000-4000-8000-000000000000')$q$,
    '42501', null, format('%s can''t run foundation_undo_create_client', who));
  return next throws_ok(
    $q$select public.foundation_undo_invited_user('70000000-0000-4000-8000-000000000003')$q$,
    '42501', null, format('%s can''t run foundation_undo_invited_user', who));
end $$;

-- ---------------------------------------------------------------- test data

insert into public.clients (id, name, plan_code) values
  ('70000000-0000-4000-8000-000000000000', 'Create Test X', 'team_5');
select pg_temp.make_user('70000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000000',
                         'owner@create-x.test', 'Xena Owner', 'owner', 'active');
select pg_temp.make_user('70000000-0000-4000-8000-000000000002', '70000000-0000-4000-8000-000000000000',
                         'office@create-x.test', 'Xavi Office', 'office', 'active');
select pg_temp.make_user('70000000-0000-4000-8000-000000000003', '70000000-0000-4000-8000-000000000000',
                         'tech@create-x.test', 'Xia Tech', 'tech', 'active');
select pg_temp.make_user('70000000-0000-4000-8000-000000000004', '70000000-0000-4000-8000-000000000000',
                         'gone@create-x.test', 'Xander Gone', 'tech', 'disabled');

select pg_temp.make_auth_user('71000000-0000-4000-8000-000000000001', 'new-owner-1@create.test');
select pg_temp.make_auth_user('71000000-0000-4000-8000-000000000002', 'new-owner-2@create.test');
select pg_temp.make_auth_user('71000000-0000-4000-8000-000000000003', 'new-owner-3@create.test');
select pg_temp.make_auth_user('71000000-0000-4000-8000-000000000004', 'new-owner-4@create.test');
select pg_temp.make_auth_user('71000000-0000-4000-8000-000000000005', 'new-owner-5@create.test');
select pg_temp.make_auth_user('71000000-0000-4000-8000-000000000006', 'new-owner-6@create.test');
select pg_temp.make_auth_user('72000000-0000-4000-8000-000000000001', 'invitee-1@create.test');
select pg_temp.make_auth_user('72000000-0000-4000-8000-000000000002', 'invitee-2@create.test');
select pg_temp.make_auth_user('72000000-0000-4000-8000-000000000003', 'invitee-3@create.test');
select pg_temp.make_auth_user('72000000-0000-4000-8000-000000000004', 'invitee-4@create.test');

-- ---------------------------------------------------------------- app users are refused

select pg_temp.sign_in_anon();
select pg_temp.app_refusals('anonymous');
select pg_temp.sign_out();
select pg_temp.sign_in('70000000-0000-4000-8000-000000000001');
select pg_temp.app_refusals('an owner');
select pg_temp.sign_out();
select pg_temp.sign_in('70000000-0000-4000-8000-000000000002');
select pg_temp.app_refusals('office');
select pg_temp.sign_out();
select pg_temp.sign_in('70000000-0000-4000-8000-000000000003');
select pg_temp.app_refusals('a tech');
select pg_temp.sign_out();

select is((select count(*) from public.clients where name = 'Sneaky Shop'), 0::bigint,
          'no business was created by a refused call');
select is((select count(*) from public.users where id = '72000000-0000-4000-8000-000000000001'), 0::bigint,
          'no person was added by a refused call');

-- ---------------------------------------------------------------- our side creates a business

select pg_temp.sign_in_service();
select lives_ok(
  $$insert into ids select 'new1', public.foundation_create_client_rows(
      ' New Shop One ', 'America/Winnipeg', 'solo',
      '71000000-0000-4000-8000-000000000001', 'New-Owner-1@create.test', 'Nia New')$$,
  'service key: creates a business (email matched without regard to capitals)');
select lives_ok(
  $$insert into ids select 'new5', public.foundation_create_client_rows(
      'New Shop Five', null, 'team_5',
      '71000000-0000-4000-8000-000000000005', 'new-owner-5@create.test', 'Noor New')$$,
  'service key: creates a business with no time zone given');

select throws_ok(
  $$select public.foundation_create_client_rows('Bad Email Shop', null, 'solo',
      '71000000-0000-4000-8000-000000000002', 'someone-else@create.test', 'Nat New')$$,
  '22023', 'The email doesn''t match this person''s sign-in.', 'refused: email doesn''t match the Auth user');
select throws_ok(
  $$select public.foundation_create_client_rows('Second Shop', null, 'solo',
      '70000000-0000-4000-8000-000000000001', 'owner@create-x.test', 'Xena Owner')$$,
  '23505', 'This person already belongs to a business.', 'refused: the owner already belongs to a business');
select throws_ok(
  $$select public.foundation_create_client_rows('Ghost Shop', null, 'solo',
      '79999999-0000-4000-8000-000000000000', 'ghost@create.test', 'Gus Ghost')$$,
  'P0002', 'There is no sign-in for this person.', 'refused: no Auth user');
select throws_ok(
  $$select public.foundation_create_client_rows('Gold Shop', null, 'gold',
      '71000000-0000-4000-8000-000000000002', 'new-owner-2@create.test', 'Nat New')$$,
  '23503', null, 'refused: a plan that doesn''t exist');
select throws_ok(
  $$select public.foundation_create_client_rows('  ', null, 'solo',
      '71000000-0000-4000-8000-000000000002', 'new-owner-2@create.test', 'Nat New')$$,
  '23514', null, 'refused: a blank business name');
select throws_ok(
  $$select public.foundation_create_client_rows('Mars Shop', 'Mars/Olympus', 'solo',
      '71000000-0000-4000-8000-000000000002', 'new-owner-2@create.test', 'Nat New')$$,
  '23514', null, 'refused: a time zone that doesn''t exist');
select pg_temp.sign_out();

select results_eq(
  $$select name, time_zone, currency, plan_code, status from public.clients where id = pg_temp.id('new1')$$,
  $$values ('New Shop One', 'America/Winnipeg', 'CAD', 'solo', 'active')$$,
  'the new business is saved as given (name trimmed)');
select results_eq(
  $$select id, role, status, full_name, email from public.users where client_id = pg_temp.id('new1')$$,
  $$values ('71000000-0000-4000-8000-000000000001'::uuid, 'owner', 'invited', 'Nia New', 'New-Owner-1@create.test')$$,
  'the new business has exactly one person: its owner, invited');
select is((select time_zone from public.clients where id = pg_temp.id('new5')), 'America/Toronto',
          'no time zone given: America/Toronto');
select is((select count(*) from public.clients
           where name in ('Bad Email Shop', 'Second Shop', 'Ghost Shop', 'Gold Shop', 'Mars Shop')
              or btrim(name) = ''), 0::bigint,
          'no refused call left a business behind');
select is((select count(*) from public.users where id = '71000000-0000-4000-8000-000000000002'), 0::bigint,
          'no refused call left a person behind');

-- ---------------------------------------------------------------- our side adds an invited person

select pg_temp.sign_in_service();
select lives_ok(
  $$select public.foundation_add_invited_user(pg_temp.id('new1'),
      '72000000-0000-4000-8000-000000000001', 'invitee-1@create.test', 'Ivy Invitee', 'tech')$$,
  'service key: adds an invited person');
select throws_ok(
  $$select public.foundation_add_invited_user(pg_temp.id('new1'),
      '72000000-0000-4000-8000-000000000001', 'invitee-1@create.test', 'Ivy Invitee', 'tech')$$,
  '23505', 'This person already belongs to a business.', 'refused: adding the same person twice');
select throws_ok(
  $$select public.foundation_add_invited_user('79999999-0000-4000-8000-000000000000',
      '72000000-0000-4000-8000-000000000002', 'invitee-2@create.test', 'Ira Invitee', 'tech')$$,
  'P0002', 'There is no such business.', 'refused: a business that doesn''t exist');
select throws_ok(
  $$select public.foundation_add_invited_user(pg_temp.id('new1'),
      '72000000-0000-4000-8000-000000000002', 'wrong@create.test', 'Ira Invitee', 'tech')$$,
  '22023', 'The email doesn''t match this person''s sign-in.', 'refused: email doesn''t match');
select throws_ok(
  $$select public.foundation_add_invited_user(pg_temp.id('new1'),
      '72000000-0000-4000-8000-000000000002', 'invitee-2@create.test', 'Ira Invitee', 'boss')$$,
  '23503', null, 'refused: a role that doesn''t exist');
select pg_temp.sign_out();

update public.clients set status = 'suspended' where id = pg_temp.id('new5');
select pg_temp.sign_in_service();
select throws_ok(
  $$select public.foundation_add_invited_user(pg_temp.id('new5'),
      '72000000-0000-4000-8000-000000000002', 'invitee-2@create.test', 'Ira Invitee', 'tech')$$,
  '42501', 'This business''s account is not active. Contact HorseBenchSuite.',
  'refused: adding a person to a suspended business');
select pg_temp.sign_out();
update public.clients set status = 'active' where id = pg_temp.id('new5');

select results_eq(
  $$select client_id, role, status from public.users where id = '72000000-0000-4000-8000-000000000001'$$,
  $$select pg_temp.id('new1'), 'tech'::text, 'invited'::text$$,
  'the invited person is saved: that business, that role, invited');

-- ---------------------------------------------------------------- foundation_client_is_owner

select pg_temp.sign_in_service();
select results_eq($$select * from public.foundation_client_is_owner('70000000-0000-4000-8000-000000000001')$$,
                  $$values (true, '70000000-0000-4000-8000-000000000000'::uuid)$$,
                  'an active owner: true, with their business');
select results_eq($$select * from public.foundation_client_is_owner('70000000-0000-4000-8000-000000000003')$$,
                  $$values (false, null::uuid)$$, 'a tech: false');
select results_eq($$select * from public.foundation_client_is_owner('71000000-0000-4000-8000-000000000001')$$,
                  $$values (false, null::uuid)$$, 'an owner who is only invited: false');
select results_eq($$select * from public.foundation_client_is_owner('79999999-0000-4000-8000-000000000000')$$,
                  $$values (false, null::uuid)$$, 'someone with no users row: false');
select pg_temp.sign_out();

update public.clients set status = 'suspended' where id = '70000000-0000-4000-8000-000000000000';
select pg_temp.sign_in_service();
select results_eq($$select * from public.foundation_client_is_owner('70000000-0000-4000-8000-000000000001')$$,
                  $$values (false, null::uuid)$$, 'an owner of a suspended business: false');
select pg_temp.sign_out();
update public.clients set status = 'active' where id = '70000000-0000-4000-8000-000000000000';

-- ---------------------------------------------------------------- invited -> active

-- Supabase Auth saves the first password: the person becomes active (the database does it).
-- new1's only owner is invited, so this also shows the last-owner rule lets the invite be accepted.
update auth.users set encrypted_password = 'first-password-hash' where id = '71000000-0000-4000-8000-000000000001';
select is((select status from public.users where id = '71000000-0000-4000-8000-000000000001'), 'active',
          'an invited owner who sets their first password becomes active');
select pg_temp.sign_in_service();
select results_eq($$select * from public.foundation_client_is_owner('71000000-0000-4000-8000-000000000001')$$,
                  $$select true, pg_temp.id('new1')$$, '... and now counts as the business''s owner');
select pg_temp.sign_out();

update auth.users set last_sign_in_at = now() where id = '72000000-0000-4000-8000-000000000001';
select is((select status from public.users where id = '72000000-0000-4000-8000-000000000001'), 'invited',
          'only following the invite link (signed in, no password yet) leaves the person invited');
update auth.users set encrypted_password = 'first-password-hash' where id = '72000000-0000-4000-8000-000000000001';
select is((select status from public.users where id = '72000000-0000-4000-8000-000000000001'), 'active',
          'an invited tech who sets their first password becomes active');

update auth.users set encrypted_password = 'first-password-hash' where id = '70000000-0000-4000-8000-000000000004';
select is((select status from public.users where id = '70000000-0000-4000-8000-000000000004'), 'disabled',
          'a disabled person who sets a password stays disabled');

update auth.users set encrypted_password = 'another-hash' where id = '70000000-0000-4000-8000-000000000003';
select is((select status from public.users where id = '70000000-0000-4000-8000-000000000003'), 'active',
          'an active person changing their password stays active');

-- ---------------------------------------------------------------- undo leaves nothing behind

select pg_temp.sign_in_service();
select lives_ok(
  $$insert into ids select 'new2', public.foundation_create_client_rows(
      'New Shop Two', null, 'team_5',
      '71000000-0000-4000-8000-000000000002', 'new-owner-2@create.test', 'Nat New')$$,
  'service key: creates a second business');
select lives_ok(
  $$select public.foundation_add_invited_user(pg_temp.id('new2'),
      '72000000-0000-4000-8000-000000000002', 'invitee-2@create.test', 'Ira Invitee', 'office')$$,
  'service key: invites a person to it');
select lives_ok($$select public.foundation_undo_invited_user('72000000-0000-4000-8000-000000000002')$$,
                'service key: undoes the invite');
select lives_ok($$select public.foundation_undo_create_client(pg_temp.id('new2'))$$,
                'service key: undoes the business');
select pg_temp.sign_out();

select is((select count(*) from public.clients where id = pg_temp.id('new2')), 0::bigint,
          'undo: the business is gone');
select is((select count(*) from public.users
           where id in ('71000000-0000-4000-8000-000000000002', '72000000-0000-4000-8000-000000000002')),
          0::bigint, 'undo: its owner and invited person are gone');
select lives_ok($$delete from auth.users where id in ('71000000-0000-4000-8000-000000000002',
                                                      '72000000-0000-4000-8000-000000000002')$$,
                'undo: after the users rows, the Auth users can be deleted');
select results_eq(
  $$select table_name, action, changes ->> 'reason' from public.audit_log
    where client_id = pg_temp.id('new2') order by id$$,
  $$values ('clients', 'insert', null::text),
           ('users',   'insert', null),
           ('users',   'insert', null),
           ('users',   'delete', 'undone: invite rolled back'),
           ('users',   'delete', 'undone: business creation rolled back'),
           ('clients', 'delete', 'undone: business creation rolled back')$$,
  'undo: the audit rows stay, and the delete rows say "undone"');

-- ---------------------------------------------------------------- undo refuses when it shouldn't

-- new3: its owner followed the invite link (signed in). new4: has a row in another table.
-- new5 (made above) gets an invited tech, so it has a person who isn't its owner.
update auth.users set last_sign_in_at = now() where id = '71000000-0000-4000-8000-000000000003';
create table public.create_test_probe (
  id        bigint generated always as identity primary key,
  client_id uuid not null references public.clients (id),
  user_id   uuid references public.users (id)
);
select public.foundation_protect_table('public.create_test_probe');

select pg_temp.sign_in_service();
insert into ids select 'new3', public.foundation_create_client_rows('New Shop Three', null, 'solo',
  '71000000-0000-4000-8000-000000000003', 'new-owner-3@create.test', 'Nell New');
insert into ids select 'new4', public.foundation_create_client_rows('New Shop Four', null, 'solo',
  '71000000-0000-4000-8000-000000000004', 'new-owner-4@create.test', 'Noel New');
select public.foundation_add_invited_user(pg_temp.id('new5'),
  '72000000-0000-4000-8000-000000000003', 'invitee-3@create.test', 'Iggy Invitee', 'tech');
select public.foundation_add_invited_user(pg_temp.id('new1'),
  '72000000-0000-4000-8000-000000000004', 'invitee-4@create.test', 'Isla Invitee', 'tech');
insert into public.create_test_probe (client_id) select pg_temp.id('new4');
insert into public.create_test_probe (client_id, user_id)
  select pg_temp.id('new1'), '72000000-0000-4000-8000-000000000004';

select throws_ok($$select public.foundation_undo_create_client('70000000-0000-4000-8000-000000000000')$$,
                 'P0001', 'Can''t undo: this business already has people or data.',
                 'undo refused: a business with active people');
select throws_ok($$select public.foundation_undo_create_client(pg_temp.id('new3'))$$,
                 'P0001', 'Can''t undo: someone has already signed in to this business.',
                 'undo refused: the owner has signed in');
select throws_ok($$select public.foundation_undo_create_client(pg_temp.id('new4'))$$,
                 'P0001', 'Can''t undo: this business already has people or data.',
                 'undo refused: another table has rows for the business');
select throws_ok($$select public.foundation_undo_create_client(pg_temp.id('new5'))$$,
                 'P0001', 'Can''t undo: this business already has people or data.',
                 'undo refused: the business has an invited person besides its owner');
select throws_ok($$select public.foundation_undo_create_client('79999999-0000-4000-8000-000000000000')$$,
                 'P0002', 'Nothing to undo: there is no such business.', 'undo refused: no such business');

select throws_ok($$select public.foundation_undo_invited_user('70000000-0000-4000-8000-000000000003')$$,
                 'P0001', 'Can''t undo: this person is no longer just invited.', 'undo refused: an active person');
select throws_ok($$select public.foundation_undo_invited_user('71000000-0000-4000-8000-000000000004')$$,
                 'P0001', 'Can''t undo: this is the business''s only admin. Undo the business instead.',
                 'undo refused: the business''s only owner');
select throws_ok($$select public.foundation_undo_invited_user('72000000-0000-4000-8000-000000000004')$$,
                 'P0001', 'Can''t undo: this person already has data.', 'undo refused: rows point at the person');
select throws_ok($$select public.foundation_undo_invited_user('79999999-0000-4000-8000-000000000000')$$,
                 'P0002', 'Nothing to undo: this person isn''t in a business.', 'undo refused: no users row');
select pg_temp.sign_out();

update auth.users set last_sign_in_at = now() where id = '72000000-0000-4000-8000-000000000003';
select pg_temp.sign_in_service();
select throws_ok($$select public.foundation_undo_invited_user('72000000-0000-4000-8000-000000000003')$$,
                 'P0001', 'Can''t undo: this person has already signed in.', 'undo refused: the person has signed in');
select pg_temp.sign_out();

select is((select count(*) from public.clients
           where id in (pg_temp.id('new3'), pg_temp.id('new4'), pg_temp.id('new5'))), 3::bigint,
          'every refused undo left its business in place');
select is((select count(*) from public.users where id in ('71000000-0000-4000-8000-000000000004',
                                                        '72000000-0000-4000-8000-000000000003',
                                                        '72000000-0000-4000-8000-000000000004')),
          3::bigint, 'every refused undo left its person in place');

-- The order callers must use: the users row first, then the Auth user.
select throws_ok($$delete from auth.users where id = '71000000-0000-4000-8000-000000000004'$$,
                 '23503', null, 'an Auth user can''t be deleted while their users row exists');

select * from finish();
rollback;
