-- inventory, Phase 3, slice (k): parts, stock by location, parts on a job, the check-in hook
-- (modules/inventory/SPEC.md, approved by Derek 2026-12-09). Database only; screens are slice (l).
--
-- Adds (add-only):
--   tables inventory_items, inventory_locations, inventory_moves
--     (client data: foundation_protect_table, audited)
--   inventory_allocate(job_id, item_id, qty, location_id) -> move id     office
--   inventory_return(job_id, item_id, qty)                                 office
--   inventory_use(job_id, lines jsonb)                                     office (job done without a tablet)
--   inventory_apply_checkin(checkin_id, job_id, lines jsonb, outcome) -> text[]   jobs_check_in only
--   inventory_packet_parts(job_id) -> jsonb                                jobs_check_out
--   inventory_setup_status()                                               the setup list
--   views inventory_item_v1, inventory_job_parts_v1
--   module row (add-on), module_versions inventory 0.1.0, setup step "Parts" (add-on, after foundation)
--
-- Stock is kept as moves, never as a number typed over. A move is never changed or deleted; a
-- mistake is put right with a new move. Every number below leaves out needs-review lines (kept
-- from a check-in that wasn't applied; they move no stock):
--   on hand at a location   = receive + return + count - allocate     (count is the signed change)
--   allocated to a job      = allocate - return - use
-- A use always comes out of an allocation: a part used beyond what was put on the job (online, or
-- on the tablet) is first allocated automatically, then used. So "use not from an allocation" is
-- always 0 and the SPEC's formula holds.
--
-- Who is who (as in foundation): "app user" = role anon or authenticated; "our side" = service_role
-- or postgres (the seed, migrations, and these security definer functions). App users (office:
-- role owner or office) add and change items and locations directly (row rules), and add only
-- receive and count moves directly; allocate, use and return moves come only from the functions.
--
-- The functions are security definer: they check the caller themselves (add-on, office, own
-- business) and filter every read on the caller's business, because postgres skips row rules.
-- They read jobs' `jobs` row (id, client_id, status) the way scheduling's functions do, locked
-- `for share` so a check-out can't slip in between the check and the move, and use
-- jobs_out_message for the "Recall it first" sentence.
--
-- Trigger order: BEFORE triggers fire in name order, so foundation's _foundation_client_id (the
-- wall) runs first, then inventory_rules.

-- ---------------------------------------------------------------------------------------------
-- 1. The module, its version and its setup step
-- ---------------------------------------------------------------------------------------------

select public.foundation_register_module('inventory', 'Inventory', false, '{}');

insert into public.module_versions (module, version) values ('inventory', '0.1.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();

-- ---------------------------------------------------------------------------------------------
-- 2. Words and small helpers
-- ---------------------------------------------------------------------------------------------

-- "4", "2.5", "0" (no trailing zeros) for the messages.
create function public.inventory_qty_words(q numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when q = trunc(q) then trunc(q)::text
              else rtrim(rtrim(q::text, '0'), '.') end
$$;

-- Is the signed-in person an active Admin (owner) or office person of their own business?
-- Filters on auth.uid(), so it answers for the caller inside a security definer function too.
create function public.inventory_caller_is_office()
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.users u
    where u.id = auth.uid() and u.role in ('owner', 'office') and u.status = 'active'
      and u.client_id = public.foundation_current_client_id()
  )
$$;

-- The rule "Only when turned on", for app users and for every function.
create function public.inventory_require_on()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_module_is_on('inventory') then
    raise exception 'Parts isn''t turned on for this business.' using errcode = '42501';
  end if;
end
$$;

revoke execute on function public.inventory_qty_words(numeric) from public, anon;
revoke execute on function public.inventory_caller_is_office() from public, anon;
revoke execute on function public.inventory_require_on() from public, anon;
grant execute on function public.inventory_qty_words(numeric) to authenticated, service_role;
grant execute on function public.inventory_caller_is_office() to authenticated, service_role;
grant execute on function public.inventory_require_on() to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. The tables
-- ---------------------------------------------------------------------------------------------

create table public.inventory_items (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  part_number   text not null,
  name          text not null,
  category      text,
  unit          text not null default 'each',
  cost_cents    integer not null default 0,
  price_cents   integer not null default 0,
  currency      text not null default 'CAD',
  barcode       text,
  reorder_level numeric not null default 0,
  archived      boolean not null default false,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  constraint inventory_items_part_number check (btrim(part_number) <> ''),
  constraint inventory_items_name check (btrim(name) <> ''),
  constraint inventory_items_unit check (unit in ('each', 'L', 'm', 'kg')),
  constraint inventory_items_cost check (cost_cents >= 0),
  constraint inventory_items_price check (price_cents >= 0),
  constraint inventory_items_currency check (currency = 'CAD'),
  constraint inventory_items_reorder_level check (reorder_level >= 0)
);
-- One part number each, per business (any case); one barcode each when set.
create unique index inventory_items_part_number_key on public.inventory_items (client_id, lower(part_number));
create unique index inventory_items_barcode_key on public.inventory_items (client_id, barcode) where barcode is not null;

create table public.inventory_locations (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients (id),
  name       text not null,
  archived   boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint inventory_locations_name check (btrim(name) <> '')
);
create unique index inventory_locations_name_key on public.inventory_locations (client_id, lower(name));

-- id: made on the tablet for uses from the tablet (the exactly-once key); else by the database.
create table public.inventory_moves (
  id           uuid primary key default gen_random_uuid(),
  client_id    uuid not null references public.clients (id),
  item_id      uuid not null references public.inventory_items (id),
  kind         text not null,
  qty          numeric not null,
  location_id  uuid references public.inventory_locations (id),
  job_id       uuid references public.jobs (id),
  checkin_id   uuid references public.job_checkins (id),
  price_cents  integer,
  reason       text,
  needs_review boolean not null default false,
  by_user_id   uuid references public.users (id),
  at           timestamptz not null default now(),
  constraint inventory_moves_kind check (kind in ('receive', 'count', 'allocate', 'use', 'return')),
  -- A count is the signed change; every other kind is more than 0.
  constraint inventory_moves_qty check (qty > 0 or (kind = 'count' and qty <> 0)),
  constraint inventory_moves_job check ((kind in ('allocate', 'use', 'return')) = (job_id is not null)),
  constraint inventory_moves_location check (location_id is not null or needs_review),
  constraint inventory_moves_review check (not needs_review or kind = 'use'),
  constraint inventory_moves_price check (price_cents is null or price_cents >= 0),
  constraint inventory_moves_use_price check (kind <> 'use' or price_cents is not null),
  constraint inventory_moves_count_reason check (kind <> 'count' or btrim(coalesce(reason, '')) <> '')
);
create index inventory_moves_client_idx on public.inventory_moves (client_id);
create index inventory_moves_item_location_idx on public.inventory_moves (item_id, location_id);
create index inventory_moves_location_idx on public.inventory_moves (location_id);
create index inventory_moves_job_idx on public.inventory_moves (job_id);
create index inventory_moves_checkin_idx on public.inventory_moves (checkin_id);
create index inventory_moves_user_idx on public.inventory_moves (by_user_id);

select public.foundation_protect_table('public.inventory_items');
select public.foundation_protect_table('public.inventory_locations');
select public.foundation_protect_table('public.inventory_moves');

-- ---------------------------------------------------------------------------------------------
-- 4. Row rules
-- ---------------------------------------------------------------------------------------------

-- Items: app users need the add-on and the office; never deleted once they have history;
-- one part number (and barcode) each, for everyone.
create function public.inventory_items_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app   boolean := current_user in ('anon', 'authenticated');
  other text;
begin
  if app then
    perform public.inventory_require_on();
    if not public.inventory_caller_is_office() then
      raise exception 'Only the office can change stock.' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    if exists (select 1 from public.inventory_moves m where m.item_id = old.id) then
      raise exception '% has history. Archive it instead.', old.part_number using errcode = '23514';
    end if;
    return old;
  end if;

  new.part_number := btrim(new.part_number);
  new.name := btrim(new.name);
  new.category := nullif(btrim(new.category), '');
  new.barcode := nullif(btrim(new.barcode), '');
  if exists (select 1 from public.inventory_items i
             where i.client_id = new.client_id and lower(i.part_number) = lower(new.part_number)
               and i.id <> new.id) then
    raise exception 'Part number % is already used.', new.part_number using errcode = '23505';
  end if;
  if new.barcode is not null then
    select i.part_number into other from public.inventory_items i
    where i.client_id = new.client_id and i.barcode = new.barcode and i.id <> new.id;
    if found then
      raise exception 'Barcode % is already used.', new.barcode using errcode = '23505';
    end if;
  end if;
  if tg_op = 'UPDATE' then
    new.updated_at := now();
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_items_rules() from public, anon, authenticated, service_role;

create function public.inventory_locations_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    perform public.inventory_require_on();
    if not public.inventory_caller_is_office() then
      raise exception 'Only the office can change stock.' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    if exists (select 1 from public.inventory_moves m where m.location_id = old.id) then
      raise exception '% has history. Archive it instead.', old.name using errcode = '23514';
    end if;
    return old;
  end if;
  new.name := btrim(new.name);
  if tg_op = 'UPDATE' then
    new.updated_at := now();
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_locations_rules() from public, anon, authenticated, service_role;

-- Moves: never changed or deleted (by anyone). On insert: app users need the add-on and the
-- office, and add only receive and count; for everyone, the item, location and job are this
-- business's, and the quantity fits the part's unit.
create function public.inventory_moves_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app  boolean := current_user in ('anon', 'authenticated');
  item public.inventory_items;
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

  select * into item from public.inventory_items i where i.id = new.item_id and i.client_id = new.client_id;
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
  if item.unit = 'each' and new.qty <> trunc(new.qty) then
    raise exception '% is counted in whole units.', item.part_number using errcode = '23514';
  end if;
  if new.kind = 'count' and btrim(coalesce(new.reason, '')) = '' then
    raise exception 'Say why the count changed.' using errcode = '23514';
  end if;
  new.reason := nullif(btrim(new.reason), '');
  return new;
end
$$;
revoke execute on function public.inventory_moves_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules before insert or update or delete on public.inventory_items
  for each row execute function public.inventory_items_rules();
create trigger inventory_rules before insert or update or delete on public.inventory_locations
  for each row execute function public.inventory_locations_rules();
create trigger inventory_rules before insert or update or delete on public.inventory_moves
  for each row execute function public.inventory_moves_rules();

create trigger foundation_audit after insert or update or delete on public.inventory_items
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.inventory_locations
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.inventory_moves
  for each row execute function public.foundation_audit();

-- ---------------------------------------------------------------------------------------------
-- 5. Stock arithmetic (private: called by the functions below, which have already checked
--    the business; every read also filters on client_id)
-- ---------------------------------------------------------------------------------------------

-- On hand of a part at a location.
create function public.inventory_on_hand(client_id uuid, item_id uuid, location_id uuid)
returns numeric
language sql
stable
set search_path = ''
as $$
  select coalesce(sum(case m.kind when 'allocate' then -m.qty when 'use' then 0 else m.qty end), 0)
  from public.inventory_moves m
  where m.client_id = inventory_on_hand.client_id and m.item_id = inventory_on_hand.item_id
    and m.location_id = inventory_on_hand.location_id and not m.needs_review
$$;

-- Still allocated to a job: one row per location with more than 0, the most first.
create function public.inventory_job_allocation(client_id uuid, job_id uuid, item_id uuid)
returns table (location_id uuid, qty numeric)
language sql
stable
set search_path = ''
as $$
  select m.location_id,
         sum(case m.kind when 'allocate' then m.qty else -m.qty end) as qty
  from public.inventory_moves m
  where m.client_id = inventory_job_allocation.client_id and m.job_id = inventory_job_allocation.job_id
    and m.item_id = inventory_job_allocation.item_id and not m.needs_review
    and m.kind in ('allocate', 'use', 'return')
  group by m.location_id
  having sum(case m.kind when 'allocate' then m.qty else -m.qty end) > 0
  order by 2 desc, m.location_id
$$;

-- The job's location for a part: where that part was last put on the job, else where any part
-- was, else the business's first active location by name; null if it has none.
create function public.inventory_job_location(client_id uuid, job_id uuid, item_id uuid)
returns uuid
language sql
stable
set search_path = ''
as $$
  select coalesce(
    (select m.location_id from public.inventory_moves m
     where m.client_id = inventory_job_location.client_id and m.job_id = inventory_job_location.job_id
       and m.item_id = inventory_job_location.item_id and m.kind = 'allocate' and not m.needs_review
     order by m.at desc, m.id limit 1),
    (select m.location_id from public.inventory_moves m
     where m.client_id = inventory_job_location.client_id and m.job_id = inventory_job_location.job_id
       and m.kind = 'allocate' and not m.needs_review
     order by m.at desc, m.id limit 1),
    (select l.id from public.inventory_locations l
     where l.client_id = inventory_job_location.client_id and not l.archived
     order by lower(l.name), l.id limit 1))
$$;

revoke execute on function public.inventory_on_hand(uuid, uuid, uuid) from public, anon, authenticated, service_role;
revoke execute on function public.inventory_job_allocation(uuid, uuid, uuid) from public, anon, authenticated, service_role;
revoke execute on function public.inventory_job_location(uuid, uuid, uuid) from public, anon, authenticated, service_role;

-- A part of this business (any, archived too), or "That part isn't in this business.".
create function public.inventory_own_item(client_id uuid, item_id uuid)
returns public.inventory_items
language plpgsql
stable
set search_path = ''
as $$
declare
  i public.inventory_items;
begin
  select * into i from public.inventory_items x
  where x.id = inventory_own_item.item_id and x.client_id = inventory_own_item.client_id;
  if not found then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  return i;
end
$$;

-- The quantity rules ("Enter more than 0." / "SK-220 is counted in whole units.").
create function public.inventory_check_qty(i public.inventory_items, qty numeric)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if qty is null or qty <= 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  if i.unit = 'each' and qty <> trunc(qty) then
    raise exception '% is counted in whole units.', i.part_number using errcode = '23514';
  end if;
end
$$;

-- The start of every office function: the add-on, the office, the business's job (locked
-- against a check-out) and "out means frozen". Returns the job's status.
create function public.inventory_office_job(client_id uuid, job_id uuid)
returns text
language plpgsql
set search_path = ''
as $$
declare
  st text;
begin
  perform public.inventory_require_on();
  if not public.inventory_caller_is_office() then
    raise exception 'Only the office can change stock.' using errcode = '42501';
  end if;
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

-- "Only 2 of SK-220 are in Shop." unless that much is on hand there.
create function public.inventory_check_on_hand(client_id uuid, i public.inventory_items, location_id uuid, qty numeric)
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  have numeric := public.inventory_on_hand(inventory_check_on_hand.client_id, i.id, inventory_check_on_hand.location_id);
  loc  text;
begin
  if have < qty then
    select l.name into loc from public.inventory_locations l where l.id = inventory_check_on_hand.location_id;
    raise exception 'Only % of % % in %.', public.inventory_qty_words(greatest(have, 0)), i.part_number,
      case when greatest(have, 0) = 1 then 'is' else 'are' end, loc using errcode = '23514';
  end if;
end
$$;

-- A location of this business, or the job's location when none is named; "Add a stock location
-- first." when the business has none.
create function public.inventory_pick_location(client_id uuid, job_id uuid, item_id uuid, location_id uuid)
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  loc uuid := inventory_pick_location.location_id;
begin
  if loc is null then
    loc := public.inventory_job_location(inventory_pick_location.client_id, inventory_pick_location.job_id,
                                         inventory_pick_location.item_id);
    if loc is null then
      raise exception 'Add a stock location first.' using errcode = '23514';
    end if;
  elsif not exists (select 1 from public.inventory_locations l
                    where l.id = loc and l.client_id = inventory_pick_location.client_id) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  return loc;
end
$$;

revoke execute on function public.inventory_own_item(uuid, uuid) from public, anon, authenticated, service_role;
revoke execute on function public.inventory_check_qty(public.inventory_items, numeric) from public, anon, authenticated, service_role;
revoke execute on function public.inventory_office_job(uuid, uuid) from public, anon, authenticated, service_role;
revoke execute on function public.inventory_check_on_hand(uuid, public.inventory_items, uuid, numeric) from public, anon, authenticated, service_role;
revoke execute on function public.inventory_pick_location(uuid, uuid, uuid, uuid) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. The office's functions
-- ---------------------------------------------------------------------------------------------

-- Puts parts on a job from a location (the job's location when none is named). Refused, in
-- this order: add-on off; not the office; another business's job; the job out on a tablet; the
-- job done or cancelled; another business's part or location; a bad quantity; not that many on
-- hand there. The part is locked, so two allocations at once can't both take the last one.
create function public.inventory_allocate(job_id uuid, item_id uuid, qty numeric, location_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  st  text;
  i   public.inventory_items;
  loc uuid;
  new_id uuid;
begin
  st := public.inventory_office_job(me, inventory_allocate.job_id);
  if st = 'done' then
    raise exception 'This job is done. Parts can''t be added now.' using errcode = '23514';
  end if;
  if st = 'cancelled' then
    raise exception 'This job is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
  i := public.inventory_own_item(me, inventory_allocate.item_id);
  perform 1 from public.inventory_items x where x.id = i.id for update;
  loc := public.inventory_pick_location(me, inventory_allocate.job_id, i.id, inventory_allocate.location_id);
  perform public.inventory_check_qty(i, inventory_allocate.qty);
  perform public.inventory_check_on_hand(me, i, loc, inventory_allocate.qty);
  insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, by_user_id)
  values (me, i.id, 'allocate', inventory_allocate.qty, loc, inventory_allocate.job_id, auth.uid())
  returning inventory_moves.id into new_id;
  return new_id;
end
$$;

-- Puts allocated parts back on the shelf, from the location holding the most first.
create function public.inventory_return(job_id uuid, item_id uuid, qty numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_current_client_id();
  i    public.inventory_items;
  have numeric;
  remaining numeric := inventory_return.qty;
  a    record;
  take numeric;
begin
  perform public.inventory_office_job(me, inventory_return.job_id);
  i := public.inventory_own_item(me, inventory_return.item_id);
  perform 1 from public.inventory_items x where x.id = i.id for update;
  perform public.inventory_check_qty(i, inventory_return.qty);
  select coalesce(sum(x.qty), 0) into have from public.inventory_job_allocation(me, inventory_return.job_id, i.id) x;
  if have < inventory_return.qty then
    raise exception 'Only % of % % on this job.', public.inventory_qty_words(have), i.part_number,
      case when have = 1 then 'is' else 'are' end using errcode = '23514';
  end if;
  for a in select * from public.inventory_job_allocation(me, inventory_return.job_id, i.id) loop
    exit when remaining <= 0;
    take := least(remaining, a.qty);
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, by_user_id)
    values (me, i.id, 'return', take, a.location_id, inventory_return.job_id, auth.uid());
    remaining := remaining - take;
  end loop;
end
$$;

-- Parts used on a job done online (no tablet). lines: [{item_id, qty, location_id (optional)}].
-- Each line comes from the job's allocation first, then from the location (named, or the job's),
-- which must have enough on hand: only the tablet may take stock below zero. All or nothing.
-- The sell price of the day is saved with each use.
create function public.inventory_use(job_id uuid, lines jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_current_client_id();
  line jsonb;
  i    public.inventory_items;
  q    numeric;
  remaining numeric;
  take numeric;
  a    record;
  loc  uuid;
begin
  perform public.inventory_office_job(me, inventory_use.job_id);
  if jsonb_typeof(inventory_use.lines) is distinct from 'array' or jsonb_array_length(inventory_use.lines) = 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  for line in select * from jsonb_array_elements(inventory_use.lines) loop
    i := public.inventory_own_item(me, nullif(line->>'item_id', '')::uuid);
    perform 1 from public.inventory_items x where x.id = i.id for update;
    q := (line->>'qty')::numeric;
    perform public.inventory_check_qty(i, q);
    remaining := q;
    for a in select * from public.inventory_job_allocation(me, inventory_use.job_id, i.id) loop
      exit when remaining <= 0;
      take := least(remaining, a.qty);
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, price_cents, by_user_id)
      values (me, i.id, 'use', take, a.location_id, inventory_use.job_id, i.price_cents, auth.uid());
      remaining := remaining - take;
    end loop;
    if remaining > 0 then
      loc := public.inventory_pick_location(me, inventory_use.job_id, i.id, nullif(line->>'location_id', '')::uuid);
      perform public.inventory_check_on_hand(me, i, loc, remaining);
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, by_user_id)
      values (me, i.id, 'allocate', remaining, loc, inventory_use.job_id, auth.uid());
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, price_cents, by_user_id)
      values (me, i.id, 'use', remaining, loc, inventory_use.job_id, i.price_cents, auth.uid());
    end if;
  end loop;
end
$$;

revoke execute on function public.inventory_allocate(uuid, uuid, numeric, uuid) from public, anon, service_role;
revoke execute on function public.inventory_return(uuid, uuid, numeric) from public, anon, service_role;
revoke execute on function public.inventory_use(uuid, jsonb) from public, anon, service_role;
grant execute on function public.inventory_allocate(uuid, uuid, numeric, uuid) to authenticated;
grant execute on function public.inventory_return(uuid, uuid, numeric) to authenticated;
grant execute on function public.inventory_use(uuid, jsonb) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 7. The tablet: the packet's parts, and the check-in hook (jobs calls both)
-- ---------------------------------------------------------------------------------------------

-- The packet's `parts` (agreed with jobs by mail, 2026-12-09, jobs' shape plus category and
-- barcode on the list, for the tablet's search):
--   { allocated: [{item_id, part_number, name, unit, qty}], list: [{item_id, part_number, name,
--     unit, category, barcode}] }   By part number; [] when empty. No costs, no prices.
-- Only jobs_check_out (security definer) calls it; app roles can't.
create function public.inventory_packet_parts(job_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  perform public.inventory_require_on();
  if not exists (select 1 from public.jobs j where j.id = inventory_packet_parts.job_id and j.client_id = me) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'allocated', coalesce((
      select jsonb_agg(jsonb_build_object('item_id', a.item_id, 'part_number', i.part_number, 'name', i.name,
                                          'unit', i.unit, 'qty', a.qty) order by i.part_number)
      from (select m.item_id, sum(case m.kind when 'allocate' then m.qty else -m.qty end) as qty
            from public.inventory_moves m
            where m.client_id = me and m.job_id = inventory_packet_parts.job_id and not m.needs_review
            group by m.item_id) a
      join public.inventory_items i on i.id = a.item_id
      where a.qty > 0), '[]'::jsonb),
    'list', coalesce((
      select jsonb_agg(jsonb_build_object('item_id', i.id, 'part_number', i.part_number, 'name', i.name,
                                          'unit', i.unit, 'category', i.category, 'barcode', i.barcode)
                       order by i.part_number)
      from public.inventory_items i
      where i.client_id = me and not i.archived), '[]'::jsonb));
end
$$;
revoke execute on function public.inventory_packet_parts(uuid) from public, anon, authenticated, service_role;

-- Called only by jobs_check_in, inside its one transaction, after it has saved the check-in row
-- (agreed with jobs by mail, 2026-12-09). lines: the check-in's parts_used, [{id, item_id, qty}],
-- ids made on the tablet. outcome: jobs' decision, 'applied' or 'needs_review'.
-- Checks every line before saving any, then either saves them all or raises:
--   42501 "Parts isn't turned on for this business." (lines sent with the add-on off) or
--   42501 "That part isn't in this business." (a part, job or line id of another business, or a
--   part that doesn't exist). jobs catches 42501 in a savepoint, keeps the lines on its own
--   check-in row and saves the check-in as needs review ("A part on this check-in isn't in this
--   business."): never lost.
--   Anything else (22023 no id; 23514 "Enter more than 0.", "SK-220 is counted in whole units.",
--   "Add a stock location first.") refuses the whole check-in: the work stays on the tablet.
-- Exactly once: a line id already saved changes nothing.
--   needs review: every line is kept as a needs-review use; no stock moves.
--   applied: each line is used from the allocation (the location holding the most), and anything
--   beyond it is allocated first from the job's location, even past zero (never refused, Q3; the
--   part then shows "Count this part"); then whatever is still allocated goes back on the shelf (Q2).
create function public.inventory_apply_checkin(checkin_id uuid, job_id uuid, lines jsonb, outcome text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  stranger constant text := 'That part isn''t in this business.';
  ls       jsonb := coalesce(inventory_apply_checkin.lines, '[]'::jsonb);
  line     jsonb;
  i        public.inventory_items;
  q        numeric;
  lid      uuid;
  loc      uuid;
  a        record;
  have     numeric;
  apply    boolean;
  saved    public.inventory_moves;
begin
  if jsonb_typeof(ls) <> 'array' then
    raise exception 'This check-in has no id. Update the app and try again.' using errcode = '22023';
  end if;
  if inventory_apply_checkin.outcome is null or inventory_apply_checkin.outcome not in ('applied', 'needs_review') then
    raise exception 'inventory_apply_checkin: outcome must be applied or needs_review.' using errcode = '22023';
  end if;

  -- The add-on: no lines and off is nothing to do; lines and off are refused.
  if me is null or not public.foundation_module_is_on('inventory') then
    if jsonb_array_length(ls) = 0 then
      return;
    end if;
    raise exception 'Parts isn''t turned on for this business.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.jobs j where j.id = inventory_apply_checkin.job_id and j.client_id = me) then
    raise exception '%', stranger using errcode = '42501';
  end if;

  -- Every line checked before any is saved.
  for line in select * from jsonb_array_elements(ls) loop
    if nullif(line->>'id', '') is null or nullif(line->>'item_id', '') is null then
      raise exception 'This check-in has no id. Update the app and try again.' using errcode = '22023';
    end if;
    lid := (line->>'id')::uuid;
    select * into saved from public.inventory_moves m where m.id = lid;
    if found and saved.client_id is distinct from me then
      raise exception '%', stranger using errcode = '42501';
    end if;
    select * into i from public.inventory_items x where x.id = (line->>'item_id')::uuid and x.client_id = me;
    if not found then
      raise exception '%', stranger using errcode = '42501';
    end if;
    q := nullif(line->>'qty', '')::numeric;
    if q is null or q <= 0 then
      raise exception 'Enter more than 0.' using errcode = '23514';
    end if;
    if i.unit = 'each' and q <> trunc(q) then
      raise exception '% is counted in whole units.', i.part_number using errcode = '23514';
    end if;
    if public.inventory_job_location(me, inventory_apply_checkin.job_id, i.id) is null then
      raise exception 'Add a stock location first.' using errcode = '23514';
    end if;
  end loop;
  apply := inventory_apply_checkin.outcome = 'applied';

  for line in select * from jsonb_array_elements(ls) loop
    lid := (line->>'id')::uuid;
    if exists (select 1 from public.inventory_moves m where m.id = lid) then
      continue;  -- exactly once
    end if;
    select * into i from public.inventory_items x where x.id = (line->>'item_id')::uuid and x.client_id = me;
    perform 1 from public.inventory_items x where x.id = i.id for update;
    q := (line->>'qty')::numeric;

    if not apply then
      insert into public.inventory_moves (id, client_id, item_id, kind, qty, location_id, job_id, checkin_id,
                                          price_cents, needs_review, by_user_id)
      values (lid, me, i.id, 'use', q, public.inventory_job_location(me, inventory_apply_checkin.job_id, i.id),
              inventory_apply_checkin.job_id, inventory_apply_checkin.checkin_id, i.price_cents, true, auth.uid());
      continue;
    end if;

    select x.location_id, x.qty into a
    from public.inventory_job_allocation(me, inventory_apply_checkin.job_id, i.id) x limit 1;
    if a.location_id is null then
      loc := public.inventory_job_location(me, inventory_apply_checkin.job_id, i.id);
      have := 0;
    else
      loc := a.location_id;
      have := a.qty;
    end if;
    if q > have then
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, checkin_id, reason, by_user_id)
      values (me, i.id, 'allocate', q - have, loc, inventory_apply_checkin.job_id, inventory_apply_checkin.checkin_id,
              'From check-in', auth.uid());
    end if;
    insert into public.inventory_moves (id, client_id, item_id, kind, qty, location_id, job_id, checkin_id,
                                        price_cents, by_user_id)
    values (lid, me, i.id, 'use', q, loc, inventory_apply_checkin.job_id, inventory_apply_checkin.checkin_id,
            i.price_cents, auth.uid());
  end loop;

  -- Q2: what wasn't used goes back on the shelf.
  if apply then
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, checkin_id, by_user_id)
    select me, r.item_id, 'return', r.qty, r.location_id, inventory_apply_checkin.job_id,
           inventory_apply_checkin.checkin_id, auth.uid()
    from (select m.item_id, m.location_id, sum(case m.kind when 'allocate' then m.qty else -m.qty end) as qty
          from public.inventory_moves m
          where m.client_id = me and m.job_id = inventory_apply_checkin.job_id and not m.needs_review
          group by m.item_id, m.location_id) r
    where r.qty > 0
    order by r.item_id, r.location_id;
  end if;

end
$$;
-- jobs_check_in (security definer, owner postgres) calls it; app users never can.
revoke execute on function public.inventory_apply_checkin(uuid, uuid, jsonb, text) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 8. Setup (docs/CONTRACTS.md Â§9)
-- ---------------------------------------------------------------------------------------------

-- Done when the add-on is on and the business has an active location. One row, or none when
-- nobody (or nobody with a business) is signed in. Reads through the row rules.
create function public.inventory_setup_status()
returns table (done boolean, missing text[])
language sql
stable
set search_path = ''
as $$
  select case when not public.foundation_module_is_on('inventory') then false
              else exists (select 1 from public.inventory_locations l where not l.archived) end,
         case when not public.foundation_module_is_on('inventory') then array['Parts isn''t turned on for this business.']
              when not exists (select 1 from public.inventory_locations l where not l.archived)
                then array['Add a stock location first.']
              else '{}'::text[] end
  where public.foundation_current_client_id() is not null
$$;
revoke execute on function public.inventory_setup_status() from public, anon;
grant execute on function public.inventory_setup_status() to authenticated, service_role;

select public.foundation_register_setup_step('inventory', 'Parts', true, array['foundation'],
                                             '/m/inventory/setup', true);

-- ---------------------------------------------------------------------------------------------
-- 9. The views (docs/DEPENDENCIES.md); own business through the row rules
-- ---------------------------------------------------------------------------------------------

-- One row per part per location it has moves at, plus one row (location null, 0 on hand) for a
-- part with none. low: on hand at or below the reorder level. warning: the Q3 flag.
create view public.inventory_item_v1 with (security_invoker = true) as
  with stock as (
    select m.item_id, m.location_id,
           sum(case m.kind when 'allocate' then -m.qty when 'use' then 0 else m.qty end) as on_hand,
           sum(case m.kind when 'allocate' then m.qty when 'use' then -m.qty when 'return' then -m.qty else 0 end)
             as allocated
    from public.inventory_moves m
    where not m.needs_review and m.location_id is not null
    group by m.item_id, m.location_id
  )
  select i.id, i.part_number, i.name, i.category, i.unit, i.cost_cents, i.price_cents, i.currency,
         i.barcode, i.reorder_level, i.archived, s.location_id, l.name as location_name,
         coalesce(s.on_hand, 0) as on_hand, coalesce(s.allocated, 0) as allocated,
         coalesce(s.on_hand, 0) <= i.reorder_level as low,
         case when s.on_hand < 0 then 'Count this part: stock went below zero.' end as warning
  from public.inventory_items i
  left join stock s on s.item_id = i.id
  left join public.inventory_locations l on l.id = s.location_id;

-- One row per move on a job: allocate, use (with the price that day), return. needs_review: a
-- line kept from a check-in that wasn't applied (no stock moved; not to be invoiced). Columns
-- agreed with money (2026-12-09); new columns only at the end.
create view public.inventory_job_parts_v1 with (security_invoker = true) as
  select m.job_id, m.id as move_id, m.kind, m.item_id, i.part_number, i.name, i.unit, m.qty,
         case when m.kind = 'use' then m.price_cents end as price_cents, i.currency,
         m.location_id, l.name as location_name, m.checkin_id, m.needs_review, m.at
  from public.inventory_moves m
  join public.inventory_items i on i.id = m.item_id
  left join public.inventory_locations l on l.id = m.location_id
  where m.job_id is not null;

revoke all on public.inventory_item_v1, public.inventory_job_parts_v1 from public, anon, authenticated, service_role;
grant select on public.inventory_item_v1, public.inventory_job_parts_v1 to authenticated, service_role;
