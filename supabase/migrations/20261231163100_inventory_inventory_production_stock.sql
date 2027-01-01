-- Slice 6.3 (overseer 2026-12-31; modules/manufacturing/SPEC.md, main bf20aca): stock moves for a
-- production order. Manufacturing's mfg_finish_order calls inventory_production_finish; stock
-- changes stay inventory's (one owner per table).
--
--   1. inventory_moves gains the kinds make_out (a part used to make something) and make_in (the
--      made part), and production_order_id / production_order_no (manufacturing's mfg_orders id and
--      number; no foreign key, so inventory doesn't depend on manufacturing's tables). Both are set
--      on every production row and on no other. Add-only: no kind renamed.
--   2. On hand: make_out takes away, make_in adds (inventory_on_hand, inventory_item_v1).
--   3. inventory_production_finish(order_id, order_no, lines, made_item_id, made_qty, to_location_id):
--      lines = [{"item_id", "qty"}], the whole order's quantities (manufacturing explodes the bill).
--      All or nothing. Refused, in this order: Parts off; an agent ("A person has to do this."); the
--      order already took stock ("A done order can't change."); another business's part or location
--      ("That part isn't in this business."); a bad amount ("Enter more than 0.", "<part> is counted
--      in whole units."); any part short: "You can't finish this: <part> is short by <n>." (the
--      first by part number; nothing changes). In stock = the part's on hand over all its locations
--      (the sum of inventory_item_v1.on_hand, what manufacturing's material check reads). Each part
--      comes out of the locations holding the most first (then name A to Z), never taking one below
--      zero. The made part goes into to_location_id, or with none named the business's first
--      location that isn't archived. Every row: reason "Production order <n>", by the person.
--      No stock switch needed: manufacturing checks who may finish. Callable only from another
--      security definer function (revoked from every role the app or the service uses).
--   4. inventory_move_v1 gains production_order_id, production_order_no (at the end).
--   Version 0.8.0.

-- ---------------------------------------------------------------------------------------------
-- 1. Moves: the new kinds and the order
-- ---------------------------------------------------------------------------------------------

alter table public.inventory_moves add column production_order_id uuid;
alter table public.inventory_moves add column production_order_no integer;
alter table public.inventory_moves drop constraint inventory_moves_kind;
alter table public.inventory_moves add constraint inventory_moves_kind
  check (kind in ('receive', 'count', 'allocate', 'use', 'return', 'move_out', 'move_in', 'make_out', 'make_in'));
alter table public.inventory_moves add constraint inventory_moves_production
  check ((kind in ('make_out', 'make_in')) = (production_order_id is not null)
         and (production_order_id is null) = (production_order_no is null));
alter table public.inventory_moves add constraint inventory_moves_production_location
  check (kind not in ('make_out', 'make_in') or location_id is not null);
create index inventory_moves_production_idx on public.inventory_moves (production_order_id) where production_order_id is not null;
-- Readable like the other columns; only the function writes them.
grant select (production_order_id, production_order_no) on public.inventory_moves to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2. The arithmetic
-- ---------------------------------------------------------------------------------------------

create or replace function public.inventory_on_hand(client_id uuid, item_id uuid, location_id uuid)
returns numeric
language sql
stable
set search_path = ''
as $$
  select coalesce(sum(case m.kind when 'allocate' then -m.qty when 'move_out' then -m.qty when 'make_out' then -m.qty
                                  when 'use' then 0 else m.qty end), 0)
  from public.inventory_moves m
  where m.client_id = inventory_on_hand.client_id and m.item_id = inventory_on_hand.item_id
    and m.location_id = inventory_on_hand.location_id and not m.needs_review
$$;

create or replace view public.inventory_item_v1 with (security_invoker = false, security_barrier = true) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_cost() as cost, public.inventory_caller_sees_prices() as price
  ), mine as (
    select m.*,
           case m.kind when 'allocate' then -m.qty when 'move_out' then -m.qty when 'make_out' then -m.qty
                       when 'use' then 0 else m.qty end as change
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

-- ---------------------------------------------------------------------------------------------
-- 3. Finishing a production order
-- ---------------------------------------------------------------------------------------------

-- One total per part (a part may be on several lines). Private.
create function public.inventory_production_totals(lines jsonb)
returns table (item_id uuid, qty numeric)
language sql
immutable
set search_path = ''
as $$
  select (e ->> 'item_id')::uuid, sum((e ->> 'qty')::numeric)
  from jsonb_array_elements(inventory_production_totals.lines) e
  group by 1
$$;
revoke execute on function public.inventory_production_totals(jsonb) from public, anon, authenticated, service_role;

create function public.inventory_production_finish(order_id uuid, order_no integer, lines jsonb,
                                                   made_item_id uuid, made_qty numeric,
                                                   to_location_id uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.foundation_current_client_id();
  why   text := format('Production order %s', inventory_production_finish.order_no);
  made  public.inventory_items;
  dest  uuid := inventory_production_finish.to_location_id;
  i     public.inventory_items;
  need  record;
  have  numeric;
  left_ numeric;
  take  numeric;
  src   record;
begin
  perform public.inventory_require_on();
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  if inventory_production_finish.order_id is null or inventory_production_finish.order_no is null then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if exists (select 1 from public.inventory_moves m where m.production_order_id = inventory_production_finish.order_id) then
    raise exception 'A done order can''t change.' using errcode = '23514';
  end if;

  -- The parts: each one this business's, each amount good.
  if jsonb_typeof(inventory_production_finish.lines) is distinct from 'array'
     or jsonb_array_length(inventory_production_finish.lines) = 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  for need in
    select (x ->> 'item_id')::uuid as item_id, (x ->> 'qty')::numeric as qty
    from jsonb_array_elements(inventory_production_finish.lines) x
  loop
    i := public.inventory_own_item(me, need.item_id);
    perform public.inventory_check_qty(i, need.qty);
  end loop;
  made := public.inventory_own_item(me, inventory_production_finish.made_item_id);
  perform public.inventory_check_qty(made, inventory_production_finish.made_qty);
  if dest is null then
    select l.id into dest from public.inventory_locations l
    where l.client_id = me and not l.archived order by l.created_at, l.id limit 1;
    if dest is null then
      raise exception 'Add a stock location first.' using errcode = '23514';
    end if;
  elsif not exists (select 1 from public.inventory_locations l where l.client_id = me and l.id = dest) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;

  -- Hold every part involved (in one order, so two finishes can't deadlock), then check them all.
  perform 1 from public.inventory_items x
  where x.id in (select (e ->> 'item_id')::uuid from jsonb_array_elements(inventory_production_finish.lines) e)
     or x.id = made.id
  order by x.id for update;
  for need in
    select n.item_id, n.qty, x.part_number from public.inventory_production_totals(inventory_production_finish.lines) n
    join public.inventory_items x on x.id = n.item_id
    order by lower(x.part_number), x.id
  loop
    select coalesce(sum(public.inventory_on_hand(me, need.item_id, l.id)), 0) into have
    from public.inventory_locations l where l.client_id = me;
    if have < need.qty then
      raise exception 'You can''t finish this: % is short by %.', need.part_number,
        public.inventory_qty_words(need.qty - greatest(have, 0)) using errcode = '23514';
    end if;
  end loop;

  -- Out: from the locations holding the most first.
  for need in select n.item_id, n.qty from public.inventory_production_totals(inventory_production_finish.lines) n order by n.item_id loop
    left_ := need.qty;
    for src in
      select l.id, h.have from public.inventory_locations l
      cross join lateral (select public.inventory_on_hand(me, need.item_id, l.id) as have) h
      where l.client_id = me and h.have > 0
      order by h.have desc, lower(l.name), l.id
    loop
      exit when left_ <= 0;
      take := least(left_, src.have);
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason, by_user_id,
                                          production_order_id, production_order_no)
      values (me, need.item_id, 'make_out', take, src.id, why, auth.uid(),
              inventory_production_finish.order_id, inventory_production_finish.order_no);
      left_ := left_ - take;
    end loop;
  end loop;

  -- In: the made part.
  insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason, by_user_id,
                                      production_order_id, production_order_no)
  values (me, made.id, 'make_in', inventory_production_finish.made_qty, dest, why, auth.uid(),
          inventory_production_finish.order_id, inventory_production_finish.order_no);
end
$$;
revoke execute on function public.inventory_production_finish(uuid, integer, jsonb, uuid, numeric, uuid)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. The history view: the order at the end
-- ---------------------------------------------------------------------------------------------

create or replace view public.inventory_move_v1 with (security_invoker = false, security_barrier = true) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_prices() as price
  )
  select m.id, m.item_id, m.kind, m.qty, m.location_id, m.job_id,
         case when me.ours or me.price then m.price_cents end as price_cents,
         m.reason, m.needs_review, m.by_user_id, m.at,
         m.work_order_id,
         m.transfer_id,
         m.production_order_id, m.production_order_no
  from public.inventory_moves m
  cross join me
  where me.ours or m.client_id = me.client_id;

revoke all on public.inventory_item_v1, public.inventory_move_v1 from public, anon, authenticated, service_role;
grant select on public.inventory_item_v1, public.inventory_move_v1 to authenticated, service_role;

update public.module_versions set version = '0.8.0', updated_at = now() where module = 'inventory';