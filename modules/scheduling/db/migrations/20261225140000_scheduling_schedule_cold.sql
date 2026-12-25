-- Audit D8 (2026-12-25): "My schedule" stayed on "Loading..." for 13 to 19 seconds.
--
-- Why: on a database with no table statistics yet (the first minute after a reset, a restore or a
-- new shop's first load) Postgres takes every table for about one row. The API adds LIMIT 1000
-- OFFSET 0 to every list read, and with that LIMIT the planner started from the shop's jobs and read
-- the week's work orders again for each one: 360 times on the seed, 5.8 s [measured].
--
-- Changes (same name, columns, rows and rules):
--   scheduling_work_order_v1   finds each work order's job by its key, after the work orders are
--                              picked (lateral ... offset 0, as scheduling_assignment_v1 does), so
--                              the planner can't start from the jobs whatever it knows or guesses.
--                              Everything else is word for word 20261223120000_scheduling_overlap.sql.
--   module_versions scheduling 0.9.2
-- Test: modules/scheduling/tests/test_schedule_cold.py.

create or replace view public.scheduling_work_order_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.job_number, w.number, w.title, w.status,
         w.work_on, w.start_time, w.expected_minutes, w.required_kind_ids,
         j.status as job_status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id,
         sup.user_id as supervisor_id, sup.person_name as supervisor_name,
         coalesce(cr.ids, '{}'::uuid[]) as crew_ids, coalesce(cr.names, '{}'::text[]) as crew_names,
         public.scheduling_work_order_warnings(w.id) as warnings,
         co.work_order_id is not null as checked_out, co.user_id as checked_out_by, co.person_name as checked_out_by_name,
         w.kind,
         coalesce((select array_agg(x.message order by x.position)
                   from public.jobs_work_order_warnings_v1 x
                   where x.work_order_id = w.id and x.kind not in ('certification', 'overlap')), '{}'::text[]) as planning_warnings,
         w.vendor_id, v.name as vendor_name,
         public.scheduling_work_order_overlaps(w.id) as overlap_warnings
  from public.work_order_v1 w
  cross join lateral (
    select j.status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id
    from public.jobs_job_v1 j
    where j.id = w.job_id
    offset 0) j  -- offset 0: the job by its key, once per work order kept
  left join public.scheduling_work_order_people_v1 sup on sup.work_order_id = w.id and sup.role = 'supervisor'
  left join lateral (
    select array_agg(c.user_id order by c.person_name, c.user_id) as ids,
           array_agg(coalesce(c.person_name, '') order by c.person_name, c.user_id) as names
    from public.scheduling_work_order_people_v1 c
    where c.work_order_id = w.id and c.role = 'crew') cr on true
  left join public.jobs_work_order_checkout_v1 co on co.work_order_id = w.id
  left join public.customers_vendor_v1 v on v.id = w.vendor_id;

update public.module_versions set version = '0.9.2', updated_at = now() where module = 'scheduling';
