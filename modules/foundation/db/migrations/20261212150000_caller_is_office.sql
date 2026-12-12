-- One "is this person office?" check (Derek, 2026-12-10, outside audit B7; SPEC section
-- "One 'is this person office?' check").
--
-- Six modules each wrote their own role in ('owner', 'office'); a new role added to one list and
-- not the others would make one module say a wrong OK. These two functions are the one list.
-- Each module switches over in its own commit.
--
--   foundation_caller_is_office(): the signed-in person is an ACTIVE admin (role code `owner`) or
--     office person, in a business that is active. False for techs, nobody signed in, the
--     service key, an invited or disabled person, and a business that isn't active.
--   foundation_caller_is_admin(): the same, admins only.
--
-- Foundation's own new checks use them too: audit_log's read rule and the menu's admin check.

create function public.foundation_caller_is_office()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select u.role in ('owner', 'office')
    from public.users u
    where u.id = auth.uid()
      and u.client_id = public.foundation_current_client_id()
      and u.status = 'active'
  ), false)
$$;

create function public.foundation_caller_is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select u.role = 'owner'
    from public.users u
    where u.id = auth.uid()
      and u.client_id = public.foundation_current_client_id()
      and u.status = 'active'
  ), false)
$$;

revoke execute on function public.foundation_caller_is_office() from public;
revoke execute on function public.foundation_caller_is_admin() from public;
-- Every module's row rules and functions call them as the signed-in person.
grant execute on function public.foundation_caller_is_office() to anon, authenticated, service_role;
grant execute on function public.foundation_caller_is_admin() to anon, authenticated, service_role;

-- audit_log: admins and office read it (same rule, now from the one list).
drop policy foundation_audit_office_only on public.audit_log;
create policy foundation_audit_office_only on public.audit_log
  as restrictive
  for select
  using ((select public.foundation_caller_is_office()));

-- The menu's admin check, from the one list.
create or replace function public.foundation_menu_admin_client()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.foundation_caller_is_admin() then
    raise exception 'Only an admin can change this.' using errcode = '42501';
  end if;
  return public.foundation_current_client_id();
end
$$;

update public.module_versions set version = '0.5.0', updated_at = now() where module = 'foundation';
