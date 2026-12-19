-- Customers' switch-over to permissions (Phase 5 slice 5.1, approved by Derek 2026-12-19; SPEC
-- "Phase 5, slice 5.1: roles and switches"; foundation's step 1, 20261219150000_roles_and_switches).
--
-- Adding, changing, archiving, deleting and importing customers, sites and equipment now ask
-- foundation_caller_can('customers'): the person's own switch, else the shop's default for their
-- role, else the built-in default (admin and office on, tech off). With no switches set that is
-- the same people as before (B7's foundation_caller_is_office()), so every existing test passes
-- unchanged. Everything that changes these tables already calls customers_require_changer() (the
-- row rules on all three tables, customers_add_customer, customers_delete and both imports), so
-- this is the one place; customers_caller_can_change() answers the same question.
--
-- Refusal words, in this order:
--   1. a signed-in caller who isn't a person (agent mark): "A person has to do this." (audit C2)
--   2. without the permission: an office person switched off gets "You can't change customers.
--      Ask an admin to turn it on for you."; anyone else (a tech by default, nobody signed in)
--      keeps "Only an admin or office staff can change customers."
-- Our side (postgres, service_role) is not checked. Reading stays allowed.

create or replace function public.customers_caller_can_change()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_can('customers')
$$;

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
    if public.foundation_caller_is_office() then
      raise exception 'You can''t change customers. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only an admin or office staff can change customers.' using errcode = '42501';
  end if;
end
$$;

insert into public.module_versions (module, version) values ('customers', '0.3.0')
on conflict (module) do update set version = excluded.version, updated_at = now();