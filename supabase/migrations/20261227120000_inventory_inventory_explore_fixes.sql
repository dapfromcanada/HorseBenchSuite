-- inventory: Phase 5 exploratory pass fixes (overseer 2026-12-27, explore-phase5 #8, #21).
--
-- #8: a count that matches on hand (a change of 0) is saved as a count, so it clears the
--     "Count this part" flag at that location (inventory_item_v1 clears it at a count after the
--     location went below zero). It needs no reason: nothing changed. A count that changes stock
--     still needs one ("Say why the count changed."). The screen offers it only where the location
--     is flagged; otherwise it still says "That's what's on hand already. Nothing to change."
-- #21: a tech without the stock switch now gets the same sentence as an office person switched
--     off, as the other switches do: "You can't change stock. Ask an admin to turn it on for you."
--     (inventory_check_stock: Receive, Count, allocate, return, use, Move stock). A move row of
--     another kind written directly by the app still gets "Only the office can change stock.", and
--     parts and locations keep the office check and its sentence.
--
-- Same bodies as before otherwise (20261224130000, 20261219184400). No new words.
-- module_versions inventory 0.7.1.

create or replace function public.inventory_check_stock()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_caller_can('stock') then
    raise exception 'You can''t change stock. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
end
$$;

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

  -- A count of 0 is a count that matched on hand (#8); every other move needs more than 0.
  if new.qty is null or (new.kind <> 'count' and new.qty <= 0) then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  if item_unit = 'each' and new.qty <> trunc(new.qty) then
    raise exception '% is counted in whole units.', item_number using errcode = '23514';
  end if;
  if new.kind = 'count' and new.qty <> 0 and btrim(coalesce(new.reason, '')) = '' then
    raise exception 'Say why the count changed.' using errcode = '23514';
  end if;
  new.reason := nullif(btrim(new.reason), '');
  return new;
end
$$;

-- The table's own checks say the same: a count of 0 is allowed, and needs no reason.
alter table public.inventory_moves drop constraint inventory_moves_qty;
alter table public.inventory_moves add constraint inventory_moves_qty check (qty > 0 or kind = 'count');
alter table public.inventory_moves drop constraint inventory_moves_count_reason;
alter table public.inventory_moves add constraint inventory_moves_count_reason
  check (kind <> 'count' or qty = 0 or btrim(coalesce(reason, '')) <> '');

update public.module_versions set version = '0.7.1', updated_at = now() where module = 'inventory';