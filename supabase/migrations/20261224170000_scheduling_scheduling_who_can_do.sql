-- The Schedule form's part of Derek's D5 (2026-12-24, outside audit): who can do a job, without
-- saying why. Goes with people's 20261224150500 (reading other people's certifications needs the
-- certifications permission). Without this, a person who may schedule but has that permission off
-- would see everyone as "missing" a certification: a false warning.
--
-- Changes (same names, arguments and columns):
--   scheduling_people_for_job    now security definer, so can_do is the true answer for everyone it
--                                lists. Who it lists: everyone, for someone with the schedule
--                                permission, or office with the certifications permission; anyone
--                                else only themself. reason: for an admin, someone with the
--                                certifications permission, and the person about themself. For
--                                others it is null, except "not an active member of this
--                                business", which is no certification. The kinds come from the job,
--                                never from the caller, so nobody can ask about one at a time.
--   scheduling_who_can_do        unchanged code; it reads the function above, so it (and ai's
--                                Suggest techs) gets the true answer too.
--   scheduling_assignment_v1, _v2  problems: a tech with the certifications permission now sees
--                                other people's as well (people's row rule lets them read the
--                                rows, so no false "missing" any more).
--   module_versions scheduling 0.9.1
-- Unchanged on purpose: scheduling_check_assignment still answers with the caller's rights. No
-- screen calls it; jobs calls it from inside its own security definer functions, where the answer
-- is true.

create or replace function public.scheduling_people_for_job(job_id uuid, on_day date)
returns table (user_id uuid, person_name text, role text, can_do boolean, reason text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  viewer   uuid := auth.uid();
  sees_why boolean := public.foundation_caller_can('certifications');
  sees_all boolean := public.foundation_caller_can('schedule')
                      or (public.foundation_caller_can('certifications') and public.foundation_caller_is_office());
  kinds    uuid[];
begin
  if me is null then
    raise exception 'Sign in to check the schedule.' using errcode = '42501';
  end if;
  if on_day is null then
    raise exception 'Choose a day.' using errcode = '22004';
  end if;
  select t.required_kind_ids into kinds
  from public.jobs j join public.jobs_job_type_v1 t on t.id = j.job_type_id
  where j.id = scheduling_people_for_job.job_id and j.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;

  return query
    select u.id, u.full_name, u.role, r.reason is null,
           case when sees_why or u.id = viewer or u.status <> 'active' then r.reason end
    from public.users u
    cross join lateral (
      select string_agg(p.message, '; ' order by p.problem <> 'not_active', p.kind_name) as reason
      from public.scheduling_cert_problems(u.id, kinds, on_day) p) r
    where u.client_id = me and u.status in ('active', 'invited', 'disabled')
      and (sees_all or u.id = viewer)
    order by r.reason is not null, u.full_name;
end
$$;
create or replace view public.scheduling_assignment_v1 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id
  from public.assignments a
  cross join lateral (
    select j.number, j.status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id
    from public.jobs_job_v1 j
    where j.id = a.job_id
    offset 0) j
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_person_name_v1 u on u.user_id = a.user_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled')
      and ((select current_user) not in ('anon', 'authenticated') or (select public.foundation_caller_can('certifications'))
           or a.user_id = (select auth.uid()))) pr on true
  where a.client_id = (select public.foundation_current_client_id());

create or replace view public.scheduling_assignment_v2 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id,
         co.job_id is not null as checked_out, co.user_id as checked_out_by, co.person_name as checked_out_by_name
  from public.assignments a
  cross join lateral (
    select j.number, j.status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id
    from public.jobs_job_v1 j
    where j.id = a.job_id
    offset 0) j
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_person_name_v1 u on u.user_id = a.user_id
  left join public.jobs_checkout_v1 co on co.job_id = a.job_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled', 'checked_out')
      and ((select current_user) not in ('anon', 'authenticated') or (select public.foundation_caller_can('certifications'))
           or a.user_id = (select auth.uid()))) pr on true
  where a.client_id = (select public.foundation_current_client_id());

update public.module_versions set version = '0.9.1', updated_at = now() where module = 'scheduling';
