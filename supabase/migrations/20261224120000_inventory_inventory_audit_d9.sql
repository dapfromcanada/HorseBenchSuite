-- inventory: audit D9 (outside audit, 2026-12-24): two blocks that could be slipped.
--
-- 1. Parts used on cancelled work. inventory_use_work_order and inventory_use (Record used, online)
--    checked only "out on a tablet"; putting parts on the same work already refused a cancelled
--    job or work order. Now using is refused too, with the same sentences:
--      "This job is cancelled. Parts can't be added now."
--      "This work order is cancelled. Parts can't be added now."
--    A done job or work order still takes Record used (parts written down after the work).
-- 2. inventory_buy_receive received an archived part: the archived rule is a trigger that only
--    stops app users, and this function runs as its owner. Now it refuses as Receive does:
--      "SK-220 is archived. Bring it back first."
--
-- Same bodies as before otherwise (20261209500000 and 20261220173000, 20261223150500). No new
-- words. module_versions inventory 0.6.1.

create or replace function public.inventory_use(job_id uuid, lines jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_current_client_id();
  st   text;
  line jsonb;
  i    public.inventory_items;
  q    numeric;
  remaining numeric;
  take numeric;
  a    record;
  loc  uuid;
begin
  st := public.inventory_office_job(me, inventory_use.job_id);
  if st = 'cancelled' then
    raise exception 'This job is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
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

create or replace function public.inventory_use_work_order(work_order_id uuid, lines jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_current_client_id();
  wo   uuid := inventory_use_work_order.work_order_id;
  s    record;
  line jsonb;
  i    public.inventory_items;
  q    numeric;
  remaining numeric;
  take numeric;
  a    record;
  loc  uuid;
begin
  s := public.inventory_office_work_order(me, wo);
  if s.job_status = 'cancelled' then
    raise exception 'This job is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
  if s.wo_status = 'cancelled' then
    raise exception 'This work order is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
  if jsonb_typeof(inventory_use_work_order.lines) is distinct from 'array' or jsonb_array_length(inventory_use_work_order.lines) = 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  for line in select * from jsonb_array_elements(inventory_use_work_order.lines) loop
    i := public.inventory_own_item(me, nullif(line->>'item_id', '')::uuid);
    perform 1 from public.inventory_items x where x.id = i.id for update;
    q := (line->>'qty')::numeric;
    perform public.inventory_check_qty(i, q);
    remaining := q;
    for a in select * from public.inventory_work_order_allocation(me, wo, i.id) loop
      exit when remaining <= 0;
      take := least(remaining, a.qty);
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, price_cents, by_user_id)
      values (me, i.id, 'use', take, a.location_id, s.job_id, wo, i.price_cents, auth.uid());
      remaining := remaining - take;
    end loop;
    if remaining > 0 then
      loc := public.inventory_pick_location(me, s.job_id, i.id, nullif(line->>'location_id', '')::uuid);
      perform public.inventory_check_on_hand(me, i, loc, remaining);
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, by_user_id)
      values (me, i.id, 'allocate', remaining, loc, s.job_id, wo, auth.uid());
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, price_cents, by_user_id)
      values (me, i.id, 'use', remaining, loc, s.job_id, wo, i.price_cents, auth.uid());
    end if;
  end loop;
end
$$;

create or replace function public.inventory_buy_receive(line_id uuid, location_id uuid, qty numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l    public.inventory_buy_lines;
  came numeric;
  i    public.inventory_items;
  job  uuid;
  mv   uuid;
begin
  perform public.inventory_buy_check_buyer();
  l := public.inventory_buy_open_line(inventory_buy_receive.line_id);
  came := coalesce(inventory_buy_receive.qty, l.qty);
  if came <= 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;

  if l.item_id is not null then
    if inventory_buy_receive.location_id is null then
      raise exception 'Choose a location.' using errcode = '23514';
    end if;
    if not exists (select 1 from public.inventory_locations x
                   where x.id = inventory_buy_receive.location_id and x.client_id = l.client_id) then
      raise exception 'That part isn''t in this business.' using errcode = '42501';
    end if;
    i := public.inventory_own_item(l.client_id, l.item_id);
    perform 1 from public.inventory_items x where x.id = i.id for update;
    if i.archived then
      raise exception '% is archived. Bring it back first.', i.part_number using errcode = '23514';
    end if;
    perform public.inventory_check_qty(i, came);
    -- The work order: this business's, not out on a tablet, still open or scheduled.
    job := public.inventory_buy_work_order(l.client_id, l.work_order_id);
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason, by_user_id)
    values (l.client_id, i.id, 'receive', came, inventory_buy_receive.location_id, 'From the to-buy list', auth.uid())
    returning id into mv;
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, reason, by_user_id)
    values (l.client_id, i.id, 'allocate', came, inventory_buy_receive.location_id, job, l.work_order_id,
            'From the to-buy list', auth.uid());
  end if;

  if came < l.qty then
    insert into public.inventory_buy_lines (client_id, work_order_id, item_id, description, qty, unit, vendor_id,
                                            needed_by, note, status, requested_by, requested_at, ordered_by, ordered_at)
    values (l.client_id, l.work_order_id, l.item_id, l.description, l.qty - came, l.unit, l.vendor_id,
            l.needed_by, l.note, 'ordered', l.requested_by, l.requested_at,
            coalesce(l.ordered_by, auth.uid()), coalesce(l.ordered_at, now()));
  end if;
  update public.inventory_buy_lines b
  set status = 'received', qty = came, received_by = auth.uid(), received_at = now(),
      received_location_id = case when l.item_id is not null then inventory_buy_receive.location_id end,
      receive_move_id = mv
  where b.id = l.id;
end
$$;

update public.module_versions set version = '0.6.1', updated_at = now() where module = 'inventory';