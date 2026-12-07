-- scheduling, Phase 2, slice (i): recall, and "out means frozen" (modules/scheduling/SPEC.md,
-- Phase 2 part, approved by Derek 2026-12-07).
--
-- Why: while a job is out on a tablet, changing its schedule could land the tablet's work on a
-- job given to someone else. So the schedule is frozen while the job is out, and the office takes
-- it back first with a recall (a reason required). The tablet's later work is kept and flagged by
-- jobs, never lost.
--
-- Adds / changes (add-only for tables; functions replaced with the same signatures):
--   scheduling_recall(job_id, reason)               new
--   scheduling_out_sentence(job_id)                 new helper: the "Recall it first" sentence, or null
--   scheduling_assign / _unassign / _cancel_job     refuse a checked_out job with that sentence
--   scheduling_assignment_v2                        new: v1's columns, then checked_out,
--                                                   checked_out_by, checked_out_by_name; problems
--                                                   also computed for checked_out jobs. v1 unchanged
--   module_versions scheduling 0.2.0
--
-- Depends on jobs Phase 2 (slice i): jobs_checkout_v1 (read by the view, so it must exist before
-- this migration), jobs_mark_recalled (plpgsql), and the job status checked_out.

-- ---------------------------------------------------------------------------------------------
-- 1. Out means frozen
-- ---------------------------------------------------------------------------------------------

-- "This job is out on Tom Kowalczyk's tablet. Recall it first." when the job is checked out,
-- else null. The tablet's owner comes from jobs' check-out (who took it); if that row can't be
-- read, the assigned person (the only one who can take it out).
create function public.scheduling_out_sentence(job_id uuid)
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  me     uuid := public.foundation_current_client_id();
  status text;
  owner  text;
begin
  select j.status into status from public.jobs j
  where j.id = scheduling_out_sentence.job_id and j.client_id = me;
  if status is distinct from 'checked_out' then
    return null;
  end if;
  select c.person_name into owner from public.jobs_checkout_v1 c where c.job_id = scheduling_out_sentence.job_id;
  if owner is null then
    select u.full_name into owner
    from public.assignments a join public.users u on u.id = a.user_id
    where a.job_id = scheduling_out_sentence.job_id and a.client_id = me;
  end if;
  return format('This job is out on %s''s tablet. Recall it first.', coalesce(owner, 'the assigned person'));
end
$$;

revoke execute on function public.scheduling_out_sentence(uuid) from public, anon;
grant execute on function public.scheduling_out_sentence(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Recall
-- ---------------------------------------------------------------------------------------------

-- The office takes back a job that is out on a tablet: jobs_mark_recalled sets the check-out
-- recalled (with the reason, for the tablet's next sync) and the job back to scheduled; the
-- assignment stays (same person and day). Security definer like the other writers: it checks the
-- caller itself (auth.uid()).
create function public.scheduling_recall(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  j   public.jobs;
  why text := nullif(btrim(scheduling_recall.reason), '');
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = scheduling_recall.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status <> 'checked_out' then
    raise exception 'This job isn''t out on a tablet.' using errcode = '23514';
  end if;
  if why is null then
    raise exception 'Say why you''re recalling it.' using errcode = '23514';
  end if;
  perform public.jobs_mark_recalled(j.id, why);
end
$$;

revoke execute on function public.scheduling_recall(uuid, text) from public, anon, service_role;
grant execute on function public.scheduling_recall(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. The writers refuse a job that is out (bodies as in 20261207400000, plus the out check)
-- ---------------------------------------------------------------------------------------------

create or replace function public.scheduling_assign(job_id uuid, user_id uuid, work_on date,
                                                    start_time time default null, expected_minutes integer default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  j        public.jobs;
  person   public.users;
  kinds    uuid[];
  problems text[] := '{}';
  sentence text;
  saved    uuid;
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;

  -- Lock the job: two office people saving at once queue here.
  select * into j from public.jobs x where x.id = scheduling_assign.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be scheduled.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be scheduled.' using errcode = '23514';
  end if;
  sentence := public.scheduling_out_sentence(j.id);
  if sentence is not null then
    raise exception '%', sentence using errcode = '23514';
  end if;

  if scheduling_assign.work_on is null then
    problems := problems || 'Choose a day.'::text;
  -- The shop's date for this business. Named explicitly: inside this security definer function
  -- foundation counts the caller as our side, which the no-argument form refuses.
  elsif scheduling_assign.work_on < public.foundation_client_today(me) then
    problems := problems || 'Choose today or a later day.'::text;
  end if;
  if scheduling_assign.expected_minutes < 0 then
    problems := problems || 'The expected time can''t be less than 0.'::text;
  end if;

  if scheduling_assign.user_id is null then
    problems := problems || 'Choose a person.'::text;
  else
    select * into person from public.users u where u.id = scheduling_assign.user_id and u.client_id = me;
    if not found then
      problems := problems || 'This person can''t be scheduled.'::text;  -- never another business's name
    elsif person.status <> 'active' then
      problems := problems || format('%s can''t be scheduled: not an active member of this business.', person.full_name);
    elsif scheduling_assign.work_on is not null then
      select t.required_kind_ids into kinds from public.jobs_job_type_v1 t where t.id = j.job_type_id;
      sentence := public.scheduling_cert_sentence(person.full_name, person.id, coalesce(kinds, '{}'),
                                                  scheduling_assign.work_on);
      if sentence is not null then
        problems := problems || sentence;
      end if;
    end if;
  end if;

  if cardinality(problems) > 0 then
    raise exception '%', array_to_string(problems, ' ') using errcode = '23514';
  end if;

  update public.assignments a
  set user_id = scheduling_assign.user_id, work_on = scheduling_assign.work_on,
      start_time = scheduling_assign.start_time, expected_minutes = scheduling_assign.expected_minutes,
      assigned_by = auth.uid()
  where a.job_id = j.id
  returning a.id into saved;
  if saved is null then
    insert into public.assignments (client_id, job_id, user_id, work_on, start_time, expected_minutes, assigned_by)
    values (me, j.id, scheduling_assign.user_id, scheduling_assign.work_on, scheduling_assign.start_time,
            scheduling_assign.expected_minutes, auth.uid())
    returning id into saved;
  end if;

  -- open -> scheduled; on a move (already scheduled) jobs only re-checks: a backstop.
  perform public.jobs_mark_scheduled(j.id);
  return saved;
end
$$;

create or replace function public.scheduling_unassign(job_id uuid)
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
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = scheduling_unassign.job_id and x.client_id = me for update;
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
  if not found then
    raise exception 'This job isn''t on the schedule.' using errcode = '23514';
  end if;
  if j.status = 'scheduled' then
    perform public.jobs_mark_unscheduled(j.id);
  end if;
end
$$;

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
  if me is null or not public.scheduling_caller_can_change() then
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

-- ---------------------------------------------------------------------------------------------
-- 4. The view: is it out, and on whose tablet. A new view, scheduling_assignment_v2: v1 stays
--    exactly as it is, because jobs reads it (CONTRACTS: a view never changes shape once used).
--    v2 = v1's columns, then checked_out, checked_out_by, checked_out_by_name; problems also
--    shown for checked-out jobs.
-- ---------------------------------------------------------------------------------------------

create view public.scheduling_assignment_v2 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id,
         co.job_id is not null as checked_out, co.user_id as checked_out_by, co.person_name as checked_out_by_name
  from public.assignments a
  join public.jobs_job_v1 j on j.id = a.job_id
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_user_v1 u on u.id = a.user_id
  left join public.jobs_checkout_v1 co on co.job_id = a.job_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled', 'checked_out')) pr on true
  where a.client_id = (select public.foundation_current_client_id());

revoke all on public.scheduling_assignment_v2 from public, anon, authenticated, service_role;
grant select on public.scheduling_assignment_v2 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.2.0', updated_at = now() where module = 'scheduling';
