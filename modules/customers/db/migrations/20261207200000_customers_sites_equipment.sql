-- customers, Phase 1: customers, their sites, the equipment at each site (modules/customers/SPEC.md).
--
-- Why: a job must say exactly whose machine, where; jobs calls customers_check_place() on every
-- job create and change. The fake shop's customers.json has 6 customers, 8 sites, 17 machines.
--
-- Adds (add-only):
--   customers, customer_sites, customer_equipment  (client data: foundation_protect_table, audited)
--   customers_add_customer(...)        one save: a new customer and its first site
--   customers_delete(what, id)         deletes a row with no job history (and what hangs off it)
--   customers_check_place(customer_id, site_id, equipment_id)   for jobs
--   customers_setup_status()           the "Customers" setup step's check
--   views customers_customer_v1, customers_site_v1, customers_equipment_v1
--   module row (core), setup step "Customers" (optional, after foundation)
--
-- Who is who (as in foundation): "app user" = database role anon or authenticated. "Our side" =
-- service_role or postgres (the seed, migrations, our scripts). Row rules apply to app users;
-- the field rules below apply to everyone.
--
-- Trigger order: Postgres fires BEFORE triggers in name order, so foundation's _foundation_client_id
-- (the wall) runs first, then customers_rules. A row sent for another business is refused with the
-- wall's message before anything here runs.

-- ---------------------------------------------------------------------------------------------
-- 1. The module and its version
-- ---------------------------------------------------------------------------------------------

select public.foundation_register_module('customers', 'Customers', true, '{}');

insert into public.module_versions (module, version) values ('customers', '0.1.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();

-- ---------------------------------------------------------------------------------------------
-- 2. Shared checks (the same words as foundation's business details)
-- ---------------------------------------------------------------------------------------------

-- "n3l0a1" -> "N3L 0A1"; blank -> empty. Same tidying as foundation_clients_details.
create function public.customers_tidy_postal(value text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when length(pc) = 6 then substr(pc, 1, 3) || ' ' || substr(pc, 4, 3) else pc end
  from (select nullif(upper(regexp_replace(coalesce(value, ''), '\s', '', 'g')), '') as pc) x
$$;

-- What's wrong with an address's province and postal code (already tidied), in field order.
-- Empty array = fine. Both may be empty: only the name is required.
create function public.customers_address_problems(province text, postal_code text)
returns text[]
language sql
stable
set search_path = ''
as $$
  select array_remove(array[
    case when province is not null
          and not exists (select 1 from public.foundation_provinces() p where p.code = province)
         then 'Province must be a Canadian province or territory.' end,
    -- Canada Post: no D, F, I, O, Q or U anywhere; no W or Z as the first letter (as foundation).
    case when postal_code is not null
          and postal_code !~ '^[ABCEGHJ-NPRSTVXY][0-9][ABCEGHJ-NPRSTV-Z] [0-9][ABCEGHJ-NPRSTV-Z][0-9]$'
         then 'Postal code looks like A1A 1A1.' end
  ], null)
$$;

-- name@example.com shape: something, @, something with a dot, no spaces.
create function public.customers_email_ok(email text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select email is null or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
$$;

-- A name at the end of a sentence: "Cambridge Conveyor Co." gets no second full stop.
create function public.customers_end(name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select name || case when name like '%.' then '' else '.' end
$$;

-- Is the signed-in person an active Admin (role code owner) or office person? Reads users
-- through its row rules, so only ever the caller's own business.
create function public.customers_caller_can_change()
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.users
    where id = auth.uid() and role in ('owner', 'office') and status = 'active'
  )
$$;

-- App users must be an Admin or office person to add, change, archive or delete anything here.
create function public.customers_require_changer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and not public.customers_caller_can_change() then
    raise exception 'Only an admin or office staff can change customers.' using errcode = '42501';
  end if;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. The tables
-- ---------------------------------------------------------------------------------------------

create table public.customers (
  id           uuid primary key default gen_random_uuid(),
  client_id    uuid not null references public.clients (id),
  name         text not null,
  contact_name text,
  phone        text,
  email        text,
  notes        text,
  archived_at  timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table public.customer_sites (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  customer_id uuid not null references public.customers (id),
  name        text not null,
  street      text,
  city        text,
  province    text,
  postal_code text,
  notes       text,
  archived_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table public.customer_equipment (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  site_id     uuid not null references public.customer_sites (id),
  name        text not null,
  make        text,
  model       text,
  serial      text,
  notes       text,
  archived_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index customers_client_id_idx on public.customers (client_id);
create index customer_sites_customer_id_idx on public.customer_sites (customer_id);
create index customer_sites_client_id_idx on public.customer_sites (client_id);
create index customer_equipment_site_id_idx on public.customer_equipment (site_id);
create index customer_equipment_client_id_idx on public.customer_equipment (client_id);

-- The last word on "no duplicates" (the triggers below say it in plain words first).
create unique index customers_active_name_key
  on public.customers (client_id, lower(name)) where archived_at is null;
create unique index customer_sites_active_name_key
  on public.customer_sites (customer_id, lower(name)) where archived_at is null;
create unique index customer_equipment_active_name_key
  on public.customer_equipment (site_id, lower(name)) where archived_at is null;

select public.foundation_protect_table('public.customers');
select public.foundation_protect_table('public.customer_sites');
select public.foundation_protect_table('public.customer_equipment');

-- ---------------------------------------------------------------------------------------------
-- 4. Job history: does any other module's row point at this one?
-- ---------------------------------------------------------------------------------------------

-- True when a row in any table outside customers' own three has a foreign key to this row
-- (jobs' customer_id, site_id, equipment_id once jobs exists; anything later too). Found from
-- the catalog, so no module list is kept here. Reads as the caller: those rows are in the same
-- business. The foreign key itself is the backstop if a row were ever hidden from the caller.
create function public.customers_has_history(target regclass, row_id uuid)
returns boolean
language plpgsql
stable
set search_path = ''
as $$
declare
  fk record;
  found_one boolean;
begin
  for fk in
    select con.conrelid::regclass as tbl, a.attname as col
    from pg_catalog.pg_constraint con
    join pg_catalog.pg_attribute a on a.attrelid = con.conrelid and a.attnum = con.conkey[1]
    where con.contype = 'f' and con.confrelid = target and cardinality(con.conkey) = 1
      and con.conrelid not in ('public.customers'::regclass, 'public.customer_sites'::regclass,
                               'public.customer_equipment'::regclass)
  loop
    execute format('select exists (select 1 from %s where %I = $1)', fk.tbl, fk.col)
      into found_one using row_id;
    if found_one then
      return true;
    end if;
  end loop;
  return false;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 5. Row rules: who may change, tidying, names, addresses, links, moves, deletes
-- ---------------------------------------------------------------------------------------------

create function public.customers_customers_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  perform public.customers_require_changer();
  if tg_op = 'DELETE' then
    if public.customers_has_history('public.customers', old.id) then
      raise exception 'This has jobs, so it can''t be deleted. Archive it instead.' using errcode = '23503';
    end if;
    return old;
  end if;

  new.name         := btrim(coalesce(new.name, ''));
  new.contact_name := nullif(btrim(new.contact_name), '');
  new.phone        := nullif(btrim(new.phone), '');
  new.email        := nullif(btrim(new.email), '');
  new.notes        := nullif(btrim(new.notes), '');
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;

  if new.name = '' then
    raise exception 'Add a name.' using errcode = '23514';
  end if;
  if not public.customers_email_ok(new.email) then
    raise exception 'Email looks like name@example.com.' using errcode = '23514';
  end if;
  if new.archived_at is null and exists (
       select 1 from public.customers c
       where c.client_id = new.client_id and lower(c.name) = lower(new.name)
         and c.archived_at is null and c.id <> new.id) then
    raise exception 'There''s already a customer called %', public.customers_end(new.name) using errcode = '23505';
  end if;
  return new;
end
$$;

create function public.customers_sites_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  owner_client uuid;
  problems     text[];
begin
  perform public.customers_require_changer();
  if tg_op = 'DELETE' then
    if public.customers_has_history('public.customer_sites', old.id) then
      raise exception 'This has jobs, so it can''t be deleted. Archive it instead.' using errcode = '23503';
    end if;
    return old;
  end if;

  -- Same business only: the customer must be the row's own business's (foundation's wall words).
  -- An app user can't see another business's customer at all, so "not found" is the same refusal.
  select c.client_id into owner_client from public.customers c where c.id = new.customer_id;
  if (found and owner_client <> new.client_id)
     or (not found and current_user in ('anon', 'authenticated') and new.customer_id is not null) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and new.customer_id is distinct from old.customer_id then
    raise exception 'A site can''t move to another customer.' using errcode = '23514';
  end if;

  new.name        := btrim(coalesce(new.name, ''));
  new.street      := nullif(btrim(new.street), '');
  new.city        := nullif(btrim(new.city), '');
  new.province    := nullif(upper(btrim(new.province)), '');
  new.postal_code := public.customers_tidy_postal(new.postal_code);
  new.notes       := nullif(btrim(new.notes), '');
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;

  if new.name = '' then
    raise exception 'Add a name.' using errcode = '23514';
  end if;
  problems := public.customers_address_problems(new.province, new.postal_code);
  if cardinality(problems) > 0 then
    raise exception '%', problems[1] using errcode = '23514';
  end if;
  if new.archived_at is null and exists (
       select 1 from public.customer_sites s
       where s.customer_id = new.customer_id and lower(s.name) = lower(new.name)
         and s.archived_at is null and s.id <> new.id) then
    raise exception 'There''s already a site called % for this customer.', new.name using errcode = '23505';
  end if;
  return new;
end
$$;

create function public.customers_equipment_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  site_client   uuid;
  new_customer  uuid;
  old_customer  uuid;
begin
  perform public.customers_require_changer();
  if tg_op = 'DELETE' then
    if public.customers_has_history('public.customer_equipment', old.id) then
      raise exception 'This has jobs, so it can''t be deleted. Archive it instead.' using errcode = '23503';
    end if;
    return old;
  end if;

  select s.client_id, s.customer_id into site_client, new_customer
  from public.customer_sites s where s.id = new.site_id;
  if (found and site_client <> new.client_id)
     or (not found and current_user in ('anon', 'authenticated') and new.site_id is not null) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  -- A machine may move between its customer's sites (its history moves with it), never to
  -- another customer.
  if tg_op = 'UPDATE' and new.site_id is distinct from old.site_id then
    select s.customer_id into old_customer from public.customer_sites s where s.id = old.site_id;
    if new_customer is distinct from old_customer then
      raise exception 'Equipment can only move between this customer''s sites.' using errcode = '23514';
    end if;
  end if;

  new.name   := btrim(coalesce(new.name, ''));
  new.make   := nullif(btrim(new.make), '');
  new.model  := nullif(btrim(new.model), '');
  new.serial := nullif(btrim(new.serial), '');
  new.notes  := nullif(btrim(new.notes), '');
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;

  if new.name = '' then
    raise exception 'Add a name.' using errcode = '23514';
  end if;
  if new.archived_at is null and exists (
       select 1 from public.customer_equipment e
       where e.site_id = new.site_id and lower(e.name) = lower(new.name)
         and e.archived_at is null and e.id <> new.id) then
    raise exception 'There''s already equipment called % at this site.', new.name using errcode = '23505';
  end if;
  return new;
end
$$;

create trigger customers_rules
  before insert or update or delete on public.customers
  for each row execute function public.customers_customers_rules();
create trigger customers_rules
  before insert or update or delete on public.customer_sites
  for each row execute function public.customers_sites_rules();
create trigger customers_rules
  before insert or update or delete on public.customer_equipment
  for each row execute function public.customers_equipment_rules();

create trigger foundation_audit
  after insert or update or delete on public.customers
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.customer_sites
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.customer_equipment
  for each row execute function public.foundation_audit();

-- A customer has at least one site. Checked when the transaction ends, so a new customer and its
-- first site can be saved together (customers_add_customer, the import, the seed). Fires for a
-- new customer, and for a site deleted (its customer may be left with none). A customer deleted
-- in the same transaction is not checked.
create function public.customers_needs_site()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  cid uuid;
begin
  if tg_table_name = 'customers' then
    cid := new.id;
  else
    cid := old.customer_id;
  end if;
  if exists (select 1 from public.customers c where c.id = cid)
     and not exists (select 1 from public.customer_sites s where s.customer_id = cid) then
    raise exception 'Add at least one site: where the work happens.' using errcode = '23514';
  end if;
  return null;
end
$$;

create constraint trigger customers_needs_site
  after insert on public.customers
  deferrable initially deferred
  for each row execute function public.customers_needs_site();
create constraint trigger customers_needs_site
  after delete on public.customer_sites
  deferrable initially deferred
  for each row execute function public.customers_needs_site();

revoke execute on function public.customers_customers_rules() from public, anon, authenticated, service_role;
revoke execute on function public.customers_sites_rules() from public, anon, authenticated, service_role;
revoke execute on function public.customers_equipment_rules() from public, anon, authenticated, service_role;
revoke execute on function public.customers_needs_site() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Saving and deleting through one call
-- ---------------------------------------------------------------------------------------------

-- The Customer form's "Save customer" for a new customer: the customer and its first site in one
-- transaction (the rule "a customer has a site"). Runs as the caller: row rules and every check
-- above apply. Returns the new customer's id.
create function public.customers_add_customer(
  name text, contact_name text, phone text, email text, notes text,
  site_name text, street text, city text, province text, postal_code text, site_notes text)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  new_id uuid;
begin
  perform public.customers_require_changer();
  insert into public.customers (name, contact_name, phone, email, notes)
  values (customers_add_customer.name, customers_add_customer.contact_name, customers_add_customer.phone,
          customers_add_customer.email, customers_add_customer.notes)
  returning id into new_id;
  insert into public.customer_sites (customer_id, name, street, city, province, postal_code, notes)
  values (new_id, customers_add_customer.site_name, customers_add_customer.street, customers_add_customer.city,
          customers_add_customer.province, customers_add_customer.postal_code, customers_add_customer.site_notes);
  return new_id;
end
$$;

-- Deletes a customer, site or machine that no job points at, with what hangs off it (a site's
-- machines; a customer's sites and machines), all or nothing. Anything with history is refused
-- with the spec's words: archive it instead. Runs as the caller (row rules apply: another
-- business's row is "not found").
create function public.customers_delete(what text, id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  target uuid := customers_delete.id;
begin
  perform public.customers_require_changer();
  if what = 'customer' then
    if not exists (select 1 from public.customers c where c.id = target) then
      raise exception 'That customer wasn''t found.' using errcode = 'P0002';
    end if;
    if public.customers_has_history('public.customers', target)
       or exists (select 1 from public.customer_sites s
                  where s.customer_id = target and public.customers_has_history('public.customer_sites', s.id))
       or exists (select 1 from public.customer_equipment e join public.customer_sites s on s.id = e.site_id
                  where s.customer_id = target and public.customers_has_history('public.customer_equipment', e.id)) then
      raise exception 'This has jobs, so it can''t be deleted. Archive it instead.' using errcode = '23503';
    end if;
    -- Its sites go before it does: "has a site" is checked at the end, when it is gone too.
    set constraints public.customers_needs_site deferred;
    delete from public.customer_equipment e using public.customer_sites s
      where s.id = e.site_id and s.customer_id = target;
    delete from public.customer_sites s where s.customer_id = target;
    delete from public.customers c where c.id = target;
  elsif what = 'site' then
    if not exists (select 1 from public.customer_sites s where s.id = target) then
      raise exception 'That site wasn''t found.' using errcode = 'P0002';
    end if;
    if public.customers_has_history('public.customer_sites', target)
       or exists (select 1 from public.customer_equipment e
                  where e.site_id = target and public.customers_has_history('public.customer_equipment', e.id)) then
      raise exception 'This has jobs, so it can''t be deleted. Archive it instead.' using errcode = '23503';
    end if;
    delete from public.customer_equipment e where e.site_id = target;
    delete from public.customer_sites s where s.id = target;
    -- The customer must keep a site: checked now, so the caller hears it from this call.
    set constraints public.customers_needs_site immediate;
  elsif what = 'equipment' then
    if not exists (select 1 from public.customer_equipment e where e.id = target) then
      raise exception 'That equipment wasn''t found.' using errcode = 'P0002';
    end if;
    delete from public.customer_equipment e where e.id = target;
  else
    raise exception 'Delete a customer, site or equipment.' using errcode = '22023';
  end if;
end
$$;

revoke execute on function public.customers_add_customer(text, text, text, text, text, text, text, text, text, text, text) from public, anon;
revoke execute on function public.customers_delete(text, uuid) from public, anon;
grant execute on function public.customers_add_customer(text, text, text, text, text, text, text, text, text, text, text) to authenticated, service_role;
grant execute on function public.customers_delete(text, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. The place check jobs calls on every job create and change
-- ---------------------------------------------------------------------------------------------

-- Returns nothing when the customer, site and machine (optional) fit together, are in the
-- caller's business and aren't archived; otherwise refuses with the spec's message. Runs as the
-- caller, so another business's row is never seen: "This record belongs to another business."
-- Order: missing, other business, fit, archived (customer, then site, then machine).
create function public.customers_check_place(customer_id uuid, site_id uuid, equipment_id uuid)
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  c public.customers;
  s public.customer_sites;
  e public.customer_equipment;
begin
  if customers_check_place.customer_id is null then
    raise exception 'Choose a customer.' using errcode = '23502';
  end if;
  if customers_check_place.site_id is null then
    raise exception 'Choose a site.' using errcode = '23502';
  end if;

  select * into c from public.customers x where x.id = customers_check_place.customer_id;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into s from public.customer_sites x where x.id = customers_check_place.site_id;
  if not found or s.client_id <> c.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if customers_check_place.equipment_id is not null then
    select * into e from public.customer_equipment x where x.id = customers_check_place.equipment_id;
    if not found or e.client_id <> c.client_id then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;

  if s.customer_id <> c.id then
    raise exception 'That site isn''t one of this customer''s.' using errcode = '23514';
  end if;
  if e.id is not null and e.site_id <> s.id then
    raise exception 'That equipment isn''t at this site.' using errcode = '23514';
  end if;

  if c.archived_at is not null then
    raise exception '% is archived. Bring it back first.', c.name using errcode = '23514';
  end if;
  if s.archived_at is not null then
    raise exception '% is archived. Bring it back first.', s.name using errcode = '23514';
  end if;
  if e.id is not null and e.archived_at is not null then
    raise exception '% is archived. Bring it back first.', e.name using errcode = '23514';
  end if;
end
$$;

revoke execute on function public.customers_check_place(uuid, uuid, uuid) from public, anon;
grant execute on function public.customers_check_place(uuid, uuid, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 8. The setup step (docs/CONTRACTS.md §9)
-- ---------------------------------------------------------------------------------------------

-- Done when the signed-in person's business has a customer that isn't archived, with a site that
-- isn't archived. One row, or none when nobody (or nobody with a business) is signed in.
create function public.customers_setup_status()
returns table (done boolean, missing text[])
language sql
stable
set search_path = ''
as $$
  select d, case when d then '{}'::text[] else array['Add your first customer, or import your customer list.'] end
  from (
    select exists (
      select 1 from public.customers c join public.customer_sites s on s.customer_id = c.id
      where c.client_id = me.id and c.archived_at is null and s.archived_at is null) as d
    from (select public.foundation_current_client_id() as id) me
    where me.id is not null
  ) x
$$;

revoke execute on function public.customers_setup_status() from public, anon;
grant execute on function public.customers_setup_status() to authenticated, service_role;

-- Optional, after foundation's Business details, not an add-on. The screen is the Customers list
-- (Add customer, Import customers); the shell wires the route.
select public.foundation_register_setup_step('customers', 'Customers', false, array['foundation'],
                                             '/customers', false);

-- ---------------------------------------------------------------------------------------------
-- 9. The views other modules read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- security_invoker: each view reads through the caller's own row rules (own business only).
create view public.customers_customer_v1 with (security_invoker = true) as
  select c.id, c.name, c.contact_name, c.phone, c.email, c.archived_at is not null as archived
  from public.customers c;

create view public.customers_site_v1 with (security_invoker = true) as
  select s.id, s.customer_id, s.name, s.street, s.city, s.province, s.postal_code,
         s.archived_at is not null as archived
  from public.customer_sites s;

create view public.customers_equipment_v1 with (security_invoker = true) as
  select e.id, e.site_id, s.customer_id, e.name, e.make, e.model, e.serial,
         e.archived_at is not null as archived
  from public.customer_equipment e
  join public.customer_sites s on s.id = e.site_id;

revoke all on public.customers_customer_v1, public.customers_site_v1, public.customers_equipment_v1
  from public, anon, authenticated, service_role;
grant select on public.customers_customer_v1, public.customers_site_v1, public.customers_equipment_v1
  to authenticated, service_role;
