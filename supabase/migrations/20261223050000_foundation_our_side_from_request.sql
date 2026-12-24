-- Our side from the request, not from current_user (AUDIT_LOG P5-3, overseer approved 2026-12-23).
--
-- Why: inside a security definer function current_user is the function's owner (postgres), so
-- foundation_is_our_side() and the guards below counted every definer call as "our side", even
-- one run for Tom or Olive. Nothing exploits it today (every definer function checks its own
-- caller), but one careless definer function would have skipped the client wall's rules.
-- session_user can't decide it either: it is postgres for every pgTAP run, even after SET ROLE.
--
-- An app request = current_user anon or authenticated, OR a request.jwt.claims role other than
-- service_role (PostgREST sets the claims for every API call; they stay set inside definer
-- functions). Fail closed: claims with an unknown role, or no role, count as an app request.
-- No claims at all (migrations, the seed, the Auth server's own triggers, backoffice as postgres)
-- and the service key stay our side.
--
-- Changed:
--   foundation_request_is_app()        new: true for an app request.
--   foundation_is_our_side()           service_role or postgres, and not an app request.
--   foundation_users_rules             app rules for any app request; and for one, the row must be
--   foundation_clients_rules           in the caller's own business (foundation_caller_is_admin()
--                                      asks "admin of their own shop", not "of this row's shop").
--   foundation_client_modules_rules    refuses any app request.
--   foundation_client_id_guard         "app with no business" now includes definer calls, except
--                                      foundation_audit's own audit_log row (an admin who turns
--                                      themself off has no business by the time it is written).
--   foundation_audit_log_guard         an app request may add a row only from inside a trigger
--                                      (foundation_audit, which writes every change's row).
-- Not changed on purpose: foundation_person_menu_rules and foundation_permission_rules. Their admin
-- writes go through definer functions that check admin and shop themselves; they refuse only
-- direct app writes, by current_user, as before.
--
-- people_actions.sql's note ("users_rules treats the update as our side") no longer holds: the
-- definer functions there now meet the app rules too, and pass them (an admin, their own shop).
--
-- Also: foundation 0.14.0.

create function public.foundation_request_is_app()
returns boolean
language sql
stable
set search_path = ''
as $$
  select current_user in ('anon', 'authenticated')
      or coalesce(
           (select coalesce(c ->> 'role', '') <> 'service_role'
            from (select nullif(pg_catalog.current_setting('request.jwt.claims', true), '')::jsonb as c) x
            where x.c is not null),
           false)
$$;

comment on function public.foundation_request_is_app() is
  'True when the request comes from an app user (anon or authenticated), even inside a security definer function. Unknown claim roles count as app (fail closed).';

-- The guards run as the caller, so every role needs it. It says only true or false about the
-- caller's own request.
revoke execute on function public.foundation_request_is_app() from public;
grant execute on function public.foundation_request_is_app() to anon, authenticated, service_role;

create or replace function public.foundation_is_our_side()
returns boolean
language sql
stable
set search_path = ''
as $$
  select current_user in ('service_role', 'postgres') and not public.foundation_request_is_app()
$$;

create or replace function public.foundation_clients_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not public.foundation_request_is_app() then
    return coalesce(new, old);  -- our side
  end if;
  if tg_op = 'INSERT' then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  if old.id is distinct from public.foundation_current_client_id() then
    raise exception 'This record belongs to another business.' using errcode = '42501';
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
  if public.foundation_request_is_app() then
    if tg_op = 'INSERT' then
      raise exception 'New people are added with an invite.' using errcode = '42501';
    end if;
    if old.client_id is distinct from public.foundation_current_client_id() then
      raise exception 'This record belongs to another business.' using errcode = '42501';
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

create or replace function public.foundation_client_modules_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  m       public.modules;
  missing text;
  needs   text;
begin
  if public.foundation_request_is_app() then
    raise exception 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;

  select * into m from public.modules x where x.code = new.module;
  if new.is_on then
    select string_agg(r.name, ' and ' order by r.name) into missing
    from public.modules r
    where r.code = any (m.requires)
      and not r.core
      and not exists (select 1 from public.client_modules cm
                      where cm.client_id = new.client_id and cm.module = r.code and cm.is_on);
    if missing is not null then
      raise exception 'Turn on % first.', missing using errcode = '23514';
    end if;
    new.turned_on_at := case when tg_op = 'UPDATE' and old.is_on then old.turned_on_at else now() end;
    new.turned_off_at := null;
  else
    if m.core then
      raise exception 'Core modules can''t be turned off.' using errcode = '23514';
    end if;
    select string_agg(d.name, ' and ' order by d.name) into needs
    from public.modules d
    join public.client_modules cm on cm.module = d.code and cm.client_id = new.client_id and cm.is_on
    where new.module = any (d.requires);
    if needs is not null then
      raise exception 'Turn off % first.', needs using errcode = '23514';
    end if;
    new.turned_off_at := case when tg_op = 'UPDATE' and not old.is_on then old.turned_off_at else now() end;
  end if;
  return new;
end
$$;

create or replace function public.foundation_client_id_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  mine uuid := public.foundation_current_client_id();
  -- foundation_audit's own row (from inside a trigger) is the one exception: an admin who turns
  -- themself off has no business by the time it writes, and their change must still be logged.
  app  boolean := public.foundation_request_is_app()
                  and not (tg_table_schema = 'public' and tg_table_name = 'audit_log'
                           and pg_catalog.pg_trigger_depth() > 1);
begin
  if tg_op = 'INSERT' then
    if new.client_id is null then
      -- Empty when nobody is signed in: the NOT NULL rule then refuses the row.
      new.client_id := mine;
    elsif (app and mine is null) or (mine is not null and new.client_id <> mine) then
      raise warning 'SECURITY: refused a row for another business: user %, role %, table %.%, own client %, sent client %',
        coalesce(auth.uid()::text, 'none'), current_user, tg_table_schema, tg_table_name,
        coalesce(mine::text, 'none'), new.client_id;
      raise exception 'This record belongs to another business.'
        using errcode = '42501';
    end if;
  elsif tg_op = 'UPDATE' then
    if new.client_id is distinct from old.client_id then
      raise warning 'SECURITY: refused moving a row to another business: user %, role %, table %.%, from client % to %',
        coalesce(auth.uid()::text, 'none'), current_user, tg_table_schema, tg_table_name,
        old.client_id, coalesce(new.client_id::text, 'none');
      raise exception 'A record can''t be moved to another business.'
        using errcode = '42501';
    end if;
  end if;
  return new;
end
$$;

-- Add-only: nobody changes or deletes a row, our side included. Only the database itself
-- (foundation_audit, an AFTER trigger) adds rows for an app request: pg_trigger_depth() is 2 when
-- this guard fires on foundation_audit's insert, and 1 for a direct insert or one from a function.
create or replace function public.foundation_audit_log_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if current_user in ('anon', 'authenticated')
       or (public.foundation_request_is_app() and pg_catalog.pg_trigger_depth() < 2) then
      raise exception 'The audit log is written by the database only.' using errcode = '42501';
    end if;
    return new;
  end if;
  raise exception 'The audit log can''t be changed.' using errcode = '42501';
end
$$;

update public.module_versions set version = '0.14.0', updated_at = now() where module = 'foundation';
