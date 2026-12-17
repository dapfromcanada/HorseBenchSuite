-- A person approves (outside audit C2; Derek, 2026-12-12; foundation SPEC "A person approves").
--
-- Every add, change, archive, delete and import of customers (with their contact details), sites
-- and equipment already calls customers_require_changer(): the row rules on all three tables
-- (insert, update, delete), customers_add_customer, customers_delete, customers_import and
-- customers_import_equipment (preview and save). So the check goes in that one place: a signed-in
-- caller whose token carries the agent mark (foundation_caller_is_person() false) is refused
-- "A person has to do this." (DECISIONS.md, 2026-12-12) before anything else, and nothing changes.
-- A person goes on to the office check as before, with its own words. Anonymous callers keep the
-- office message; our side (postgres, service_role: the seed, migrations, scripts) is not checked.
--
-- Signed in = the database role authenticated, or a token whose role is authenticated (so a call
-- that reaches here through someone else's function still counts as the person who made it).
-- Reading stays allowed: the views, selects and customers_check_place don't call this.

create or replace function public.customers_require_changer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if (current_user = 'authenticated' or coalesce(auth.jwt() ->> 'role', '') = 'authenticated')
     and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  if current_user in ('anon', 'authenticated') and not public.customers_caller_can_change() then
    raise exception 'Only an admin or office staff can change customers.' using errcode = '42501';
  end if;
end
$$;

insert into public.module_versions (module, version) values ('customers', '0.2.0')
on conflict (module) do update set version = excluded.version, updated_at = now();