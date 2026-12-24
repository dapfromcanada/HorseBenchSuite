-- inventory: audit D3 (Derek 2026-12-24, DECISIONS: "All changes AI makes need to be OK'd by us").
--
-- Every change an app caller makes to inventory now needs a person: a token with the agent mark
-- (foundation_caller_is_person() is false) gets "A person has to do this." (42501). This replaces
-- the 2026-12-18 stock exception: stock receive and count are included.
--
-- 1. inventory_check_stock(): after the stock question (its sentences still come first), a person.
--    Everything that changes stock asks it: Receive and Count (the moves trigger), allocate, return
--    and use per job and per work order, Move stock.
-- 2. Parts and locations: any app insert, update or delete by an agent is refused (it was only a
--    cost or price before). This covers adding, editing, archiving and bringing back, and a saved
--    import. The trigger fires after the office and name triggers (by name), so those sentences
--    still come first.
-- Already refusing an agent: the "techs see prices" switch (inventory_settings), Move stock, to-buy
-- order, receive and cancel.
-- Left open on purpose (DECISIONS 2026-12-24): a to-buy request (a proposal: nothing moves until a
-- person orders and receives it); the import preview (saves nothing); reading.
-- Our side (no app role) is not stopped by the triggers. No new words. module_versions inventory 0.7.0.

create or replace function public.inventory_check_stock()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_caller_can('stock') then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t change stock. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only the office can change stock.' using errcode = '42501';
  end if;
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
end
$$;

-- Parts: every app change needs a person (was: only a cost or price).
create or replace function public.inventory_items_person_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;

drop trigger inventory_rules_person on public.inventory_items;
create trigger inventory_rules_person before insert or update or delete on public.inventory_items
  for each row execute function public.inventory_items_person_rules();

-- Locations: the same rule, the same function.
create trigger inventory_rules_person before insert or update or delete on public.inventory_locations
  for each row execute function public.inventory_items_person_rules();

update public.module_versions set version = '0.7.0', updated_at = now() where module = 'inventory';