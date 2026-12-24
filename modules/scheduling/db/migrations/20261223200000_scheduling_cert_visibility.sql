-- Slice 5.9 meets jobs (overseer, 2026-12-23): problems only where the viewer may read them.
-- people's rule (C3, people_own_only): a tech reads only their own certifications (and user row);
-- admin and office read everyone's. For anyone else people_missing_certifications says "missing" or
-- "not an active member" on purpose, never "certified". Since 5.9 a tech sees names on these views,
-- and jobs showed those fail-safe answers as a red Problem on other people's jobs (Tom on Aaron's
-- 1353). Now scheduling_assignment_v1 and v2 work out problems only when the viewer is office or
-- admin, the person themselves, or our side (any role other than anon and authenticated, as
-- people's row rule applies only to those two); otherwise '{}'. Same columns.
-- Unchanged on purpose: scheduling_check_assignment and scheduling_assign (they block or send work
-- to review), scheduling_people_for_job and scheduling_who_can_do (fail-safe: never "can do"
-- wrongly), and scheduling_work_order_warnings (security definer; since 5.2 it shows the crew's
-- certification warnings to everyone in the business).
create or replace view public.scheduling_assignment_v1 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id
  from public.assignments a
  join public.jobs_job_v1 j on j.id = a.job_id
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_person_name_v1 u on u.user_id = a.user_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled')
      and ((select current_user) not in ('anon', 'authenticated') or (select public.foundation_caller_is_office())
           or a.user_id = (select auth.uid()))) pr on true
  where a.client_id = (select public.foundation_current_client_id());

create or replace view public.scheduling_assignment_v2 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id,
         co.job_id is not null as checked_out, co.user_id as checked_out_by, co.person_name as checked_out_by_name
  from public.assignments a
  join public.jobs_job_v1 j on j.id = a.job_id
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_person_name_v1 u on u.user_id = a.user_id
  left join public.jobs_checkout_v1 co on co.job_id = a.job_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled', 'checked_out')
      and ((select current_user) not in ('anon', 'authenticated') or (select public.foundation_caller_is_office())
           or a.user_id = (select auth.uid()))) pr on true
  where a.client_id = (select public.foundation_current_client_id());

update public.module_versions set version = '0.8.2', updated_at = now() where module = 'scheduling';
