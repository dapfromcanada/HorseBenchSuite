-- Slice 5.9 (Derek approved 2026-12-23): techs see names, names only.
--
-- foundation_person_name_v1: user_id and full_name for every person in the signed-in person's
-- own shop, and nothing else (no email, phone, role or status). jobs and scheduling read it to
-- show "Sofia Duarte" where a tech saw "Someone else".
--
-- Why it runs as its owner: a tech reads only their own users row (0.7.0, own_only.sql, unchanged),
-- so a view run as the caller would show a tech only their own name. This one runs as its owner
-- and filters on foundation_current_client_id() itself, the same way inventory's Parts views do;
-- it is on view_isolation.sql's "filters itself" list. security_barrier makes the shop filter run
-- before any filter of the caller's, so a caller's own function is never shown another shop's
-- names. Nobody signed in (anon) gets no grant; our side with no signed-in person has no shop and
-- sees nothing. Select only: nobody changes a name through it.
--
-- Also: foundation 0.12.0 (a new view: minor bump).

create view public.foundation_person_name_v1
  with (security_invoker = false, security_barrier = true) as
  select u.id as user_id, u.full_name
  from public.users u
  where u.client_id = (select public.foundation_current_client_id());

comment on view public.foundation_person_name_v1 is
  'Names only (user_id, full_name) for the signed-in person''s own shop. Runs as its owner and filters on the caller''s shop itself; security barrier. Slice 5.9.';

revoke all on public.foundation_person_name_v1 from public, anon, authenticated, service_role;
grant select on public.foundation_person_name_v1 to authenticated, service_role;

update public.module_versions set version = '0.12.0', updated_at = now() where module = 'foundation';
