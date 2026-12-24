-- Overseer, 2026-12-23 (full run 57, menu-prices.spec.ts): Tom's "My schedule" stayed on
-- "Loading…" past 5 s. Tom's week (scheduling_work_order_v1) reads jobs' work_order_v1, which
-- left-joins scheduling_assignment_v1 once per work order. Without planner statistics (a new shop,
-- and every test run right after a reset) the planner put the business's jobs first inside this
-- view and looked up each one's assignment: every job, for every work order (352 x 360 = 126,720
-- lookups on the seed; 220 ms, against 7 ms once ANALYZE has run), growing with jobs times work
-- orders.
-- Now each view starts from the assignment and reads its one job by key (jobs' primary key, behind
-- "offset 0" so the planner can't turn it back into a walk over every job), whatever the
-- statistics say. Same columns, same rows, same rules (0feb806's certification rule unchanged).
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
      and ((select current_user) not in ('anon', 'authenticated') or (select public.foundation_caller_is_office())
           or a.user_id = (select auth.uid()))) pr on true
  where a.client_id = (select public.foundation_current_client_id());

update public.module_versions set version = '0.8.3', updated_at = now() where module = 'scheduling';
