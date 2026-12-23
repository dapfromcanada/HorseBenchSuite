-- scheduling, slice 5.9 (Derek approved 2026-12-23, "Approve all three"; SPEC "Slice 5.9",
-- oversight/SPEC_DRAFT_5_9_names_and_overlap.md): the overlap warning.
--
-- Adds (add-only):
--   scheduling_work_order_overlaps(work_order_id) text[]
--       One sentence per person on this work order who is also on another work order of the same
--       business the same day, when both have a start time and an expected time and the times
--       overlap (each starts before the other ends; back-to-back is not an overlap):
--       "Sofia Reyes is also on WO 1347-2 from 9:00 to 11:00." No "Warning: " in front (jobs'
--       style, for jobs_work_order_warnings_v1's new kind 'overlap'). Done or cancelled work
--       orders don't count, on either side. Nothing to compare = '{}'. Work order 1's day, start
--       and expected time are the job's assignment's, as everywhere. Warns, never blocks: nothing
--       here refuses a save. Security definer, own business only (names are shown to everyone in
--       it, slice 5.9).
-- Changes (same names, columns kept):
--   scheduling_work_order_v1   adds overlap_warnings text[] at the end; planning_warnings now
--                              leaves out the 'overlap' kind too, so an overlap is never listed
--                              twice once jobs passes it on
--   module_versions scheduling 0.8.0

-- ---------------------------------------------------------------------------------------------
-- 1. The overlap warning
-- ---------------------------------------------------------------------------------------------

create function public.scheduling_work_order_overlaps(work_order_id uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  -- Called once per row of scheduling_work_order_v1, so it starts from this one work order and
  -- reads only the other work orders of the people on it (by key), never the whole business.
  with me as (
    select public.foundation_current_client_id() as client_id
  ), this as (
    select w.id, t.day, t.day + t.starts as from_at, t.day + t.starts + make_interval(mins => t.minutes) as to_at
    from public.work_orders w
    cross join me
    left join public.assignments a on w.number = 1 and a.job_id = w.job_id and a.client_id = w.client_id
    cross join lateral (
      select case when w.number = 1 and a.job_id is not null then a.work_on else w.work_on end as day,
             case when w.number = 1 and a.job_id is not null then a.start_time else w.start_time end as starts,
             case when w.number = 1 and a.job_id is not null then a.expected_minutes else w.expected_minutes end as minutes) t
    where w.id = scheduling_work_order_overlaps.work_order_id
      and w.client_id = me.client_id
      and w.status not in ('done', 'cancelled')
      and t.day is not null and t.starts is not null and t.minutes is not null
  ), other as (
    select p.user_id, w.id, w.number, j.number as job_number, o.day,
           o.day + o.starts as from_at, o.day + o.starts + make_interval(mins => o.minutes) as to_at
    from this
    join public.work_order_people p on p.work_order_id = this.id
    join public.work_order_people q on q.user_id = p.user_id and q.work_order_id <> this.id
    join public.work_orders w on w.id = q.work_order_id
    cross join me
    join public.jobs j on j.id = w.job_id
    left join public.assignments a on w.number = 1 and a.job_id = w.job_id and a.client_id = w.client_id
    cross join lateral (
      select case when w.number = 1 and a.job_id is not null then a.work_on else w.work_on end as day,
             case when w.number = 1 and a.job_id is not null then a.start_time else w.start_time end as starts,
             case when w.number = 1 and a.job_id is not null then a.expected_minutes else w.expected_minutes end as minutes) o
    where w.client_id = me.client_id
      and w.status not in ('done', 'cancelled')
      and o.day is not null and o.starts is not null and o.minutes is not null
  )
  select coalesce(array_agg(format('%s is also on WO %s-%s from %s to %s.', u.full_name, o.job_number, o.number,
                                   to_char(o.from_at, 'FMHH24:MI'), to_char(o.to_at, 'FMHH24:MI'))
                            order by u.full_name, o.job_number, o.number, u.id), '{}')
  from this t
  join other o on o.day = t.day and t.from_at < o.to_at and o.from_at < t.to_at
  join public.users u on u.id = o.user_id
$$;

revoke execute on function public.scheduling_work_order_overlaps(uuid) from public, anon;
grant execute on function public.scheduling_work_order_overlaps(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. The view: the overlap warnings beside the others
-- ---------------------------------------------------------------------------------------------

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
  join public.jobs_job_v1 j on j.id = w.job_id
  left join public.scheduling_work_order_people_v1 sup on sup.work_order_id = w.id and sup.role = 'supervisor'
  left join lateral (
    select array_agg(c.user_id order by c.person_name, c.user_id) as ids,
           array_agg(coalesce(c.person_name, '') order by c.person_name, c.user_id) as names
    from public.scheduling_work_order_people_v1 c
    where c.work_order_id = w.id and c.role = 'crew') cr on true
  left join public.jobs_work_order_checkout_v1 co on co.work_order_id = w.id
  left join public.customers_vendor_v1 v on v.id = w.vendor_id;

-- ---------------------------------------------------------------------------------------------
-- 3. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.8.0', updated_at = now() where module = 'scheduling';
