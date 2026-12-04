-- Invited -> active when the person chooses their password, also when Auth already holds a
-- password nobody knows. The invite-user Edge Function creates the sign-in with Auth's admin
-- "create user", which stores a random password hash (measured: 60 characters, never empty),
-- so "empty -> set" alone never fires for those people.
--
-- Makes its own business and Auth users inside the test (no seed needed); rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.make_person(uid uuid, mail text, pw text, role text, status text)
returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail, pw);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, '7a000000-0000-4000-8000-000000000000', 'Test Person', mail, role, status);
$$;

create function pg_temp.status(uid uuid) returns text language sql as $$
  select status from public.users where id = uid
$$;

insert into public.clients (id, name, time_zone, plan_code, status)
values ('7a000000-0000-4000-8000-000000000000', 'Password Test', 'America/Toronto', 'team_5', 'active');
select pg_temp.make_person('7a000000-0000-4000-8000-000000000001', 'admin@pw.test', 'admin-hash', 'owner', 'active');
-- p2..p5: invited, created the invite-user way (a random hash nobody knows)
select pg_temp.make_person('7a000000-0000-4000-8000-000000000002', 'p2@pw.test', 'random-hash-2', 'tech', 'invited');
select pg_temp.make_person('7a000000-0000-4000-8000-000000000003', 'p3@pw.test', 'random-hash-3', 'tech', 'invited');
select pg_temp.make_person('7a000000-0000-4000-8000-000000000004', 'p4@pw.test', 'random-hash-4', 'tech', 'disabled');
select pg_temp.make_person('7a000000-0000-4000-8000-000000000005', 'p5@pw.test', 'random-hash-5', 'office', 'invited');

-- Following the link, a re-sent invite, confirming the email: none of these is a password choice.
update auth.users set last_sign_in_at = now(), email_confirmed_at = now(), invited_at = now()
where id = '7a000000-0000-4000-8000-000000000002';
select is(pg_temp.status('7a000000-0000-4000-8000-000000000002'), 'invited',
          'following the invite link (signed in, email confirmed) leaves the person invited');

update auth.users set encrypted_password = encrypted_password
where id = '7a000000-0000-4000-8000-000000000002';
select is(pg_temp.status('7a000000-0000-4000-8000-000000000002'), 'invited',
          'writing the same password hash back leaves the person invited');

update auth.users set encrypted_password = 'chosen-hash-2' where id = '7a000000-0000-4000-8000-000000000002';
select is(pg_temp.status('7a000000-0000-4000-8000-000000000002'), 'active',
          'an invited person with a random hash who chooses a password becomes active');

update auth.users set encrypted_password = 'chosen-hash-4' where id = '7a000000-0000-4000-8000-000000000004';
select is(pg_temp.status('7a000000-0000-4000-8000-000000000004'), 'disabled',
          'a disabled person who chooses a password stays disabled');

update auth.users set encrypted_password = 'new-admin-hash' where id = '7a000000-0000-4000-8000-000000000001';
select is(pg_temp.status('7a000000-0000-4000-8000-000000000001'), 'active',
          'an active person changing their password stays active');

update auth.users set encrypted_password = '' where id = '7a000000-0000-4000-8000-000000000005';
select is(pg_temp.status('7a000000-0000-4000-8000-000000000005'), 'invited',
          'a password cleared to empty is not a choice: still invited');

select is(pg_temp.status('7a000000-0000-4000-8000-000000000003'), 'invited',
          'a person nobody touched stays invited');

select * from finish();
rollback;
