-- Manufacturing: the material check filters by business itself (Phase 6 audit E3, overseer
-- 2027-01-01). mfg_check_rows is security definer, so it read inventory_item_v1 as our side, and
-- that view then read every shop's stock moves; only the part-id filter kept shops apart. Now it
-- asks inventory's inventory_part_stock(client_id, item_ids) (inventory 20270101181500), which
-- reads only the given business's moves of the given parts. Version 0.2.1.

-- The check itself, without the who-may checks (for the view and the functions). Runs as its
-- owner: every read names the business (client): the order, its bill, the parts, the stock.
create or replace function public.mfg_check_rows(client uuid, order_id uuid)
returns table (part_id uuid, part_number text, part_name text, unit text, needed numeric, in_stock numeric, short numeric)
language sql
stable
security definer
set search_path = ''
as $$
  with need as (
    select e.part_id, e.needed
    from public.mfg_orders o
    cross join lateral public.mfg_explode(o.client_id, o.product_id, o.qty) e
    where o.id = mfg_check_rows.order_id and o.client_id = mfg_check_rows.client
  ), have as (
    select s.item_id, s.on_hand
    from public.inventory_part_stock(client, (select coalesce(array_agg(n.part_id), '{}') from need n)) s
  )
  select n.part_id, i.part_number, i.name, i.unit, n.needed,
         coalesce(h.on_hand, 0), greatest(n.needed - greatest(coalesce(h.on_hand, 0), 0), 0)
  from need n
  join public.inventory_items i on i.id = n.part_id and i.client_id = mfg_check_rows.client
  left join have h on h.item_id = n.part_id
  order by lower(i.part_number), i.id
$$;
revoke execute on function public.mfg_check_rows(uuid, uuid) from public, anon, authenticated, service_role;

update public.module_versions set version = '0.2.1', updated_at = now() where module = 'manufacturing';
