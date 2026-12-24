-- An admin may enter, change and remove their own certifications at any time, whoever else is in
-- the business (Derek, 2026-12-24, outside audit D9: "Admin is god"). This replaces the 2026-12-12
-- rule (E1, 20261216120300_people_no_self_certify.sql), which let an admin do it only while they
-- were the only active person, and so could be slipped by inviting or turning off the others.
--
-- Unchanged: everyone else is refused for themselves (office, and a tech switched on for
-- `certifications`), with the same words; an agent is refused first by people_check_cert_writer()
-- ("A person has to do this."), an admin's token included; every change is in the audit log.
--
-- people_caller_is_solo_admin() is no longer used here. It stays (add-only; foundation's
-- definer_anon.sql lists it).

create or replace function public.people_no_self_certify()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated')
     and auth.uid() is not null
     and ((tg_op in ('UPDATE', 'DELETE') and old.user_id = auth.uid())
          or (tg_op in ('INSERT', 'UPDATE') and new.user_id = auth.uid()))
     and not public.foundation_caller_is_admin() then
    raise exception 'You can''t enter your own certification. Ask another Admin or office person.'
      using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;

update public.module_versions set version = '0.6.1', updated_at = now() where module = 'people';