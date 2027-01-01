-- Made part's location (overseer 2026-12-31, from shell's known-answer step 18).
-- inventory_production_finish with no to_location_id took the business's oldest active location
-- (created_at, id). The seed makes Shop and Truck 2 in one transaction, so their created_at ties
-- and the made part landed at random (step 18 once got "PC-1 on hand in Shop: expected 2, got 0").
-- Now it uses the rule inventory already has for a default location, the first active location by
-- name, then id (inventory_job_location: a job's part with no location yet; the import's opening
-- stock uses the same order). Nothing else in inventory picks a location by created_at.
-- Test: db/tests/production_location.sql.

create or replace function public.inventory_production_finish(order_id uuid, order_no integer, lines jsonb,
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
    -- Inventory's one default: the first active location by name (inventory_job_location).
    dest := public.inventory_job_location(me, null, null);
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

update public.module_versions set version = '0.8.1', updated_at = now() where module = 'inventory';
