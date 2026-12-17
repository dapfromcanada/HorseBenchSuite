-- inventory: a person changes prices (outside audit C2; Derek 2026-12-12; foundation SPEC
-- "A person approves"; contract §5).
--
-- A part's cost and sale price, and the business's "techs see prices" switch, are money. An app
-- caller whose token carries the agent mark (foundation_caller_is_person() is false) can't change
-- them: "A person has to do this." (42501). Everything else stays as it was:
--   - an agent may still add or change a part's other fields, or save a part with its price unchanged;
--   - the import preview (save false) changes nothing and still works; a saved import with a cost
--     or price is refused by the same row rule, all or nothing;
--   - our side (no app role) is not stopped by this rule.
-- The office and admin checks come first (trigger inventory_rules fires before inventory_rules_person,
-- by name), so a tech's agent still gets "Only the office can change stock."

create function public.inventory_items_person_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and not public.foundation_caller_is_person() then
    -- A new part with no cost and price has 0 and 0 (the columns' default); only a real amount is money.
    if (tg_op = 'INSERT' and (coalesce(new.cost_cents, 0) <> 0 or coalesce(new.price_cents, 0) <> 0))
       or (tg_op = 'UPDATE' and (new.cost_cents is distinct from old.cost_cents
                                 or new.price_cents is distinct from old.price_cents)) then
      raise exception 'A person has to do this.' using errcode = '42501';
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_items_person_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules_person before insert or update on public.inventory_items
  for each row execute function public.inventory_items_person_rules();

-- The switch row holds nothing but the switch: every app change to it needs a person.
create function public.inventory_settings_person_rules()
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
revoke execute on function public.inventory_settings_person_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules_person before insert or update or delete on public.inventory_settings
  for each row execute function public.inventory_settings_person_rules();

update public.module_versions set version = '0.2.2', updated_at = now() where module = 'inventory';
