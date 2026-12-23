-- Slice 5.9 (Derek approved 2026-12-23; oversight/SPEC_DRAFT_5_9_names_and_overlap.md): names on
-- the schedule. A tech saw no name on other people's rows, because foundation_user_v1 shows a tech
-- only themselves. The names now come from foundation's foundation_person_name_v1: user_id and
-- full_name, the signed-in person's own shop, nothing else (no email, phone, role or status).
-- The three views keep their columns and order exactly (CONTRACTS: a view never changes shape);
-- only where person_name comes from changes. scheduling_work_order_v1's supervisor_name reads
-- scheduling_work_order_people_v1, so it gets the names too.
--
-- Reads: foundation_person_name_v1 (foundation; docs/DEPENDENCIES.md).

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
    where j.status in ('open', 'scheduled')) pr on true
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
    where j.status in ('open', 'scheduled', 'checked_out')) pr on true
  where a.client_id = (select public.foundation_current_client_id());

-- Who is on each work order; names from foundation_person_name_v1 (own shop, names only).
create or replace view public.scheduling_work_order_people_v1 with (security_invoker = true) as
  select p.work_order_id, p.user_id, u.full_name as person_name, p.role, p.assigned_by, p.assigned_at
  from public.work_order_people p
  left join public.foundation_person_name_v1 u on u.user_id = p.user_id
  where p.client_id = (select public.foundation_current_client_id());

update public.module_versions set version = '0.8.1', updated_at = now() where module = 'scheduling';