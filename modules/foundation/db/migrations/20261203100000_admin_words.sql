-- People see "Admin" for the top role (Derek, 2026-12-02). Words only: the role code stays
-- 'owner', and no table, column, function or value is renamed.
--
-- Changes the role's name and the three messages that said "owner":
--   "Only an owner can change this."            -> "Only an admin can change this."
--   "This business needs at least one owner."   -> "This business needs at least one admin."
--   "... the business's only owner. ..."        -> "... the business's only admin. ..."
-- The functions below are the slice (a) and (c) versions with only those words changed.

update public.roles
set name = 'Admin',
    description = 'Runs the business: changes its settings, people''s roles and who can sign in.'
where code = 'owner';

create or replace function public.foundation_clients_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return coalesce(new, old);  -- our side
  end if;
  if tg_op = 'INSERT' then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  if not public.foundation_caller_is_owner() then
    raise exception 'Only an admin can change this.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE'
     or new.id is distinct from old.id
     or new.plan_code is distinct from old.plan_code
     or new.status is distinct from old.status
     or new.created_at is distinct from old.created_at then
    raise exception 'Only HorseBenchSuite can change this.' using errcode = '42501';
  end if;
  return new;
end
$$;

create or replace function public.foundation_users_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    if tg_op = 'INSERT' then
      raise exception 'New people are added with an invite.' using errcode = '42501';
    end if;
    if tg_op = 'DELETE'
       or old.id is distinct from auth.uid()
       or new.role is distinct from old.role
       or new.status is distinct from old.status then
      if not public.foundation_caller_is_owner() then
        raise exception 'Only an admin can change this.' using errcode = '42501';
      end if;
    end if;
    if tg_op = 'UPDATE'
       and (new.id is distinct from old.id
            or new.email is distinct from old.email
            or new.created_at is distinct from old.created_at) then
      raise exception 'Only HorseBenchSuite can change this.' using errcode = '42501';
    end if;
  end if;

  -- Everyone, our side included: never leave a business without an active admin.
  if tg_op in ('UPDATE', 'DELETE')
     and old.role = 'owner' and old.status = 'active'
     and (tg_op = 'DELETE' or new.role <> 'owner' or new.status <> 'active') then
    -- One change at a time per business, so two admins can't remove each other at once.
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(old.client_id::text, 0));
    if not exists (
      select 1 from public.users
      where client_id = old.client_id and id <> old.id and role = 'owner' and status = 'active'
    ) then
      raise exception 'This business needs at least one admin.' using errcode = '23514';
    end if;
  end if;
  return coalesce(new, old);
end
$$;

create or replace function public.foundation_undo_invited_user(auth_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  target uuid := foundation_undo_invited_user.auth_id;
  person public.users;
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  select * into person from public.users u where u.id = target for update;
  if not found then
    raise exception 'Nothing to undo: this person isn''t in a business.' using errcode = 'P0002';
  end if;
  if person.status <> 'invited' then
    raise exception 'Can''t undo: this person is no longer just invited.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.foundation_auth_facts(target) f where f.has_signed_in) then
    raise exception 'Can''t undo: this person has already signed in.' using errcode = 'P0001';
  end if;
  if person.role = 'owner' and not exists (
       select 1 from public.users u where u.client_id = person.client_id and u.id <> target
       and u.role = 'owner' and u.status <> 'disabled') then
    raise exception 'Can''t undo: this is the business''s only admin. Undo the business instead.'
      using errcode = 'P0001';
  end if;
  if public.foundation_rows_pointing_at_user(target) > 0 then
    raise exception 'Can''t undo: this person already has data.' using errcode = 'P0001';
  end if;

  perform set_config('hbs.audit_reason', 'undone: invite rolled back', true);
  delete from public.users u where u.id = target;
  perform set_config('hbs.audit_reason', '', true);
end
$$;

-- create or replace keeps the grants; restated so this file reads on its own.
revoke execute on function public.foundation_clients_rules() from public, anon, authenticated, service_role;
revoke execute on function public.foundation_users_rules() from public, anon, authenticated, service_role;
revoke execute on function public.foundation_undo_invited_user(uuid) from public, anon, authenticated;
grant execute on function public.foundation_undo_invited_user(uuid) to service_role;
