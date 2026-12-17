-- A tech reads only their own person record and their own menu choices (Derek, 2026-12-12,
-- outside audit C3: "Yes, own only"; SPEC Changes line 2026-12-12).
--
-- The audit found Tom reading other people's rows (email) straight from the tables, though the
-- screens show his own only. Now the database says the same: a person reads their own `users`
-- row and their own `person_menu` rows; office and admin (foundation_caller_is_office(), the one
-- role list) still read everyone in their business. The client wall is unchanged: these rules
-- are restrictive, so they only ever narrow what the wall already allows.
--
-- Unaffected: security definer functions (foundation_current_client_id, foundation_my_modules,
-- the office and menu functions, every module's definer functions) run as the owner and still see
-- every row of the business; our side (service key, postgres) bypasses row rules.

create policy foundation_users_own_or_office on public.users
  as restrictive
  for select
  using (id = (select auth.uid()) or (select public.foundation_caller_is_office()));

create policy foundation_person_menu_own_or_office on public.person_menu
  as restrictive
  for select
  using (user_id = (select auth.uid()) or (select public.foundation_caller_is_office()));

update public.module_versions set version = '0.7.0', updated_at = now() where module = 'foundation';
