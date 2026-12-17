-- One admin check (Derek, outside audit C10).
--
-- foundation_caller_is_owner() (Phase 0) asked "is the caller an active admin?" by itself and
-- left "is the business active?" to the wall. It now hands the question to
-- foundation_caller_is_admin() (2026-12-10, B7), which asks both. Same answer everywhere the wall
-- already applied; one place to read the rule. Callers: foundation_clients_rules and
-- foundation_users_rules (the "Only an admin can change this." checks).
--
-- foundation_client_is_owner(auth_id) stays separate on purpose: it runs on our side only
-- (service_role, from the invite-user Edge Function), has no signed-in person to ask about, takes
-- the id as an argument and also returns the business id.

create or replace function public.foundation_caller_is_owner()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_admin()
$$;

update public.module_versions set version = '0.8.0', updated_at = now() where module = 'foundation';
