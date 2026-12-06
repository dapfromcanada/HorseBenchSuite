-- jobs, Phase 1, slice (h): mark scheduled, unscheduled and done (modules/jobs/SPEC.md).
--
-- Adds (add-only):
--   jobs_mark_scheduled(job_id)     open -> scheduled (a scheduled job: checks only, for a move)
--   jobs_mark_unscheduled(job_id)   scheduled -> open (an open job: nothing)
--   jobs_mark_done(job_id, done_on, labour_minutes, note)   scheduled -> done
--   module_versions jobs 0.2.0
--
-- The seam with scheduling (agreed by mail, 2026-12-06-jobs-seam-proposal.md): scheduling's
-- scheduling_assign / scheduling_unassign call the first two; mark done calls scheduling's
-- scheduling_check_assignment(job_id, on_day) and reads scheduling_assignment_v1. The check returns
-- people's four columns (kind_id, kind_name, problem, expires_on), then valid_from, user_id,
-- person_name, message; this file reads them by name. Every one of those calls is inside a
-- plpgsql body, which Postgres looks up when it runs, not when it's created, so this migration
-- doesn't need scheduling's to exist first (nor the other way round).
--
-- "Today" is the shop's own date, foundation_client_today(client_id) (finding #54), never current_date.
--
-- All three are security definer, like jobs_cancel: they check the caller themselves (who, own
-- business, the move), then change the row as our side, which jobs_rules allows. The audit row
-- still names the caller (auth.uid()).

insert into public.module_versions (module, version) values ('jobs', '0.2.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();

-- The job, locked, if it's the caller's business's; refuses done and cancelled jobs.
create function public.jobs_open_or_scheduled(job_id uuid)
returns public.jobs
language plpgsql
set search_path = ''
as $$
declare
  j public.jobs;
begin
  select * into j from public.jobs x
  where x.id = jobs_open_or_scheduled.job_id and x.client_id = public.foundation_current_client_id()
  for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
  end if;
  return j;
end
$$;
revoke execute on function public.jobs_open_or_scheduled(uuid) from public, anon, authenticated, service_role;

-- open -> scheduled. Called by scheduling_assign after it saved (or moved) the assignment. The
-- backstop: the job must have an assignment in scheduling's view, and scheduling's check for its
-- day must find no problem.
create function public.jobs_mark_scheduled(job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  j   public.jobs;
  day date;
begin
  if public.foundation_current_client_id() is null or not public.jobs_caller_can_change() then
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

-- scheduled -> open. Called by scheduling_unassign after it removed the assignment.
create function public.jobs_mark_unscheduled(job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  j public.jobs;
begin
  if public.foundation_current_client_id() is null or not public.jobs_caller_can_change() then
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

-- One certification problem, as words after "<person>'s " (the SPEC gives the expired one).
create function public.jobs_problem_words(kind_name text, problem text, expires_on date, valid_from date)
returns text
language sql
immutable
set search_path = ''
as $$
  select case problem
    when 'expired'       then kind_name || ' expired on ' || to_char(expires_on, 'Mon FMDD, YYYY')
    when 'not_yet_valid' then kind_name || ' isn''t valid until ' || coalesce(to_char(valid_from, 'Mon FMDD, YYYY'), 'later')
    when 'archived'      then kind_name || ' is archived'
    else                      kind_name || ' is missing'
  end
$$;
revoke execute on function public.jobs_problem_words(text, text, date, date) from public, anon, authenticated, service_role;

-- scheduled -> done, from the Mark done form. Checks, in the form's order: who; the job (ours, not
-- done or cancelled, scheduled); the done date (given, not after the shop's today); the time
-- worked; then scheduling's check for the assigned person on the done date, every problem named.
create function public.jobs_mark_done(job_id uuid, done_on date, labour_minutes integer, note text)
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
  if not public.jobs_caller_can_change()
     and (who is null or who is distinct from auth.uid()
          or not exists (select 1 from public.users u
                         where u.id = auth.uid() and u.client_id = me and u.status = 'active')) then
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
