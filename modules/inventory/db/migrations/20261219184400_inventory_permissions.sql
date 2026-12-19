-- Inventory's switch-over to permissions (Phase 5 slice 5.1, approved by Derek 2026-12-19; SPEC
-- "Phase 5, slice 5.1: roles and switches"; foundation's step 1, 20261219150000_roles_and_switches).
--
-- Now asking foundation_caller_can (the person's switch, else the shop's default for their role,
-- else the built-in default: admin and office on, tech off; so with no switches set it is the
-- same people as before and every existing test passes unchanged):
--   - receiving and counting (inventory_moves, receive and count rows)      -> 'stock'
--   - putting parts on any job, taking them back, marking them used
--     (inventory_allocate / inventory_return / inventory_use, through inventory_office_job) -> 'stock'
--   - sale prices in the views (inventory_caller_sees_prices)               -> 'see_sale_prices'
--   - cost in the views (inventory_caller_sees_cost)                        -> 'see_cost'
--
-- "Techs can see part prices" is now the shop default for see_sale_prices for techs, the same
-- value. Parts setup keeps its switch (admin only, as before): turning it on or off sets the techs'
-- default (foundation's client_role_permissions), and it shows that default, so it and
-- Settings, Permissions always agree. Every business's current setting is copied across once here.
-- (inventory_settings.techs_see_prices stays, add-only; it is written as before but no longer read.)
--
-- Unchanged on purpose (SPEC): adding, editing and archiving parts, locations, import and the
-- Parts setup switch itself stay on the office or admin check.
--
-- Refusal words for stock, in this order: module off; a kind other than receive or count from the
-- app, or a tech without the permission: "Only the office can change stock." (as before); an
-- office person switched off: "You can't change stock. Ask an admin to turn it on for you."
-- Prices and cost are never refused: someone without them gets no number at all, as before.
--
-- Version 0.3.0 (minor: the permissions).

-- ---------------------------------------------------------------------------------------------
-- 1. Stock
-- ---------------------------------------------------------------------------------------------

-- The stock question for the signed-in person; raises the plain sentence when the answer is no.
create function public.inventory_check_stock()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_caller_can('stock') then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t change stock. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only the office can change stock.' using errcode = '42501';
  end if;
end
$$;
revoke execute on function public.inventory_check_stock() from public, anon;
grant execute on function public.inventory_check_stock() to authenticated, service_role;

create or replace function public.inventory_moves_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app  boolean := current_user in ('anon', 'authenticated');
  item_unit   text;
  item_number text;
begin
  if tg_op <> 'INSERT' then
    raise exception 'Stock history can''t be changed. Put a mistake right with a new count.' using errcode = '42501';
  end if;

  if app then
    perform public.inventory_require_on();
    if new.kind not in ('receive', 'count') then
      raise exception 'Only the office can change stock.' using errcode = '42501';
    end if;
    perform public.inventory_check_stock();
    -- Who and when are the database's, never typed.
    new.by_user_id := auth.uid();
    new.at := now();
    new.needs_review := false;
    new.checkin_id := null;
  end if;

  select i.unit, i.part_number into item_unit, item_number from public.inventory_items i where i.id = new.item_id and i.client_id = new.client_id;
  if not found then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if new.location_id is not null
     and not exists (select 1 from public.inventory_locations l
                     where l.id = new.location_id and l.client_id = new.client_id) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if new.job_id is not null
     and not exists (select 1 from public.jobs j where j.id = new.job_id and j.client_id = new.client_id) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if new.location_id is null and not new.needs_review
     and not exists (select 1 from public.inventory_locations l
                     where l.client_id = new.client_id and not l.archived) then
    raise exception 'Add a stock location first.' using errcode = '23514';
  end if;

  if new.qty is null or (new.kind <> 'count' and new.qty <= 0) or (new.kind = 'count' and new.qty = 0) then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  if item_unit = 'each' and new.qty <> trunc(new.qty) then
    raise exception '% is counted in whole units.', item_number using errcode = '23514';
  end if;
  if new.kind = 'count' and btrim(coalesce(new.reason, '')) = '' then
    raise exception 'Say why the count changed.' using errcode = '23514';
  end if;
  new.reason := nullif(btrim(new.reason), '');
  return new;
end
$$;
revoke execute on function public.inventory_moves_rules() from public, anon, authenticated, service_role;

-- The start of every job-parts function (allocate, return, use): the add-on, stock, the business's
-- job (locked against a check-out) and "out means frozen". Returns the job's status.
create or replace function public.inventory_office_job(client_id uuid, job_id uuid)
returns text
language plpgsql
set search_path = ''
as $$
declare
  st text;
begin
  perform public.inventory_require_on();
  perform public.inventory_check_stock();
  select j.status into st from public.jobs j
  where j.id = inventory_office_job.job_id and j.client_id = inventory_office_job.client_id
  for share;
  if not found then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if st = 'checked_out' then
    raise exception '%', coalesce(public.jobs_out_message(inventory_office_job.job_id),
                                  'This job is out on a tablet. Recall it first.')
      using errcode = '23514';
  end if;
  return st;
end
$$;
revoke execute on function public.inventory_office_job(uuid, uuid) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Prices and cost
-- ---------------------------------------------------------------------------------------------

create or replace function public.inventory_caller_sees_cost()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_can('see_cost')
$$;

create or replace function public.inventory_caller_sees_prices()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_can('see_sale_prices')
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. "Techs can see part prices" = the techs' shop default for see_sale_prices
-- ---------------------------------------------------------------------------------------------

-- What Parts setup shows: the techs' shop default (else the built-in default, off).
create or replace function public.inventory_techs_see_prices()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select crp.is_on from public.client_role_permissions crp
     where crp.client_id = public.foundation_current_client_id()
       and crp.role = 'tech' and crp.permission = 'see_sale_prices'),
    (select fp.tech_default from public.foundation_permissions fp where fp.code = 'see_sale_prices'),
    false)
$$;

-- Every change to the switch from the app (Parts setup, or the row itself; the row rules already
-- allow only an admin of the business) sets the techs' shop default to the same value, through
-- foundation's own function (admin, own business, audited). Our side's writes (seed, fixes) are
-- not copied: they set foundation's default themselves if they need it.
create function public.inventory_settings_to_permissions()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    perform public.foundation_set_role_permission('tech', 'see_sale_prices', new.techs_see_prices);
  end if;
  return null;
end
$$;
revoke execute on function public.inventory_settings_to_permissions() from public, anon, authenticated, service_role;

create trigger inventory_settings_to_permissions
  after insert or update of techs_see_prices on public.inventory_settings
  for each row execute function public.inventory_settings_to_permissions();

-- Once: every business's current setting becomes its techs' default (a default already set in
-- Settings, Permissions is kept). The one write to foundation's table outside its functions: a
-- one-time copy that foundation's step 1 left to this switch-over (its comment on
-- see_sale_prices), run as the migration. Only switches that are on: off is the built-in default.
insert into public.client_role_permissions (client_id, role, permission, is_on)
select s.client_id, 'tech', 'see_sale_prices', s.techs_see_prices
from public.inventory_settings s
where s.techs_see_prices
on conflict on constraint client_role_permissions_pkey do nothing;

-- ---------------------------------------------------------------------------------------------
-- 4. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.3.0', updated_at = now() where module = 'inventory';
