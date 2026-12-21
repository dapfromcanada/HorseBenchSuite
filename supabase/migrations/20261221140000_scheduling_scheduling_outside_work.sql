-- scheduling, slice 5.4 (Derek approved 2026-12-21; SPEC "Slice 5.4",
-- oversight/SPEC_DRAFT_5_4_planning.md): outside and client work orders.
-- Builds on jobs' 20261221100000 and 20261221120000 (work_order_v1.kind and vendor_id,
-- jobs_work_order_warnings_v1) and customers' customers_vendor_v1 (the vendor's name).
--
-- Changes (same names, arguments and columns):
--   scheduling_work_order_people_rules  nobody stands on an outside or client work order: a
--                                       supervisor or crew row on one is refused, for everyone (the
--                                       writers, work order 1's assignment, our side), with the
--                                       spec's "Outside and client work orders aren't done on our
--                                       tablets. Mark it done here."
--   scheduling_work_order_v1            adds, at the end: kind (ours, outside, client) and
--                                       planning_warnings text[] (jobs_work_order_warnings_v1's
--                                       messages other than certification ones, in its order; the
--                                       certification ones stay in warnings, as today), vendor_id and
--                                       vendor_name (customers_vendor_v1: outside work's vendor, shown
--                                       in place of a crew; the cost is never in it)
--   module_versions scheduling 0.7.0
--
-- Unchanged: scheduling_work_order_people_v1 and scheduling_work_order_warnings (jobs reads them;
-- jobs_work_order_warnings_v1 calls the second). "Take the crew off this work order first." is
-- jobs' rule (a kind change), not ours.

-- ---------------------------------------------------------------------------------------------
-- 1. No one on outside or client work
-- ---------------------------------------------------------------------------------------------

create or replace function public.scheduling_work_order_people_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Use Schedule to change the schedule.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if not exists (select 1 from public.work_orders w where w.id = new.work_order_id and w.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.users u where u.id = new.user_id and u.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  -- Slice 5.4: outside and client work has no supervisor and no crew.
  if exists (select 1 from public.work_orders w where w.id = new.work_order_id and w.kind <> 'ours') then
    raise exception 'Outside and client work orders aren''t done on our tablets. Mark it done here.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' then
    new.assigned_at := old.assigned_at;
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 2. The view: kind and every other warning, for the schedule's rows and warning mark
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
                   where x.work_order_id = w.id and x.kind <> 'certification'), '{}'::text[]) as planning_warnings,
         w.vendor_id, v.name as vendor_name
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

update public.module_versions set version = '0.7.0', updated_at = now() where module = 'scheduling';
