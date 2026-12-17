-- Nobody adds, changes or removes their own certification, except an Admin who is the only active
-- person in the business (a solo shop). Derek, exploratory pass E1 (2026-12-12): "Only a solo
-- shop's admin". The click-through showed Priya (office) adding a Forklift for herself; it saved
-- as Valid.
--
-- A second row trigger on person_certifications. Its name sorts after
-- people_person_certifications_rules, so a tech still gets "Only an admin or office staff can
-- change certifications." first, and the date checks come before this one. App users only; our
-- side (seed, scripts) is not a person certifying themselves.
-- "Own" is the row's person before or after the change: moving someone else's row onto yourself
-- is entering your own certification too.

-- True when the caller is an Admin and the only active person in their business. Security
-- definer so the count sees every person in the business, whatever the caller may read.
create function public.people_caller_is_solo_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_is_admin()
     and (select count(*) from public.users u
          where u.client_id = public.foundation_current_client_id()
            and u.status = 'active') = 1
$$;

revoke execute on function public.people_caller_is_solo_admin() from public;
grant execute on function public.people_caller_is_solo_admin() to anon, authenticated, service_role;

create function public.people_no_self_certify()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated')
     and auth.uid() is not null
     and ((tg_op in ('UPDATE', 'DELETE') and old.user_id = auth.uid())
          or (tg_op in ('INSERT', 'UPDATE') and new.user_id = auth.uid()))
     and not public.people_caller_is_solo_admin() then
    raise exception 'You can''t enter your own certification. Ask another Admin or office person.'
      using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;

revoke execute on function public.people_no_self_certify() from public, anon, authenticated, service_role;

create trigger people_self_certify
  before insert or update or delete on public.person_certifications
  for each row execute function public.people_no_self_certify();

update public.module_versions set version = '0.5.0', updated_at = now() where module = 'people';
