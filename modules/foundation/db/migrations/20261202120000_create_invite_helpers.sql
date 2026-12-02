-- foundation, slice (c) part 1: the create and invite helpers.
--
-- Why: the backoffice create-client script and the invite-user Edge Function do the Supabase
-- Auth step (only possible with the service key), then call these SQL helpers for the database
-- part. Only our side may call them, and every step must be undoable ("all or nothing"), so a
-- failed later step never leaves a half-made business or person.
--
-- "Our side" = database role service_role (the service key) or postgres (migrations, seed,
-- tests). Every helper runs with the caller's own role (security invoker), so current_user is
-- the real caller.
--
-- Order callers must use (users.id points at auth.users with no cascade):
--   create:  Auth invite  ->  foundation_create_client_rows  ->  directory write
--   undo:    directory remove  ->  foundation_undo_create_client  ->  Auth delete user
--   invite:  Auth invite  ->  foundation_add_invited_user  ->  directory write
--   undo:    directory remove  ->  foundation_undo_invited_user  ->  Auth delete user

-- ---------------------------------------------------------------------------------------------
-- 1. Our-side check and the facts we need from Supabase Auth
-- ---------------------------------------------------------------------------------------------

create function public.foundation_is_our_side()
returns boolean
language sql
stable
set search_path = ''
as $$
  select current_user in ('service_role', 'postgres')
$$;

-- The Auth user's email and whether they have ever signed in. Security definer because
-- service_role can't read auth.users itself. Our side only.
create function public.foundation_auth_facts(auth_id uuid)
returns table (email text, has_signed_in boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select u.email::text, u.last_sign_in_at is not null
  from auth.users u
  where u.id = foundation_auth_facts.auth_id
$$;

revoke execute on function public.foundation_auth_facts(uuid) from public, anon, authenticated;
grant execute on function public.foundation_auth_facts(uuid) to service_role;

-- Shared checks before a users row is added for an Auth user.
create function public.foundation_check_new_person(auth_id uuid, email text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  auth_email text;
begin
  select f.email into auth_email from public.foundation_auth_facts(auth_id) f;
  if not found then
    raise exception 'There is no sign-in for this person.' using errcode = 'P0002';
  end if;
  if lower(auth_email) is distinct from lower(btrim(email)) then
    raise exception 'The email doesn''t match this person''s sign-in.' using errcode = '22023';
  end if;
  if exists (select 1 from public.users u where u.id = auth_id) then
    raise exception 'This person already belongs to a business.' using errcode = '23505';
  end if;
end
$$;

revoke execute on function public.foundation_check_new_person(uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2. Create a business, add an invited person, check an owner
-- ---------------------------------------------------------------------------------------------

-- Creates the clients row and the owner's users row (owner, invited). Returns the new client id.
-- Sends no email: the caller has already invited the owner through Supabase Auth.
create function public.foundation_create_client_rows(
  client_name     text,
  time_zone       text,
  plan_code       text,
  owner_auth_id   uuid,
  owner_email     text,
  owner_full_name text
)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  new_client uuid;
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  perform public.foundation_check_new_person(owner_auth_id, owner_email);

  insert into public.clients (name, time_zone, plan_code, status)
  values (btrim(client_name),
          coalesce(foundation_create_client_rows.time_zone, 'America/Toronto'),
          foundation_create_client_rows.plan_code,
          'active')
  returning id into new_client;

  insert into public.users (id, client_id, full_name, email, role, status)
  values (owner_auth_id, new_client, btrim(owner_full_name), btrim(owner_email), 'owner', 'invited');

  -- SLICE (d): turn on the core modules for the new business here
  -- (foundation, customers, people, jobs, scheduling, money), once `modules` and
  -- `client_modules` exist. Not done yet: those tables don't exist in slice (c).

  return new_client;
end
$$;

-- Adds a users row (invited) to a business. Sends no email.
create function public.foundation_add_invited_user(
  client_id uuid,
  auth_id   uuid,
  email     text,
  full_name text,
  role      text
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  client_status text;
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  select c.status into client_status from public.clients c
  where c.id = foundation_add_invited_user.client_id;
  if not found then
    raise exception 'There is no such business.' using errcode = 'P0002';
  end if;
  if client_status <> 'active' then
    raise exception 'This business''s account is not active. Contact HorseBenchSuite.' using errcode = '42501';
  end if;
  perform public.foundation_check_new_person(auth_id, email);

  insert into public.users (id, client_id, full_name, email, role, status)
  values (foundation_add_invited_user.auth_id, foundation_add_invited_user.client_id,
          btrim(foundation_add_invited_user.full_name), btrim(foundation_add_invited_user.email),
          foundation_add_invited_user.role, 'invited');
end
$$;

-- Is this person an active owner? Returns one row: (true, their client) or (false, null).
-- An owner of a business that isn't active counts as not an owner.
create function public.foundation_client_is_owner(auth_id uuid)
returns table (is_owner boolean, client_id uuid)
language sql
stable
set search_path = ''
as $$
  select coalesce(bool_or(true), false), (array_agg(u.client_id))[1]
  from public.users u
  join public.clients c on c.id = u.client_id
  where u.id = foundation_client_is_owner.auth_id
    and u.role = 'owner' and u.status = 'active' and c.status = 'active'
$$;

-- Our side only: no message needed, the app roles can't run it at all.
revoke execute on function public.foundation_client_is_owner(uuid) from public, anon, authenticated;
grant execute on function public.foundation_client_is_owner(uuid) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Undo, for "all or nothing"
-- ---------------------------------------------------------------------------------------------

-- The audit log can't be deleted (by anyone), so an undo leaves its history: the insert rows
-- and then delete rows. foundation_audit adds the reason set in hbs.audit_reason to the delete
-- rows, so they say "undone" instead of looking like a real business was removed.
create or replace function public.foundation_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_row jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  new_row jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  r       jsonb := coalesce(new_row, old_row);
  reason  text  := nullif(current_setting('hbs.audit_reason', true), '');
begin
  if tg_op = 'UPDATE' and old_row = new_row then
    return null;  -- nothing changed
  end if;
  insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
  values (
    coalesce((r ->> 'client_id')::uuid,
             case when tg_table_schema = 'public' and tg_table_name = 'clients'
                  then (r ->> 'id')::uuid end),
    auth.uid(),
    tg_table_name,
    r ->> 'id',
    lower(tg_op),
    jsonb_build_object('old', old_row, 'new', new_row)
      || case when reason is not null then jsonb_build_object('reason', reason) else '{}'::jsonb end
  );
  return null;
end
$$;

revoke execute on function public.foundation_audit() from public, anon, authenticated;

-- Rows that point at this person from another table (a foreign key to users.id).
create function public.foundation_rows_pointing_at_user(auth_id uuid)
returns bigint
language plpgsql
set search_path = ''
as $$
declare
  fk record;
  n bigint;
  total bigint := 0;
begin
  for fk in
    select con.conrelid::regclass as tbl, a.attname as col
    from pg_catalog.pg_constraint con
    join pg_catalog.pg_attribute a on a.attrelid = con.conrelid and a.attnum = con.conkey[1]
    where con.contype = 'f' and con.confrelid = 'public.users'::regclass
      and array_length(con.conkey, 1) = 1
  loop
    execute format('select count(*) from %s where %I = $1', fk.tbl, fk.col) into n using auth_id;
    total := total + n;
  end loop;
  return total;
end
$$;

revoke execute on function public.foundation_rows_pointing_at_user(uuid) from public, anon, authenticated;

-- Removes a just-created business and its invited owner row(s). Refuses if anyone has signed
-- in, if it has any person who isn't an invited owner, or if any other table has rows for it.
-- Audit rows stay (marked "undone"). Afterwards the caller deletes the Auth user(s).
create function public.foundation_undo_create_client(client_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  target uuid := foundation_undo_create_client.client_id;
  t regclass;
  n bigint;
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  perform 1 from public.clients c where c.id = target for update;
  if not found then
    raise exception 'Nothing to undo: there is no such business.' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.users u where u.client_id = target
             and not (u.role = 'owner' and u.status = 'invited')) then
    raise exception 'Can''t undo: this business already has people or data.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.users u, public.foundation_auth_facts(u.id) f
             where u.client_id = target and f.has_signed_in) then
    raise exception 'Can''t undo: someone has already signed in to this business.' using errcode = 'P0001';
  end if;
  -- Every other table with a client_id (found from the catalog, so later modules count too).
  for t in
    select c.oid::regclass
    from pg_catalog.pg_class c join pg_catalog.pg_namespace ns on ns.oid = c.relnamespace
    where ns.nspname = 'public' and c.relkind in ('r', 'p')
      and c.relname not in ('users', 'audit_log')
      and exists (select 1 from pg_catalog.pg_attribute a
                  where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
  loop
    execute format('select count(*) from %s where client_id = $1', t) into n using target;
    if n > 0 then
      raise exception 'Can''t undo: this business already has people or data.' using errcode = 'P0001';
    end if;
  end loop;

  perform set_config('hbs.audit_reason', 'undone: business creation rolled back', true);
  delete from public.users u where u.client_id = target;
  delete from public.clients c where c.id = target;
  perform set_config('hbs.audit_reason', '', true);
end
$$;

-- Removes a just-added invited person. Refuses if they aren't invited any more, have signed
-- in, have rows pointing at them, or are their business's only owner (undo the business
-- instead). Audit rows stay (marked "undone"). Afterwards the caller deletes the Auth user.
create function public.foundation_undo_invited_user(auth_id uuid)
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
    raise exception 'Can''t undo: this is the business''s only owner. Undo the business instead.'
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

revoke execute on function public.foundation_undo_create_client(uuid) from public, anon, authenticated;
revoke execute on function public.foundation_undo_invited_user(uuid) from public, anon, authenticated;
grant execute on function public.foundation_undo_create_client(uuid) to service_role;
grant execute on function public.foundation_undo_invited_user(uuid) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. Invited -> active, set by the database
-- ---------------------------------------------------------------------------------------------

-- Watches auth.users.encrypted_password going from empty to set: the moment the person chooses
-- their first password on the Set password screen. Not last_sign_in_at: following the invite
-- link alone signs the person in, and email security scanners follow links too, so a scanner
-- could "accept" an invite. Only invited rows change; a disabled person stays disabled.
create function public.foundation_activate_invited_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.users set status = 'active'
  where id = new.id and status = 'invited';
  return null;
end
$$;

revoke execute on function public.foundation_activate_invited_user() from public, anon, authenticated, service_role;

create trigger foundation_activate_invited_user
  after update of encrypted_password on auth.users
  for each row
  when (coalesce(old.encrypted_password, '') = '' and coalesce(new.encrypted_password, '') <> '')
  execute function public.foundation_activate_invited_user();

-- module_versions stays at foundation 0.0.1 until Phase 0 is finished (then 0.1.0).
