-- Roles and switches (Phase 5 slice 5.1, step 3; approved by Derek 2026-12-19; SPEC "Phase 5,
-- slice 5.1: roles and switches"; the overseer's answers of 2026-12-19, DECISIONS).
--
-- 1. Assigning, moving (and taking off) and recalling ask foundation_caller_can('schedule')
--    ("Assign people, move and recall work") instead of "is this an admin or office person?".
--    They go through scheduling_caller_can_change(), first thing: scheduling_assign (assign and
--    move), scheduling_unassign and scheduling_recall. Jobs' booking functions they call
--    (jobs_mark_scheduled, _unscheduled, jobs_mark_recalled) accept 'schedule' too.
-- 2. Cancelling stays on the office check: jobs_cancel needs 'jobs', so 'schedule' alone can't
--    cancel. scheduling_cancel_job now asks scheduling_caller_can_cancel(): the person check, then
--    foundation_caller_is_office(), exactly today's answer. Its body is otherwise unchanged.
--
-- The person check stays first in both: a token with the hbs_agent mark is still refused "A person
-- has to do this." before anything else.
--
-- Refusal words, in this order: "A person has to do this."; then, for someone without 'schedule':
-- an office person switched off gets "You can't change the schedule. Ask an admin to turn it on for
-- you." (approved by the overseer, the same as ai's); anyone else keeps "Only an admin or office
-- staff can change the schedule." (a tech by default, as before; raised by the writers).
--
-- With nobody's switches touched nothing changes: admin and office have 'schedule' by default, a
-- tech doesn't. Same names and arguments, so nothing that calls them changes. Reading (the views,
-- who can do a job) uses neither check.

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
  if public.foundation_caller_can('schedule') then
    return true;
  end if;
  if public.foundation_caller_is_office() then
    raise exception 'You can''t change the schedule. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  return false;
end
$$;

create function public.scheduling_caller_can_cancel()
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

revoke execute on function public.scheduling_caller_can_cancel() from public, anon;
grant execute on function public.scheduling_caller_can_cancel() to authenticated, service_role;

create or replace function public.scheduling_cancel_job(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  j   public.jobs;
  out text;
begin
  if me is null or not public.scheduling_caller_can_cancel() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = scheduling_cancel_job.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
  end if;
  out := public.scheduling_out_sentence(j.id);
  if out is not null then
    raise exception '%', out using errcode = '23514';
  end if;
  delete from public.assignments a where a.job_id = j.id and a.client_id = me;
  if j.status = 'scheduled' then
    perform public.jobs_mark_unscheduled(j.id);
  end if;
  perform public.jobs_cancel(j.id, scheduling_cancel_job.reason);
end
$$;

update public.module_versions set version = '0.4.0', updated_at = now() where module = 'scheduling';
