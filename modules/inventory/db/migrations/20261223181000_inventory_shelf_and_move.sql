-- Slice 5.8: parts past the shelf, and Move stock (Derek approved 2026-12-23,
-- oversight/SPEC_DRAFT_5_8_shelf_and_move_stock.md).
--
--   1. No more "not enough on the shelf" refusals. Allocating (job or work order) and online use
--      past what a location holds are saved; the location may go below zero and the part is
--      flagged "Count this part" there. inventory_check_on_hand no longer refuses (all four
--      callers go through it). Returning more than is held and using more than a work order holds
--      stay refused, with today's words (those checks are elsewhere and unchanged).
--   2. The flag: inventory_item_v1.warning ("Count this part: stock went below zero.", today's
--      words) now shows for every location of a part that went below zero at any point since that
--      part's last count there. Only a count there clears it. Worked out from the move history.
--   3. Move stock: inventory_moves gains the kinds move_out and move_in and transfer_id (the same
--      on both rows of one move). inventory_move_stock(item, from, to, qty, note) writes both rows
--      or neither; a check at commit refuses a half move from anyone, our side included.
--   4. inventory_shelf_words(item, location): "Saved. Count this part: Shop now shows -2 of
--      SK-220." when that location is below zero, else null. The screens call it after saving;
--      Move stock returns it.
--   5. inventory_move_v1 gains transfer_id (at the end). inventory_moves gains entry_no, the order the
--      moves were saved in (the running on hand needs it: moves saved together share one `at`).
--      Version 0.6.0.
--
-- The arithmetic: on hand at a location = receive + return + count change + move_in - allocate
-- - move_out (use past an allocation is an allocate plus a use). A move doesn't change the shop's
-- total.

-- ---------------------------------------------------------------------------------------------
-- 1. Moves: the new kinds and transfer_id (add-only; no kind renamed)
-- ---------------------------------------------------------------------------------------------

alter table public.inventory_moves add column transfer_id uuid;
-- The order moves were saved in (moves saved together share one `at`): for the running on hand.
alter table public.inventory_moves add column entry_no bigint generated always as identity;
alter table public.inventory_moves drop constraint inventory_moves_kind;
alter table public.inventory_moves add constraint inventory_moves_kind
  check (kind in ('receive', 'count', 'allocate', 'use', 'return', 'move_out', 'move_in'));
alter table public.inventory_moves add constraint inventory_moves_transfer
  check ((kind in ('move_out', 'move_in')) = (transfer_id is not null));
alter table public.inventory_moves add constraint inventory_moves_transfer_location
  check (kind not in ('move_out', 'move_in') or location_id is not null);
create index inventory_moves_transfer_idx on public.inventory_moves (transfer_id) where transfer_id is not null;
-- Columns are granted by name (migration 20261210500000): readable like the others; only the
-- functions write them.
grant select (transfer_id, entry_no) on public.inventory_moves to anon, authenticated;

-- All or nothing: at commit, every transfer_id has exactly one move_out and one move_in, of the
-- same part, business and amount, between two different locations.
create function public.inventory_moves_transfer_whole()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  outs int; ins int; parts int; clients int; amounts int; places int;
begin
  if new.transfer_id is null then
    return null;
  end if;
  select count(*) filter (where m.kind = 'move_out'), count(*) filter (where m.kind = 'move_in'),
         count(distinct m.item_id), count(distinct m.client_id), count(distinct m.qty),
         count(distinct m.location_id)
    into outs, ins, parts, clients, amounts, places
  from public.inventory_moves m where m.transfer_id = new.transfer_id;
  if outs <> 1 or ins <> 1 or parts <> 1 or clients <> 1 or amounts <> 1 or places <> 2 then
    raise exception 'A move needs both halves: out of one location and into another.' using errcode = '23514';
  end if;
  return null;
end
$$;
revoke execute on function public.inventory_moves_transfer_whole() from public, anon, authenticated, service_role;

create constraint trigger inventory_moves_transfer_whole
  after insert on public.inventory_moves
  deferrable initially deferred
  for each row execute function public.inventory_moves_transfer_whole();

-- ---------------------------------------------------------------------------------------------
-- 2. The arithmetic and the shelf rule
-- ---------------------------------------------------------------------------------------------

create or replace function public.inventory_on_hand(client_id uuid, item_id uuid, location_id uuid)
returns numeric
language sql
stable
set search_path = ''
as $$
  select coalesce(sum(case m.kind when 'allocate' then -m.qty when 'move_out' then -m.qty
                                  when 'use' then 0 else m.qty end), 0)
  from public.inventory_moves m
  where m.client_id = inventory_on_hand.client_id and m.item_id = inventory_on_hand.item_id
    and m.location_id = inventory_on_hand.location_id and not m.needs_review
$$;

-- Was: "Only 2 of SK-220 are in Shop." unless that much was on hand. Now a short shelf is saved
-- and flagged (Derek, 2026-12-22: "let it through and flag Count this part"). Kept, so its
-- callers (allocate, use, and their work order versions) stay as they are.
create or replace function public.inventory_check_on_hand(client_id uuid, i public.inventory_items, location_id uuid, qty numeric)
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  null;
end
$$;

-- The sentence for one location (private): null unless it's below zero.
create function public.inventory_shelf_sentence(client_id uuid, item_id uuid, location_id uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select format('Saved. Count this part: %s now shows %s of %s.', l.name,
                public.inventory_qty_words(h.have), i.part_number)
  from public.inventory_items i
  join public.inventory_locations l on l.id = inventory_shelf_sentence.location_id
                                    and l.client_id = inventory_shelf_sentence.client_id
  cross join lateral (select public.inventory_on_hand(inventory_shelf_sentence.client_id, i.id, l.id) as have) h
  where i.id = inventory_shelf_sentence.item_id and i.client_id = inventory_shelf_sentence.client_id
    and h.have < 0
$$;
revoke execute on function public.inventory_shelf_sentence(uuid, uuid, uuid) from public, anon, authenticated, service_role;

-- For the screens, right after saving: the sentence for that part at that location, or, with no
-- location named, for every location where that part is below zero (one sentence each, A to Z).
-- Null when nothing is below zero. Another business's part or location gives null.
create function public.inventory_shelf_words(item_id uuid, location_id uuid default null)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  perform public.inventory_require_on();
  if inventory_shelf_words.location_id is not null then
    return public.inventory_shelf_sentence(me, inventory_shelf_words.item_id, inventory_shelf_words.location_id);
  end if;
  return (select string_agg(s, ' ' order by lower(l.name), l.id)
          from public.inventory_locations l
          cross join lateral (select public.inventory_shelf_sentence(me, inventory_shelf_words.item_id, l.id) as s) x
          where l.client_id = me and x.s is not null);
end
$$;
revoke execute on function public.inventory_shelf_words(uuid, uuid) from public, anon, service_role;
grant execute on function public.inventory_shelf_words(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. Move stock
-- ---------------------------------------------------------------------------------------------

-- One part from one location to another of the same business. Refused, in this order: Parts
-- off; no `stock` (today's words); an agent ("A person has to do this."); another business's part
-- or location; an archived part; the same location twice; a bad amount. Moving more than the
-- "from" location holds is saved and flagged. Returns the shelf sentence for the "from" location,
-- or null.
create function public.inventory_move_stock(item_id uuid, from_location_id uuid, to_location_id uuid, qty numeric,
                                            note text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  i   public.inventory_items;
  tid uuid := gen_random_uuid();
  why text := nullif(btrim(coalesce(inventory_move_stock.note, '')), '');
begin
  perform public.inventory_require_on();
  perform public.inventory_check_stock();
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  i := public.inventory_own_item(me, inventory_move_stock.item_id);
  perform 1 from public.inventory_items x where x.id = i.id for update;
  if not exists (select 1 from public.inventory_locations l
                 where l.client_id = me and l.id = inventory_move_stock.from_location_id)
     or not exists (select 1 from public.inventory_locations l
                    where l.client_id = me and l.id = inventory_move_stock.to_location_id) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if i.archived then
    raise exception '% is archived. Bring it back first.', i.part_number using errcode = '23514';
  end if;
  if inventory_move_stock.from_location_id = inventory_move_stock.to_location_id then
    raise exception 'Pick a different location to move to.' using errcode = '23514';
  end if;
  perform public.inventory_check_qty(i, inventory_move_stock.qty);
  insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason, by_user_id, transfer_id)
  values (me, i.id, 'move_out', inventory_move_stock.qty, inventory_move_stock.from_location_id, why, auth.uid(), tid),
         (me, i.id, 'move_in', inventory_move_stock.qty, inventory_move_stock.to_location_id, why, auth.uid(), tid);
  return public.inventory_shelf_sentence(me, i.id, inventory_move_stock.from_location_id);
end
$$;
revoke execute on function public.inventory_move_stock(uuid, uuid, uuid, numeric, text) from public, anon, service_role;
grant execute on function public.inventory_move_stock(uuid, uuid, uuid, numeric, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. The views: same columns, same order; inventory_move_v1 gains transfer_id at the end
-- ---------------------------------------------------------------------------------------------

create or replace view public.inventory_item_v1 with (security_invoker = false, security_barrier = true) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_cost() as cost, public.inventory_caller_sees_prices() as price
  ), mine as (
    select m.*,
           case m.kind when 'allocate' then -m.qty when 'move_out' then -m.qty when 'use' then 0 else m.qty end as change
    from public.inventory_moves m, me
    where (me.ours or m.client_id = me.client_id) and not m.needs_review and m.location_id is not null
  ), stock as (
    select m.item_id, m.location_id, sum(m.change) as on_hand,
           sum(case m.kind when 'allocate' then m.qty when 'use' then -m.qty when 'return' then -m.qty else 0 end)
             as allocated
    from mine m
    group by m.item_id, m.location_id
  ), running as (
    -- On hand after each move, in the order saved, and the last count there.
    select m.item_id, m.location_id, m.entry_no,
           sum(m.change) over (partition by m.item_id, m.location_id order by m.entry_no) as after,
           max(case when m.kind = 'count' then m.entry_no end) over (partition by m.item_id, m.location_id) as counted_no
    from mine m
  ), flagged as (
    select distinct r.item_id, r.location_id from running r
    where r.after < 0 and (r.counted_no is null or r.entry_no > r.counted_no)
  )
  select i.id, i.part_number, i.name, i.category, i.unit,
         case when me.ours or me.cost then i.cost_cents end as cost_cents,
         case when me.ours or me.price then i.price_cents end as price_cents,
         i.currency, i.barcode, i.reorder_level, i.archived, s.location_id, l.name as location_name,
         coalesce(s.on_hand, 0) as on_hand, coalesce(s.allocated, 0) as allocated,
         coalesce(s.on_hand, 0) <= i.reorder_level as low,
         case when f.item_id is not null then 'Count this part: stock went below zero.' end as warning
  from public.inventory_items i
  cross join me
  left join stock s on s.item_id = i.id
  left join public.inventory_locations l on l.id = s.location_id
  left join flagged f on f.item_id = s.item_id and f.location_id = s.location_id
  where me.ours or i.client_id = me.client_id;

create or replace view public.inventory_move_v1 with (security_invoker = false, security_barrier = true) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_prices() as price
  )
  select m.id, m.item_id, m.kind, m.qty, m.location_id, m.job_id,
         case when me.ours or me.price then m.price_cents end as price_cents,
         m.reason, m.needs_review, m.by_user_id, m.at,
         m.work_order_id,
         m.transfer_id
  from public.inventory_moves m
  cross join me
  where me.ours or m.client_id = me.client_id;

revoke all on public.inventory_item_v1, public.inventory_move_v1 from public, anon, authenticated, service_role;
grant select on public.inventory_item_v1, public.inventory_move_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.6.0', updated_at = now() where module = 'inventory';
