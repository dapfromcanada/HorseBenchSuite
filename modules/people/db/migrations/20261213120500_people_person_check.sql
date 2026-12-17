-- A person makes every people change (Derek, 2026-12-12, outside audit C2; foundation SPEC "A person
-- approves"). Agents propose; people approve anything touching certifications.
--
-- people_check_app_writer() is the one write check every people table's row trigger runs first:
-- certification_kinds (add, change, archive, delete), person_certifications (add, change, remove)
-- and people_settings (the "we don't track certifications" choice, which turns the check off for
-- the business, so it counts as a certification change too). It now also requires
-- foundation_caller_is_person(): a signed-in person whose token carries no hbs_agent mark.
-- An agent gets "A person has to do this." (until Phase 4 has a suggestions list).
-- Order: module off, then who (admin or office), then person; so a tech still gets "Only an admin
-- or office staff can change certifications." Our side (no app role) is not checked, as before.

create or replace function public.people_check_app_writer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    -- Nobody signed in (or no business): not "turned off", just not allowed.
    if public.foundation_current_client_id() is not null
       and not public.foundation_module_is_on('people') then
      raise exception 'People isn''t turned on for this business.' using errcode = '42501';
    end if;
    if not public.people_caller_can_edit() then
      raise exception 'Only an admin or office staff can change certifications.' using errcode = '42501';
    end if;
    if not public.foundation_caller_is_person() then
      raise exception 'A person has to do this.' using errcode = '42501';
    end if;
  end if;
end
$$;

update public.module_versions set version = '0.4.0', updated_at = now() where module = 'people';
