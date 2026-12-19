-- inventory: Phase 4 wording (Derek, DECISIONS 2026-12-18, X9; explore pass 2, "Confusing words" 1, 2).
--
-- 1. A location name used twice in a business (any case; archived locations count) is refused by
--    name: "There's already a location called Van 1." (23505), instead of the unique index's own
--    words, which the screen could only show as "We couldn't save the location. Try again.".
--    The index inventory_locations_name_key stays as the last guard.
-- 2. An archived part takes no Receive, no Count and no edit from app users until it is brought
--    back: "SK-220 is archived. Bring it back first." (23514). Bringing it back (archived true ->
--    false) is allowed. Moves the database makes itself (allocate, return, use, check-ins) and
--    our side are not stopped: a part archived while on a job can still come back from it.
--
-- Triggers fire by name, after inventory_rules (office check, trimmed name), so the office
-- sentence still comes first.

create function public.inventory_locations_name_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  used text;
begin
  select l.name into used from public.inventory_locations l
  where l.client_id = new.client_id and lower(l.name) = lower(new.name) and l.id <> new.id
  limit 1;
  if found then
    raise exception 'There''s already a location called %.', used using errcode = '23505';
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_locations_name_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules_name before insert or update of name on public.inventory_locations
  for each row execute function public.inventory_locations_name_rules();

create function public.inventory_items_archived_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and old.archived and new.archived then
    raise exception '% is archived. Bring it back first.', old.part_number using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_items_archived_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules_archived before update on public.inventory_items
  for each row execute function public.inventory_items_archived_rules();

create function public.inventory_moves_archived_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  num text;
begin
  if current_user in ('anon', 'authenticated') and new.kind in ('receive', 'count') then
    select i.part_number into num from public.inventory_items i
    where i.id = new.item_id and i.client_id = new.client_id and i.archived;
    if found then
      raise exception '% is archived. Bring it back first.', num using errcode = '23514';
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_moves_archived_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules_archived before insert on public.inventory_moves
  for each row execute function public.inventory_moves_archived_rules();
