-- Only admins and office read the audit log; a tech reads none (overseer and inventory,
-- 2026-12-10, from Derek's part-price rule).
--
-- audit_log keeps the old and new values of every audited row: part costs and prices, invoice
-- totals, payments. Its row rule was "own business" only, so a tech could read those figures
-- there. A restrictive read rule now also needs the caller to be an admin (role code `owner`) or
-- office. Our side (service key, postgres) reads past row rules as before. Writing is unchanged:
-- only the database adds rows, and nobody changes or deletes them.

-- The signed-in person's role code, or null (nobody signed in, no users row, disabled, or a
-- business that isn't active). Security definer: it reads users without going through users'
-- own row rules, like foundation_current_client_id().
create function public.foundation_current_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select u.role
  from public.users u
  where u.id = auth.uid()
    and u.client_id = public.foundation_current_client_id()
$$;

revoke execute on function public.foundation_current_role() from public;
grant execute on function public.foundation_current_role() to anon, authenticated, service_role;

create policy foundation_audit_office_only on public.audit_log
  as restrictive
  for select
  using ((select public.foundation_current_role()) in ('owner', 'office'));

update public.module_versions set version = '0.3.0', updated_at = now() where module = 'foundation';
