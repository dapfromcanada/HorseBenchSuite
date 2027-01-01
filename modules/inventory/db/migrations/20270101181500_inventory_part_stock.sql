-- Stock for one business's parts (audit Phase 6 E3; manufacturing's request 2027-01-01).
-- Manufacturing's material check (mfg_check_rows) is security definer and read inventory_item_v1.
-- Inside it current_user is postgres, so the view counts it as our side and reads every shop's
-- inventory_moves (a seq scan with no business filter); only the part ids kept shops apart.
-- inventory_part_stock takes the business and the part ids and filters on both in its own query.
-- On hand uses inventory_on_hand's arithmetic, summed over every location (not needs_review,
-- location set). One row per distinct part asked (nulls skipped); no moves, or another business's
-- part: 0. For other modules' security definer functions only. Test: db/tests/part_stock.sql.

create function public.inventory_part_stock(client_id uuid, item_ids uuid[])
returns table (item_id uuid, on_hand numeric)
language sql
stable
security definer
set search_path = ''
as $$
  select a.id, coalesce(s.total, 0)
  from (select distinct x as id from unnest(inventory_part_stock.item_ids) x where x is not null) a
  left join (
    select m.item_id as id,
           sum(case m.kind when 'allocate' then -m.qty when 'move_out' then -m.qty when 'make_out' then -m.qty
                           when 'use' then 0 else m.qty end) as total
    from public.inventory_moves m
    where m.client_id = inventory_part_stock.client_id
      and m.item_id = any (inventory_part_stock.item_ids)
      and not m.needs_review and m.location_id is not null
    group by m.item_id
  ) s on s.id = a.id
$$;
revoke execute on function public.inventory_part_stock(uuid, uuid[]) from public, anon, authenticated, service_role;

update public.module_versions set version = '0.8.2', updated_at = now() where module = 'inventory';
