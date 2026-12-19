-- Phase 5 slice 5.1, step 3: jobs asks foundation's permissions (Derek, 2026-12-19; jobs SPEC
-- "Phase 5, slice 5.1: roles and switches"; oversight/SPEC_DRAFT_5_1_roles_switches.md).
--
-- Switched to foundation_caller_can('jobs'): adding and changing jobs and job types, and marking
-- someone else's job done. That is every place that asked jobs_caller_can_change() for those:
--   the row rules (jobs_require_changer: jobs, job types, their certifications, the next number),
--   jobs_cancel, jobs_save_job_type, and jobs_mark_done for a job that isn't the caller's own.
-- Switched to foundation_caller_can('see_others_time'): the read rule jobs_own_time (own time
-- entries always).
--
-- Switched to foundation_caller_can('schedule') or foundation_caller_can('jobs') (overseer,
-- 2026-12-19: scheduling found a tech switched on for 'schedule' refused when it books a job):
-- jobs_mark_scheduled, jobs_mark_unscheduled and jobs_mark_recalled, which scheduling's assign,
-- take-off and recall call. They ask jobs_caller_can_book(). jobs_cancel stays 'jobs' only.
--
-- Left on the office check, as the SPEC says ("Packets and the person check stay on the office
-- check"): jobs_own_packets (the packet read rule) and the Job page's Reviewed,
-- jobs_review_field_work, which now asks jobs_caller_is_office(), exactly the old
-- jobs_caller_can_change().
--
-- The four functions above are recreated from their latest versions with only that call changed.
--
-- The person check (outside audit C2) stays first everywhere: an hbs_agent token is refused,
-- "A person has to do this.", before any permission is asked.
--
-- With nobody's switches touched every answer is today's: the built-in defaults give office and
-- admin 'jobs' and 'see_others_time', and a tech neither.
--
-- Refusal words: a tech without the permission keeps today's sentence. An office person with it
-- turned off gets a new one that doesn't tell them only office staff can (they are office staff):
--   "You can't change jobs. Ask an admin to turn it on for you."
--   "You can't mark other people's jobs done. Ask an admin to turn it on for you."
--   "You can't change the schedule. Ask an admin to turn it on for you." (both 'schedule' and 'jobs' off)

-- ---------------------------------------------------------------------------------------------
-- 1. The checks
-- ---------------------------------------------------------------------------------------------

-- The old check, kept for the calls that stay on it: a person (C2), and admin or office.
create function public.jobs_caller_is_office()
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
revoke execute on function public.jobs_caller_is_office() from public, anon, authenticated, service_role;
grant execute on function public.jobs_caller_is_office() to anon, authenticated, service_role;

-- May the caller add and change jobs and job types? A person (C2), with the 'jobs' permission.
-- Never raises for a plain no: jobs_mark_done still lets the assigned person through.
create function public.jobs_caller_has_jobs()
returns boolean
language plpgsql
stable
set search_path = ''
as $$
begin
  if coalesce(auth.jwt() ->> 'role', '') = 'authenticated' and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  return public.foundation_caller_can('jobs');
end
$$;
revoke execute on function public.jobs_caller_has_jobs() from public, anon, authenticated, service_role;
grant execute on function public.jobs_caller_has_jobs() to anon, authenticated, service_role;

-- May the caller book work: scheduling's assign, take-off and recall calls (overseer 2026-12-19:
-- scheduling found a tech switched on for 'schedule' refused here). A person (C2), with
-- 'schedule' or 'jobs'. A no for an office person with both switched off is refused here, in
-- their words; any other no returns false and the caller keeps today's sentence.
create function public.jobs_caller_can_book()
returns boolean
language plpgsql
stable
set search_path = ''
as $$
begin
  if coalesce(auth.jwt() ->> 'role', '') = 'authenticated' and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  if public.foundation_caller_can('schedule') or public.foundation_caller_can('jobs') then
    return true;
  end if;
  if public.foundation_caller_is_office() then
    raise exception 'You can''t change the schedule. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  return false;
end
$$;
revoke execute on function public.jobs_caller_can_book() from public, anon, authenticated, service_role;
grant execute on function public.jobs_caller_can_book() to anon, authenticated, service_role;

-- Same name and arguments as before, so the row rules, jobs_cancel and jobs_save_job_type change
-- with it. A no for an office person with 'jobs' turned off is refused here, in their words; any
-- other no returns false and the caller keeps today's sentence.
create or replace function public.jobs_caller_can_change()
returns boolean
language plpgsql
stable
set search_path = ''
as $$
begin
  if public.jobs_caller_has_jobs() then
    return true;
  end if;
  if public.foundation_caller_is_office() then
    raise exception 'You can''t change jobs. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  return false;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 2. Mark done: someone else's job asks 'jobs' (latest: 20261212201500_jobs_day_limit.sql)
-- ---------------------------------------------------------------------------------------------

create or replace function public.jobs_mark_done(job_id uuid, done_on date, labour_minutes integer, note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  j        public.jobs;
  who      uuid;
  who_name text;
  words    text[];
  inactive boolean;
begin
  if me is null then
    raise exception 'Only the person assigned, an admin or office staff can mark this job done.' using errcode = '42501';
  end if;
  j := public.jobs_open_or_scheduled(jobs_mark_done.job_id);
  select a.user_id, a.person_name into who, who_name from public.scheduling_assignment_v1 a where a.job_id = j.id;
  if not public.jobs_caller_has_jobs()
     and (who is null or who is distinct from auth.uid()
          or not exists (select 1 from public.users u
                         where u.id = auth.uid() and u.client_id = me and u.status = 'active')) then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t mark other people''s jobs done. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only the person assigned, an admin or office staff can mark this job done.' using errcode = '42501';
  end if;
  if j.status <> 'scheduled' or who is null then
    raise exception 'Schedule this job before marking it done.' using errcode = '23514';
  end if;
  if jobs_mark_done.done_on is null then
    raise exception 'Choose the done date.' using errcode = '23514';
  end if;
  -- The business named: inside this security definer function current_user is postgres, which
  -- foundation_client_today() treats as our side and refuses (found by scheduling, 2026-12-06).
  if jobs_mark_done.done_on > public.foundation_client_today(me) then
    raise exception 'The done date can''t be in the future.' using errcode = '23514';
  end if;
  if jobs_mark_done.labour_minutes is null or jobs_mark_done.labour_minutes < 0 then
    raise exception 'Add the time worked.' using errcode = '23514';
  end if;
  -- At most 24 hours for the person on the done day, with the work that already landed (E3).
  if public.jobs_day_minutes(me, who, jobs_mark_done.done_on, '{}') + jobs_mark_done.labour_minutes > 1440 then
    raise exception '%', public.jobs_day_words(who_name, jobs_mark_done.done_on) using errcode = '23514';
  end if;

  select array_agg(public.jobs_problem_words(p.kind_name, p.problem, p.expires_on, p.valid_from) order by p.kind_name)
           filter (where p.problem not in ('not_active', 'not_assigned')),
         bool_or(p.problem = 'not_active')
    into words, inactive
  from public.scheduling_check_assignment(j.id, jobs_mark_done.done_on) p;
  if exists (select 1 from public.scheduling_check_assignment(j.id, jobs_mark_done.done_on) p
             where p.problem = 'not_assigned') then
    raise exception 'Schedule this job before marking it done.' using errcode = '23514';
  end if;
  if inactive then
    raise exception '% isn''t an active member of this business. This job can''t be marked done for that day.',
      who_name using errcode = '23514';
  end if;
  if words is not null then
    raise exception '%''s %. This job can''t be marked done for that day.', who_name,
      case when cardinality(words) = 1 then words[1]
           else array_to_string(words[1:cardinality(words) - 1], ', ') || ' and ' || words[cardinality(words)] end
      using errcode = '23514';
  end if;

  update public.jobs x
  set status = 'done', done_on = jobs_mark_done.done_on, labour_minutes = jobs_mark_done.labour_minutes,
      done_note = nullif(btrim(jobs_mark_done.note), ''), done_by = who
  where x.id = j.id;
end
$$;
revoke execute on function public.jobs_mark_done(uuid, date, integer, text) from public, anon, service_role;
grant execute on function public.jobs_mark_done(uuid, date, integer, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. Scheduling's calls ('schedule' or 'jobs') and Reviewed (the office check)
-- ---------------------------------------------------------------------------------------------

-- Latest: 20261207300200_jobs_slice_h.sql
create or replace function public.jobs_mark_scheduled(job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  j   public.jobs;
  day date;
begin
  if public.foundation_current_client_id() is null or not public.jobs_caller_can_book() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  j := public.jobs_open_or_scheduled(jobs_mark_scheduled.job_id);
  select a.work_on into day from public.scheduling_assignment_v1 a where a.job_id = j.id;
  if day is null or exists (select 1 from public.scheduling_check_assignment(j.id, day)) then
    raise exception 'This job has no valid assignment, so it can''t be scheduled.' using errcode = '23514';
  end if;
  if j.status = 'open' then
    update public.jobs x set status = 'scheduled' where x.id = j.id;
  end if;
end
$$;
revoke execute on function public.jobs_mark_scheduled(uuid) from public, anon, service_role;
grant execute on function public.jobs_mark_scheduled(uuid) to authenticated;

-- Latest: 20261207300200_jobs_slice_h.sql
create or replace function public.jobs_mark_unscheduled(job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  j public.jobs;
begin
  if public.foundation_current_client_id() is null or not public.jobs_caller_can_book() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  j := public.jobs_open_or_scheduled(jobs_mark_unscheduled.job_id);
  if exists (select 1 from public.scheduling_assignment_v1 a where a.job_id = j.id) then
    raise exception 'Take the job off the schedule first.' using errcode = '23514';
  end if;
  if j.status = 'scheduled' then
    update public.jobs x set status = 'open' where x.id = j.id;
  end if;
end
$$;
revoke execute on function public.jobs_mark_unscheduled(uuid) from public, anon, service_role;
grant execute on function public.jobs_mark_unscheduled(uuid) to authenticated;

-- Latest: 20261209300100_jobs_recall_reason.sql
create or replace function public.jobs_mark_recalled(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  why text := nullif(btrim(coalesce(jobs_mark_recalled.reason, '')), '');
  j   public.jobs;
  co  public.job_checkouts;
begin
  if me is null or not public.jobs_caller_can_book() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  if why is null then
    raise exception 'Say why you''re recalling it.' using errcode = '23514';
  end if;
  select * into j from public.jobs x where x.id = jobs_mark_recalled.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into co from public.job_checkouts c where c.job_id = j.id and c.state = 'out' for update;
  if not found then
    raise exception 'This job isn''t out on a tablet.' using errcode = '23514';
  end if;
  update public.job_checkouts c
  set state = 'recalled', recalled_at = now(), recalled_by = auth.uid(), recall_reason = why
  where c.id = co.id;
  if j.status = 'checked_out' then
    update public.jobs x set status = 'scheduled' where x.id = j.id;
  end if;
end
$$;
revoke execute on function public.jobs_mark_recalled(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_mark_recalled(uuid, text) to authenticated;

-- Latest: 20261209300000_jobs_phase2.sql
create or replace function public.jobs_review_field_work(checkin_id uuid, note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  ci public.job_checkins;
begin
  if me is null or not public.jobs_caller_is_office() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  select * into ci from public.job_checkins x where x.id = jobs_review_field_work.checkin_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if ci.outcome <> 'needs_review' then
    raise exception 'This check-in doesn''t need review.' using errcode = '23514';
  end if;
  if ci.reviewed_at is not null then
    raise exception 'This check-in is already reviewed.' using errcode = '23514';
  end if;
  update public.job_checkins x
  set reviewed_by = auth.uid(), reviewed_at = now(), review_note = nullif(btrim(jobs_review_field_work.note), '')
  where x.id = ci.id;
end
$$;
revoke execute on function public.jobs_review_field_work(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_review_field_work(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Reading other people's time: 'see_others_time' (own time always)
-- ---------------------------------------------------------------------------------------------

alter policy jobs_own_time on public.job_time_entries
  using (user_id = (select auth.uid()) or (select public.foundation_caller_can('see_others_time')));

-- ---------------------------------------------------------------------------------------------
-- 5. Version
-- ---------------------------------------------------------------------------------------------

insert into public.module_versions (module, version) values ('jobs', '0.6.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
