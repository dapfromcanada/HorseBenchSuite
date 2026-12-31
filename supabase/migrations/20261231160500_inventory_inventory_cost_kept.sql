-- Second exploratory pass #2 (overseer 2026-12-31; words approved, Derek's go-ahead): a person who
-- can't see part cost never changes it. With "See part cost" Off, the Part form showed Cost empty
-- (inventory_item_v1 hides it) and sent it back as 0 on save, wiping the cost. The form now hides
-- the field and leaves cost out; the database also keeps the cost on any app save by such a
-- person, and a part they add gets 0 (the column's default), so no screen can change it.
-- Our side (imports and seeds, run as the owner) is untouched. No new words.
-- module_versions inventory 0.7.2.

create function public.inventory_items_cost_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and not public.inventory_caller_sees_cost() then
    if tg_op = 'UPDATE' then
      new.cost_cents := old.cost_cents;
    else
      new.cost_cents := 0;
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_items_cost_rules() from public, anon, authenticated, service_role;

-- Named to run after inventory_rules and inventory_rules_archived and before inventory_rules_money
-- and inventory_rules_person (before triggers fire by name), so those see the kept cost.
create trigger inventory_rules_cost before insert or update on public.inventory_items
  for each row execute function public.inventory_items_cost_rules();

update public.module_versions set version = '0.7.2', updated_at = now() where module = 'inventory';