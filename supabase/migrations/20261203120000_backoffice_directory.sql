-- backoffice, slice (c) part 1: the directory.
--
-- Why: when we host, every sign-in first asks "where does this user's business live?". The
-- directory answers that. It holds no client business data and never an admin key. Self-hosted
-- copies run this migration too, but the directory stays empty and is never called: nothing in a
-- client's own database depends on a row here.
--
-- Locks:
--   * No app user (anon, authenticated) and not even service_role can read or write the
--     directory's tables directly. Privileges are revoked and row rules are on with no policies.
--   * public.backoffice_directory_write(action, args) is the only writer. Our side only
--     (service_role, or postgres for migrations, seed and tests).
--   * public.directory_lookup(email) is the only reader for the app. Every email, known or not,
--     gets one row of the same shape.
--   * A public_key must be the public key only: an anon JWT or an sb_publishable_ key. Checked by
--     a trigger on every save, so a direct write by postgres can't skip it either.
--
-- The email hash key: 32 random bytes made here, on the database this runs on, kept in
-- directory.hash_key (locked like the rest). It is never in Git. A reset makes a new key; that's
-- fine because no hash is stored outside this database.

create extension if not exists pgcrypto with schema extensions;

create schema directory;

-- ---------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------

create table directory.clients (
  client_id   uuid        primary key,
  name        text        not null check (btrim(name) <> ''),
  api_url     text        not null check (api_url ~ '^https?://[^ ]+$'),
  public_key  text        not null,
  plan_code   text        not null default '',
  placement   text        not null default 'own' check (placement in ('own', 'pod')),
  pod_name    text        not null default '',
  app_version text        not null default '',
  status      text        not null default 'active'
                          check (status in ('active', 'suspended', 'closed', 'moving')),
  updated_at  timestamptz not null default now(),
  constraint clients_pod_name_matches_placement
    check ((placement = 'own' and pod_name = '') or (placement = 'pod' and btrim(pod_name) <> ''))
);

create table directory.logins (
  email_hash text primary key check (email_hash ~ '^[0-9a-f]{64}$'),
  client_id  uuid not null references directory.clients (client_id)
);

create index logins_client_id on directory.logins (client_id);

-- Where an unknown email is sent: the "default address". One row at most. Written by
-- backoffice_directory_write('set_default', ...), never in Git. Locally the seed (or whoever sets
-- up a hosted directory) writes it with the local stack's own public key.
create table directory.default_address (
  id         boolean     primary key default true check (id),
  api_url    text        not null check (api_url ~ '^https?://[^ ]+$'),
  public_key text        not null,
  updated_at timestamptz not null default now()
);

-- The email hash key. One row, made below. Never leaves the database.
create table directory.hash_key (
  id  boolean primary key default true check (id),
  key bytea   not null check (octet_length(key) >= 32)
);

insert into directory.hash_key (key) values (extensions.gen_random_bytes(32));

-- ---------------------------------------------------------------------------------------------
-- 2. Lock it all down
-- ---------------------------------------------------------------------------------------------

alter table directory.clients         enable row level security;
alter table directory.logins          enable row level security;
alter table directory.default_address enable row level security;
alter table directory.hash_key        enable row level security;
-- No policies: no role but the table owner (postgres, which runs the security-definer writer and
-- lookup below) gets a row.

revoke all on schema directory from public, anon, authenticated, service_role;
revoke all on all tables in schema directory from public, anon, authenticated, service_role;
-- (Functions are locked at the end of this file, once they all exist.)

-- ---------------------------------------------------------------------------------------------
-- 3. Helpers (inside directory: nobody but the definer functions can reach them)
-- ---------------------------------------------------------------------------------------------

-- Lower-case, trimmed email.
create function directory.clean_email(email text)
returns text
language sql
immutable
set search_path = ''
as $$
  select lower(btrim(coalesce(email, '')))
$$;

-- HMAC-SHA256 of the cleaned email with the database's own key, as 64 hex characters.
create function directory.email_hash(email text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select encode(extensions.hmac(convert_to(directory.clean_email(email), 'UTF8'), k.key, 'sha256'), 'hex')
  from directory.hash_key k
$$;

-- Is this the public key only? An anon JWT (its payload's "role" is "anon") or an
-- sb_publishable_ key. Anything else (a service_role JWT, an sb_secret_ key, junk) is not.
create function directory.is_public_key(key text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  parts   text[];
  payload text;
  claims  jsonb;
begin
  if key is null then
    return false;
  end if;
  if key ~ '^sb_publishable_[A-Za-z0-9_-]+$' then
    return true;
  end if;
  parts := string_to_array(key, '.');
  if array_length(parts, 1) <> 3 or parts[2] !~ '^[A-Za-z0-9_-]+$' then
    return false;
  end if;
  payload := translate(parts[2], '-_', '+/');
  payload := payload || repeat('=', (4 - length(payload) % 4) % 4);
  begin
    claims := convert_from(decode(payload, 'base64'), 'UTF8')::jsonb;
  exception when others then
    return false;
  end;
  return jsonb_typeof(claims) = 'object' and claims ->> 'role' = 'anon';
end
$$;

-- Second lock on every save, whoever writes: the key must be public, the message names the
-- client so a failed check says which one.
create function directory.check_public_key()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not directory.is_public_key(new.public_key) then
    if tg_table_name = 'clients' then
      raise exception 'Client "%" (%): public_key must be the public key only (an anon key or an sb_publishable_ key), never an admin or secret key.',
        new.name, new.client_id using errcode = '22023';
    else
      raise exception 'Default address: public_key must be the public key only (an anon key or an sb_publishable_ key), never an admin or secret key.'
        using errcode = '22023';
    end if;
  end if;
  new.updated_at := now();
  return new;
end
$$;

create trigger check_public_key before insert or update on directory.clients
  for each row execute function directory.check_public_key();
create trigger check_public_key before insert or update on directory.default_address
  for each row execute function directory.check_public_key();

-- ---------------------------------------------------------------------------------------------
-- 4. The one writer
-- ---------------------------------------------------------------------------------------------

-- Inside work, security definer (owner postgres). Reachable only from the public wrapper below:
-- no app role has usage on schema directory.
create function directory.write(action text, args jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  a      jsonb := coalesce(args, '{}'::jsonb);
  target uuid;
  mail   text;
  n      bigint;
begin
  if jsonb_typeof(a) <> 'object' then
    raise exception 'args must be a JSON object.' using errcode = '22023';
  end if;

  case action

  when 'add_client' then
    target := (a ->> 'client_id')::uuid;
    if target is null then
      raise exception 'add_client needs client_id.' using errcode = '22023';
    end if;
    insert into directory.clients
      (client_id, name, api_url, public_key, plan_code, placement, pod_name, app_version, status)
    values
      (target, btrim(a ->> 'name'), a ->> 'api_url', a ->> 'public_key',
       coalesce(a ->> 'plan_code', ''), coalesce(a ->> 'placement', 'own'),
       coalesce(a ->> 'pod_name', ''), coalesce(a ->> 'app_version', ''),
       coalesce(a ->> 'status', 'active'));
    return jsonb_build_object('ok', true, 'client_id', target);

  when 'set_status' then
    target := (a ->> 'client_id')::uuid;
    update directory.clients c set status = a ->> 'status' where c.client_id = target;
    get diagnostics n = row_count;
    if n = 0 then
      raise exception 'There is no such client in the directory.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('ok', true, 'client_id', target);

  when 'set_address' then
    target := (a ->> 'client_id')::uuid;
    update directory.clients c
       set api_url    = coalesce(a ->> 'api_url', c.api_url),
           public_key = coalesce(a ->> 'public_key', c.public_key),
           placement  = coalesce(a ->> 'placement', c.placement),
           pod_name   = coalesce(a ->> 'pod_name', c.pod_name)
     where c.client_id = target;
    get diagnostics n = row_count;
    if n = 0 then
      raise exception 'There is no such client in the directory.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('ok', true, 'client_id', target);

  when 'remove_client' then
    -- For "all or nothing" undo only: refused while the client still has logins.
    target := (a ->> 'client_id')::uuid;
    if exists (select 1 from directory.logins l where l.client_id = target) then
      raise exception 'Can''t remove this client: it still has sign-in emails. Remove them first.'
        using errcode = 'P0001';
    end if;
    delete from directory.clients c where c.client_id = target;
    get diagnostics n = row_count;
    if n = 0 then
      raise exception 'There is no such client in the directory.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('ok', true, 'client_id', target);

  when 'add_login' then
    target := (a ->> 'client_id')::uuid;
    mail := directory.clean_email(a ->> 'email');
    if mail !~ '^[^@\s]+@[^@\s]+$' then
      raise exception 'add_login needs a valid email.' using errcode = '22023';
    end if;
    if not exists (select 1 from directory.clients c where c.client_id = target) then
      raise exception 'There is no such client in the directory.' using errcode = 'P0002';
    end if;
    if exists (select 1 from directory.logins l where l.email_hash = directory.email_hash(mail)) then
      raise exception 'This email already signs in to a business.' using errcode = '23505';
    end if;
    insert into directory.logins (email_hash, client_id) values (directory.email_hash(mail), target);
    return jsonb_build_object('ok', true, 'client_id', target);

  when 'remove_login' then
    delete from directory.logins l where l.email_hash = directory.email_hash(a ->> 'email');
    get diagnostics n = row_count;
    if n = 0 then
      raise exception 'There is no such sign-in email in the directory.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('ok', true);

  when 'set_default' then
    insert into directory.default_address (id, api_url, public_key)
    values (true, a ->> 'api_url', a ->> 'public_key')
    on conflict (id) do update set api_url = excluded.api_url, public_key = excluded.public_key;
    return jsonb_build_object('ok', true);

  else
    raise exception 'Unknown directory action "%". Use add_client, set_status, set_address, remove_client, add_login, remove_login or set_default.',
      action using errcode = '22023';
  end case;
end
$$;


-- The public name. Security invoker, so current_user is the real caller: anything but our side
-- is refused with the spec's words before reaching the inside work.
create function public.backoffice_directory_write(action text, args jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('service_role', 'postgres') then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  return directory.write(action, args);
end
$$;

-- anon and authenticated may call it only to be told no (and, without usage on schema
-- directory, the inside work would refuse them anyway).
revoke all on function public.backoffice_directory_write(text, jsonb) from public;
grant execute on function public.backoffice_directory_write(text, jsonb) to anon, authenticated, service_role;

-- service_role needs usage on the schema to call directory.write through the wrapper (it still
-- has no rights on any table there).
grant usage on schema directory to service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. The lookup
-- ---------------------------------------------------------------------------------------------

-- One row for every email: the email's client, or the default address (status 'active') for an
-- unknown one, so the answer never shows who has an account. With no default address set, every
-- lookup is refused the same way, known email or not.
create function public.directory_lookup(email text)
returns table (api_url text, public_key text, status text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from directory.default_address) then
    raise exception 'Sign-in isn''t set up yet: the directory has no default address.'
      using errcode = '55000';
  end if;
  return query
    select c.api_url, c.public_key, c.status
    from directory.logins l
    join directory.clients c on c.client_id = l.client_id
    where l.email_hash = directory.email_hash(directory_lookup.email)
    union all
    select d.api_url, d.public_key, 'active'::text
    from directory.default_address d
    where not exists (select 1 from directory.logins l
                      where l.email_hash = directory.email_hash(directory_lookup.email))
    limit 1;
end
$$;

revoke all on function public.directory_lookup(text) from public;
grant execute on function public.directory_lookup(text) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Lock every directory function; service_role may run only the inside writer
-- ---------------------------------------------------------------------------------------------

revoke all on all functions in schema directory from public, anon, authenticated, service_role;
grant execute on function directory.write(text, jsonb) to service_role;