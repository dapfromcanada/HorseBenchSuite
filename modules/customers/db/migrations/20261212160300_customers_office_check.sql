-- Customers uses foundation's one office check (Derek, 2026-12-10, outside audit B7; foundation
-- SPEC "One 'is this person office?' check").
--
-- Before: customers_caller_can_change() kept its own role list (owner, office). Now it hands the
-- question to foundation_caller_is_office(), so customers_require_changer() and every add,
-- change, archive, delete and import that calls it follow the one list. The name stays: the
-- functions that call it don't change.
--
-- Customers has no admin-only rule, so foundation_caller_is_admin() isn't needed here.

create or replace function public.customers_caller_can_change()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_office()
$$;
