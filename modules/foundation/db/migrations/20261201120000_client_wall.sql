-- foundation, slice (a): the client wall.
--
-- Why: worst bug #1 is one client seeing another client's data. Every client-data table in every
-- module gets the same row rules and the same fill-in trigger, through foundation_protect_table,
-- so the wall is built one way only and tested in one place (db/tests/isolation.sql).
--
-- Adds: roles, plans, clients, users, module_versions, audit_log;
--       foundation_current_client_id(), foundation_protect_table(table), foundation_audit().
-- Left for later slices (new, add-only migrations): business details on clients (d), modules,
-- client_modules, setup_steps (d), the create/invite helpers (c).
--
-- "App user" below means a request made through the app: the database role is `anon` or
-- `authenticated`. Our side (service key, migrations, the seed) runs as `service_role` or
-- `postgres`.

-- ---------------------------------------------------------------------------------------------
-- 1. Lists that are the same for every business (not client data, read-only to the app)
-- ---------------------------------------------------------------------------------------------

create table public.roles (
  code        text primary key,
  name        text not null,
  description text not null
);

insert into public.roles (code, name, description) values
  ('owner',  'Owner',  'Runs the business: changes its settings, people''s roles and who can sign in.'),
  ('office', 'Office', 'Office work: customers, jobs, scheduling and invoices.'),
  ('tech',   'Tech',   'Does the work, in the shop or in the field.');

create table public.plans (
  code        text primary key,
  name        text not null,
  price_cents integer not null check (price_cents >= 0),
  currency    text not null default 'CAD' check (currency ~ '^[A-Z]{3}$'),
  max_people  integer not null check (max_people > 0)
);

-- Prices: docs/DECISIONS.md (solo $25, 1-5 people $50, 6-10 people $75, CAD).
insert into public.plans (code, name, price_cents, currency, max_people) values
  ('solo',    'Solo',            2500, 'CAD',  1),
  ('team_5',  'Team of up to 5', 5000, 'CAD',  5),
  ('team_10', 'Team of up to 10', 7500, 'CAD', 10);

create table public.module_versions (
  module     text primary key,
  version    text not null check (version ~ '^\d+\.\d+\.\d+$'),
  updated_at timestamptz not null default now()
);

insert into public.module_versions (module, version) values ('foundation', '0.0.1');

-- Read by everyone, written by nobody through the app. RLS is on as well, so a missed grant
-- still can't open a write.
alter table public.roles enable row level security;
alter table public.roles force row level security;
alter table public.plans enable row level security;
alter table public.plans force row level security;
alter table public.module_versions enable row level security;
alter table public.module_versions force row level security;

create policy foundation_everyone_reads on public.roles for select using (true);
create policy foundation_everyone_reads on public.plans for select using (true);
create policy foundation_everyone_reads on public.module_versions for select using (true);

revoke insert, update, delete, truncate on public.roles, public.plans, public.module_versions
  from anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Clients and users
-- ---------------------------------------------------------------------------------------------

-- A real time zone name, as Postgres knows them ('America/Toronto').
create function public.foundation_is_time_zone(zone text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (select 1 from pg_catalog.pg_timezone_names where name = zone)
$$;

create table public.clients (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (btrim(name) <> ''),
  time_zone  text not null default 'America/Toronto'
             check (public.foundation_is_time_zone(time_zone)),
  currency   text not null default 'CAD' check (currency ~ '^[A-Z]{3}$'),
  plan_code  text not null references public.plans (code),
  status     text not null default 'active' check (status in ('active', 'suspended', 'closed')),
  created_at timestamptz not null default now()
);

create table public.users (
  id         uuid primary key references auth.users (id),
  client_id  uuid not null references public.clients (id),
  full_name  text not null check (btrim(full_name) <> ''),
  email      text not null check (email ~ '^[^@\s]+@[^@\s]+$'),
  role       text not null references public.roles (code),
  status     text not null default 'invited' check (status in ('active', 'invited', 'disabled')),
  created_at timestamptz not null default now()
);

create index users_client_id_idx on public.users (client_id);
-- One email signs in to one business (the directory maps each email to one client).
create unique index users_email_key on public.users (lower(email));

-- ---------------------------------------------------------------------------------------------
-- 3. The signed-in user's client
-- ---------------------------------------------------------------------------------------------

-- Empty (null) when nobody is signed in, when the user has no users row, or when the user is
-- disabled. Every row rule compares against this, so empty means "matches nothing".
-- Security definer: it must read users without going through users' own row rules.
create function public.foundation_current_client_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select u.client_id
  from public.users u
  where u.id = auth.uid()
    and u.status <> 'disabled'
$$;

-- ---------------------------------------------------------------------------------------------
-- 4. The fill-in trigger and foundation_protect_table
-- ---------------------------------------------------------------------------------------------

-- Fills in client_id on a new row; refuses another client's client_id; refuses moving a row.
-- Named with a leading underscore on each table (_foundation_client_id) so it fires before
-- any other BEFORE trigger: Postgres fires them in name order.
create function public.foundation_client_id_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  mine uuid := public.foundation_current_client_id();
  app  boolean := current_user in ('anon', 'authenticated');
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

-- The only way to set up row rules on a client-data table. Run once per table, in the owning
-- module's migration:   select public.foundation_protect_table('public.jobs');
-- Safe to run again on the same table.
create function public.foundation_protect_table(target regclass)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if not exists (
    select 1 from pg_catalog.pg_attribute
    where attrelid = target and attname = 'client_id' and not attisdropped
      and atttypid = 'uuid'::regtype and attnotnull
  ) then
    raise exception 'foundation_protect_table: % needs a "client_id uuid not null" column.', target;
  end if;

  execute format('alter table %s enable row level security', target);
  execute format('alter table %s force row level security', target);

  execute format('drop policy if exists foundation_client_read on %s', target);
  execute format('drop policy if exists foundation_client_add on %s', target);
  execute format('drop policy if exists foundation_client_change on %s', target);
  execute format('drop policy if exists foundation_client_remove on %s', target);

  execute format('create policy foundation_client_read on %s for select '
                 'using (client_id = (select public.foundation_current_client_id()))', target);
  execute format('create policy foundation_client_add on %s for insert '
                 'with check (client_id = (select public.foundation_current_client_id()))', target);
  execute format('create policy foundation_client_change on %s for update '
                 'using (client_id = (select public.foundation_current_client_id())) '
                 'with check (client_id = (select public.foundation_current_client_id()))', target);
  execute format('create policy foundation_client_remove on %s for delete '
                 'using (client_id = (select public.foundation_current_client_id()))', target);

  execute format('drop trigger if exists _foundation_client_id on %s', target);
  execute format('create trigger _foundation_client_id before insert or update on %s '
                 'for each row execute function public.foundation_client_id_guard()', target);

  -- Row rules don't apply to TRUNCATE, so the app roles never get it.
  execute format('revoke truncate on %s from anon, authenticated', target);
end
$$;

-- Migrations only.
revoke execute on function public.foundation_protect_table(regclass)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. The audit log
-- ---------------------------------------------------------------------------------------------

create table public.audit_log (
  id            bigint generated always as identity primary key,
  -- No foreign key on purpose: history must outlive the row it describes.
  client_id     uuid not null,
  at            timestamptz not null default now(),
  actor_user_id uuid,
  table_name    text not null,
  row_id        text,
  action        text not null check (action in ('insert', 'update', 'delete')),
  changes       jsonb not null
);

create index audit_log_client_at_idx on public.audit_log (client_id, at);

-- Add-only: nobody changes or deletes a row, our side included. Only the database itself
-- (foundation_audit) adds rows.
create function public.foundation_audit_log_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if current_user in ('anon', 'authenticated') then
      raise exception 'The audit log is written by the database only.' using errcode = '42501';
    end if;
    return new;
  end if;
  raise exception 'The audit log can''t be changed.' using errcode = '42501';
end
$$;

-- One audit_log row per change. Attach as an AFTER ... FOR EACH ROW trigger.
-- Security definer so it can add rows the caller can't add directly.
create function public.foundation_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_row jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  new_row jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  r       jsonb := coalesce(new_row, old_row);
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
  );
  return null;
end
$$;

revoke execute on function public.foundation_audit() from public, anon, authenticated;

select public.foundation_protect_table('public.audit_log');

create trigger foundation_audit_log_guard
  before insert or update or delete on public.audit_log
  for each row execute function public.foundation_audit_log_guard();
create trigger foundation_audit_log_no_truncate
  before truncate on public.audit_log
  for each statement execute function public.foundation_audit_log_guard();

-- ---------------------------------------------------------------------------------------------
-- 6. Row rules and owner rules for clients and users
-- ---------------------------------------------------------------------------------------------

-- clients is the client itself: a user sees and changes only the row whose id is their client.
-- No add or delete rule: only our side creates a business (slice c).
alter table public.clients enable row level security;
alter table public.clients force row level security;
create policy foundation_client_read on public.clients for select
  using (id = (select public.foundation_current_client_id()));
create policy foundation_client_change on public.clients for update
  using (id = (select public.foundation_current_client_id()))
  with check (id = (select public.foundation_current_client_id()));
revoke truncate on public.clients from anon, authenticated;

select public.foundation_protect_table('public.users');

-- Is the signed-in user an active owner? Reads users through its row rules, so it only ever
-- sees the caller's own business.
create function public.foundation_caller_is_owner()
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.users
    where id = auth.uid() and role = 'owner' and status = 'active'
  )
$$;

create function public.foundation_clients_rules()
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
    raise exception 'Only an owner can change this.' using errcode = '42501';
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

create trigger foundation_clients_rules
  before insert or update or delete on public.clients
  for each row execute function public.foundation_clients_rules();

create function public.foundation_users_rules()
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
        raise exception 'Only an owner can change this.' using errcode = '42501';
      end if;
    end if;
    if tg_op = 'UPDATE'
       and (new.id is distinct from old.id
            or new.email is distinct from old.email
            or new.created_at is distinct from old.created_at) then
      raise exception 'Only HorseBenchSuite can change this.' using errcode = '42501';
    end if;
  end if;

  -- Everyone, our side included: never leave a business without an active owner.
  if tg_op in ('UPDATE', 'DELETE')
     and old.role = 'owner' and old.status = 'active'
     and (tg_op = 'DELETE' or new.role <> 'owner' or new.status <> 'active') then
    -- One change at a time per business, so two owners can't remove each other at once.
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(old.client_id::text, 0));
    if not exists (
      select 1 from public.users
      where client_id = old.client_id and id <> old.id and role = 'owner' and status = 'active'
    ) then
      raise exception 'This business needs at least one owner.' using errcode = '23514';
    end if;
  end if;
  return coalesce(new, old);
end
$$;

create trigger foundation_users_rules
  before insert or update or delete on public.users
  for each row execute function public.foundation_users_rules();

create trigger foundation_audit
  after insert or update or delete on public.clients
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.users
  for each row execute function public.foundation_audit();

-- Trigger and rule helpers are not for calling through the API.
revoke execute on function public.foundation_client_id_guard() from public, anon, authenticated, service_role;
revoke execute on function public.foundation_audit_log_guard() from public, anon, authenticated, service_role;
revoke execute on function public.foundation_clients_rules() from public, anon, authenticated, service_role;
revoke execute on function public.foundation_users_rules() from public, anon, authenticated, service_role;
