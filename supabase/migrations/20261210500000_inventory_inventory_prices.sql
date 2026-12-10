-- inventory: part prices and techs (modules/inventory/SPEC.md "Part prices and techs", Derek
-- 2026-12-10). A switch per business, "Techs can see part prices", off by default; only an admin
-- changes it. Off: a tech gets no sale price and no cost from any table, view or function. On: a
-- tech gets sale prices. Cost never reaches a tech. Office and admin always get both.
--
-- Adds (add-only):
--   table inventory_settings (one row per business; client data, row rules, audited). No row = off.
--   inventory_techs_see_prices() -> boolean          the business's switch (everyone in it may ask)
--   inventory_caller_sees_prices() / inventory_caller_sees_cost() -> boolean   for the caller
--   inventory_set_techs_see_prices(see boolean) -> boolean   admin only ("Only an admin can change this.")
--   view inventory_move_v1 (one part's history, price hidden like the others)
--   column rights on inventory_items and inventory_moves: no app user selects cost_cents or price_cents
-- Changes (same columns, same order):
--   inventory_item_v1, inventory_job_parts_v1 now run as their owner, filter on the caller's
--   business themselves, and give cost_cents / price_cents only to a caller allowed to see them
--   (null otherwise). App users get the numbers only through these views.
--
-- How a tech is kept from the numbers, in the database:
--   tables  inventory_items and inventory_moves: the rows stay readable, the price and cost columns
--           don't (permission denied); inventory_locations has no prices.
--   views   the three views above give null for what the caller may not see.
--   functions  inventory_packet_parts has no prices (unchanged); inventory_import returns none;
--           inventory_apply_checkin still saves the day's price from the database (as before).
-- Not here: foundation's audit_log keeps each item's old and new values, prices included; foundation
-- closes it to techs (foundation 829533a, asked by mail 2026-12-10).

-- ---------------------------------------------------------------------------------------------
-- 1. The switch
-- ---------------------------------------------------------------------------------------------

create table public.inventory_settings (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients (id),
  techs_see_prices boolean not null default false,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create unique index inventory_settings_client_key on public.inventory_settings (client_id);

select public.foundation_protect_table('public.inventory_settings');

-- Is the signed-in person an active Admin (owner) of their own business?
create function public.inventory_caller_is_admin()
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.users u
    where u.id = auth.uid() and u.role = 'owner' and u.status = 'active'
      and u.client_id = public.foundation_current_client_id()
  )
$$;
revoke execute on function public.inventory_caller_is_admin() from public, anon;
grant execute on function public.inventory_caller_is_admin() to authenticated, service_role;

-- App users: only an admin adds or changes the row, nobody deletes it.
create function public.inventory_settings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    if not public.inventory_caller_is_admin() or tg_op = 'DELETE' then
      raise exception 'Only an admin can change this.' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if tg_op = 'UPDATE' then
    new.updated_at := now();
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_settings_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules before insert or update or delete on public.inventory_settings
  for each row execute function public.inventory_settings_rules();
create trigger foundation_audit after insert or update or delete on public.inventory_settings
  for each row execute function public.foundation_audit();

-- anon may look (the row rules give it nothing), never write.
revoke all on public.inventory_settings from anon;
grant select on public.inventory_settings to anon;
grant select, insert, update on public.inventory_settings to authenticated;

-- The business's switch; false with no row (or nobody signed in).
create function public.inventory_techs_see_prices()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.techs_see_prices from public.inventory_settings s
                   where s.client_id = public.foundation_current_client_id()), false)
$$;

-- Cost: the office (owner or office) only, switch or not.
create function public.inventory_caller_sees_cost()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.inventory_caller_is_office()
$$;

-- Sale price: the office, or an active tech of the business when the switch is on.
create function public.inventory_caller_sees_prices()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.inventory_caller_is_office()
      or (public.inventory_techs_see_prices() and exists (
            select 1 from public.users u
            where u.id = auth.uid() and u.role = 'tech' and u.status = 'active'
              and u.client_id = public.foundation_current_client_id()))
$$;

revoke execute on function public.inventory_techs_see_prices() from public, anon;
revoke execute on function public.inventory_caller_sees_cost() from public, anon;
revoke execute on function public.inventory_caller_sees_prices() from public, anon;
grant execute on function public.inventory_techs_see_prices() to authenticated, service_role;
grant execute on function public.inventory_caller_sees_cost() to authenticated, service_role;
grant execute on function public.inventory_caller_sees_prices() to authenticated, service_role;

-- The setup screen's switch. Runs as the caller: the row rules (admin only, own business) apply.
create function public.inventory_set_techs_see_prices(see boolean)
returns boolean
language plpgsql
set search_path = ''
as $$
declare
  now_on boolean;
begin
  perform public.inventory_require_on();
  if see is null then
    raise exception 'Choose on or off.' using errcode = '22023';
  end if;
  insert into public.inventory_settings (techs_see_prices) values (see)
  on conflict (client_id) do update set techs_see_prices = excluded.techs_see_prices
  returning techs_see_prices into now_on;
  return now_on;
end
$$;
revoke execute on function public.inventory_set_techs_see_prices(boolean) from public, anon;
grant execute on function public.inventory_set_techs_see_prices(boolean) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. The tables: no app user reads a price or cost column directly
-- ---------------------------------------------------------------------------------------------

-- Column rights, not row rules: everyone in the business still reads the rows (names, numbers,
-- stock moves), so updates and deletes still meet the row rules ("Only the office can change
-- stock.") and another business's rows still just aren't there. But select of cost_cents or
-- price_cents straight from the table is refused for every app user, office included: the
-- numbers come only from the views below, which give them by role. Writing is unchanged.
-- A column added to these tables later must be granted here too, or app users can't read it.
revoke select on public.inventory_items, public.inventory_moves from anon, authenticated;
grant select (id, client_id, part_number, name, category, unit, currency, barcode, reorder_level, archived,
              created_at, updated_at)
  on public.inventory_items to anon, authenticated;
grant select (id, client_id, item_id, kind, qty, location_id, job_id, checkin_id, reason, needs_review,
              by_user_id, at)
  on public.inventory_moves to anon, authenticated;

-- The moves rule runs as the caller and read the whole part row (select *), which now needs the
-- closed columns. Same rule, reading only the unit and part number it uses.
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
    if not public.inventory_caller_is_office() or new.kind not in ('receive', 'count') then
      raise exception 'Only the office can change stock.' using errcode = '42501';
    end if;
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

-- Run as their owner (the price and cost columns above are closed to app users), so each filters on the caller's
-- business itself. Same columns, same order, as agreed (docs/DEPENDENCIES.md). Our side (not
-- anon or authenticated: postgres, service_role, jobs' check-in run) sees every row and number,
-- as it does on the tables.
alter view public.inventory_item_v1 set (security_invoker = false);
create or replace view public.inventory_item_v1 with (security_invoker = false) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_cost() as cost, public.inventory_caller_sees_prices() as price
  ), stock as (
    select m.item_id, m.location_id,
           sum(case m.kind when 'allocate' then -m.qty when 'use' then 0 else m.qty end) as on_hand,
           sum(case m.kind when 'allocate' then m.qty when 'use' then -m.qty when 'return' then -m.qty else 0 end)
             as allocated
    from public.inventory_moves m, me
    where (me.ours or m.client_id = me.client_id) and not m.needs_review and m.location_id is not null
    group by m.item_id, m.location_id
  )
  select i.id, i.part_number, i.name, i.category, i.unit,
         case when me.ours or me.cost then i.cost_cents end as cost_cents,
         case when me.ours or me.price then i.price_cents end as price_cents,
         i.currency, i.barcode, i.reorder_level, i.archived, s.location_id, l.name as location_name,
         coalesce(s.on_hand, 0) as on_hand, coalesce(s.allocated, 0) as allocated,
         coalesce(s.on_hand, 0) <= i.reorder_level as low,
         case when s.on_hand < 0 then 'Count this part: stock went below zero.' end as warning
  from public.inventory_items i
  cross join me
  left join stock s on s.item_id = i.id
  left join public.inventory_locations l on l.id = s.location_id
  where me.ours or i.client_id = me.client_id;

alter view public.inventory_job_parts_v1 set (security_invoker = false);
create or replace view public.inventory_job_parts_v1 with (security_invoker = false) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_prices() as price
  )
  select m.job_id, m.id as move_id, m.kind, m.item_id, i.part_number, i.name, i.unit, m.qty,
         case when m.kind = 'use' and (me.ours or me.price) then m.price_cents end as price_cents,
         i.currency, m.location_id, l.name as location_name, m.checkin_id, m.needs_review, m.at
  from public.inventory_moves m
  join public.inventory_items i on i.id = m.item_id
  cross join me
  left join public.inventory_locations l on l.id = m.location_id
  where m.job_id is not null and (me.ours or m.client_id = me.client_id);

-- One part's history (the Part page), for everyone in the business; price as above.
create view public.inventory_move_v1 with (security_invoker = false) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_prices() as price
  )
  select m.id, m.item_id, m.kind, m.qty, m.location_id, m.job_id,
         case when me.ours or me.price then m.price_cents end as price_cents,
         m.reason, m.needs_review, m.by_user_id, m.at
  from public.inventory_moves m
  cross join me
  where me.ours or m.client_id = me.client_id;

revoke all on public.inventory_item_v1, public.inventory_job_parts_v1, public.inventory_move_v1
  from public, anon, authenticated, service_role;
grant select on public.inventory_item_v1, public.inventory_job_parts_v1, public.inventory_move_v1
  to authenticated, service_role;
