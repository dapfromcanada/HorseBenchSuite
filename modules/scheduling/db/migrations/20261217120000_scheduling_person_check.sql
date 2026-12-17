-- A person approves (outside audit C2; Derek, 2026-12-12; foundation SPEC "A person approves").
--
-- Every schedule change goes through scheduling_caller_can_change(), first thing:
-- scheduling_assign (assign and move), scheduling_unassign, scheduling_cancel_job and
-- scheduling_recall. It now first asks foundation whether the caller is a person: a signed-in
-- token with the hbs_agent mark (top level or in app_metadata) is refused here, "A person has to do
-- this.", before scheduling looks at the job or checks anything else, and before it calls jobs.
-- Until now an agent was stopped only later, by jobs' own check inside jobs_mark_scheduled /
-- _unscheduled / jobs_mark_recalled, after scheduling's own refusals had already told it about the
-- job. Same name and arguments, so nothing that calls it changes.
--
-- Only signed-in tokens are checked (role 'authenticated'): anon and our side keep their answers.
-- Reading (the views, who can do a job) doesn't use this check and stays allowed.

create or replace function public.scheduling_caller_can_change()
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

update public.module_versions set version = '0.3.0', updated_at = now() where module = 'scheduling';
