-- foundation_add_invited_user refuses an app user with words about a person, not a business
-- (Phase 5 exploratory pass #22, overseer 2026-12-27). An admin gets this refusal too, since the
-- app adds people only through the invite-user function, so the words say how.
-- Only the sentence changes: the rest is as in 20261202120000_create_invite_helpers.sql.

create or replace function public.foundation_add_invited_user(
  client_id uuid,
  auth_id   uuid,
  email     text,
  full_name text,
  role      text
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  client_status text;
begin
  if not public.foundation_is_our_side() then
    raise exception 'Only an admin can add people, by sending an invite.' using errcode = '42501';
  end if;
  select c.status into client_status from public.clients c
  where c.id = foundation_add_invited_user.client_id;
  if not found then
    raise exception 'There is no such business.' using errcode = 'P0002';
  end if;
  if client_status <> 'active' then
    raise exception 'This business''s account is not active. Contact HorseBenchSuite.' using errcode = '42501';
  end if;
  perform public.foundation_check_new_person(auth_id, email);

  insert into public.users (id, client_id, full_name, email, role, status)
  values (foundation_add_invited_user.auth_id, foundation_add_invited_user.client_id,
          btrim(foundation_add_invited_user.full_name), btrim(foundation_add_invited_user.email),
          foundation_add_invited_user.role, 'invited');
end
$$;

update public.module_versions set version = '0.14.6', updated_at = now() where module = 'foundation';
