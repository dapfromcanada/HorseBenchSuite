-- A person approves (outside audit C2; Derek, 2026-12-12; foundation SPEC "A person approves").
--
-- Every jobs change that needs an admin or office person goes through jobs_caller_can_change():
-- the row rules (jobs_require_changer: jobs, job types, their certifications, the next number),
-- jobs_cancel, jobs_save_job_type, jobs_mark_scheduled, jobs_mark_unscheduled, jobs_mark_done
-- (before it looks at the assigned person, so a tech's own Mark done counts too),
-- jobs_mark_recalled and jobs_review_field_work. It now first asks foundation whether the caller is
-- a person: a signed-in token with the hbs_agent mark is refused here, "A person has to do this.",
-- before anything changes. Same name and arguments, so nothing that calls it changes.
--
-- Only signed-in tokens are checked (role 'authenticated'): anon and our side keep their answers.
-- The tablet's check-out and check-in don't use this check and stay as they are (the tech
-- themself).

create or replace function public.jobs_caller_can_change()
returns boolean
language plpgsql
stable
set search_path = ''
as $$
begin
  if coalesce(auth.jwt() ->> 'role', '') = 'authenticated' and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  return public.foundation_caller_is_office();
end
$$;
