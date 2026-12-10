-- Inventory uses foundation's one office check (Derek, 2026-12-10, outside audit B7; foundation
-- SPEC "One 'is this person office?' check").
--
-- Before: inventory_caller_is_office() and inventory_caller_is_admin() each kept their own role
-- list. Now they hand the question to foundation_caller_is_office() / foundation_caller_is_admin(),
-- so every rule that calls them (items, locations, moves, import, allocate/return/use, the
-- settings row, cost and price in the views) follows the one list. The names stay: the row
-- rules, functions and other modules that call them don't change.
--
-- Kept as it was: in inventory_caller_sees_prices(), "an active tech of the business when the
-- switch is on" is the switch's own rule (Techs can see part prices), about the tech themselves.

create or replace function public.inventory_caller_is_office()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_office()
$$;

create or replace function public.inventory_caller_is_admin()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_admin()
$$;

-- Cost: the office only, switch or not.
create or replace function public.inventory_caller_sees_cost()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_is_office()
$$;

-- Sale price: the office, or an active tech of the business when the switch is on.
create or replace function public.inventory_caller_sees_prices()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_is_office()
      or (public.inventory_techs_see_prices() and exists (
            select 1 from public.users u
            where u.id = auth.uid() and u.role = 'tech' and u.status = 'active'
              and u.client_id = public.foundation_current_client_id()))
$$;
