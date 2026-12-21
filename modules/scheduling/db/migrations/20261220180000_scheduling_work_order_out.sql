-- scheduling, slice 5.3 (Derek approved 2026-12-20; SPEC "Slice 5.3",
-- oversight/SPEC_DRAFT_5_3_field_work.md): a work order out on a tablet, per work order.
-- Builds on jobs' 20261220170000 (job_checkouts.work_order_id, jobs_work_order_checkout_v1,
-- jobs_work_order_out_message, jobs_mark_work_order_recalled).
--
-- Changes (same names, arguments and columns):
--   scheduling_work_order_for_change   (the helper behind set supervisor, add crew, take off) a
--                                      work order 2 and up that's out is refused with jobs' words
--                                      "This work order is out on Tom Kowalczyk's tablet. Recall it
--                                      first."; work order 1 out is the job out, as today. Another
--                                      work order of the same job stays free.
--   scheduling_work_order_v1           checked_out, checked_out_by, checked_out_by_name are now per
--                                      work order (jobs_work_order_checkout_v1), not per job
-- Adds (add-only):
--   scheduling_recall_work_order(work_order_id, reason)   'schedule', a person, own business;
--                                      work order 1 is scheduling_recall (as today); 2 and up:
--                                      "This work order isn't out on a tablet.", a reason, then
--                                      jobs_mark_work_order_recalled
--   module_versions scheduling 0.6.0
--
-- Unchanged: scheduling_assign / unassign / recall / cancel_job (work order 1, the job),
-- scheduling_work_order_people_v1 and scheduling_work_order_warnings (jobs reads them).
--
-- New words: "This work order isn't out on a tablet." (jobs' sentence, said first here) and
-- "Recall work order 2 of job 1356 from Tom Kowalczyk's tablet?" (the dialog). The out sentence is jobs'.

-- ---------------------------------------------------------------------------------------------
-- 1. Changing who is on a work order: refused while that work order is out
-- ---------------------------------------------------------------------------------------------

create or replace function public.scheduling_work_order_for_change(work_order_id uuid)
returns public.work_orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  w   public.work_orders;
  day date;
  s   text;
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into w from public.work_orders x where x.id = scheduling_work_order_for_change.work_order_id and x.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  perform 1 from public.jobs j where j.id = w.job_id for update;
  select * into w from public.work_orders x where x.id = w.id for update;
  if w.status in ('done', 'cancelled') then
    raise exception 'This work order is % and can''t be changed.', w.status using errcode = '23514';
  end if;
  -- Out on a tablet (slice 5.3): work order 1 out is the job out, as today; work order 2 and up is
  -- frozen on its own, and the job's other work orders stay free.
  if w.number = 1 then
    s := public.scheduling_out_sentence(w.job_id);
  else
    s := public.jobs_work_order_out_message(w.id);
  end if;
  if s is not null then
    raise exception '%', s using errcode = '23514';
  end if;
  day := w.work_on;
  if w.number = 1 then
    select a.work_on into day from public.assignments a where a.job_id = w.job_id and a.client_id = me;
    day := coalesce(day, w.work_on);
  end if;
  if day < public.foundation_client_today(me) then
    raise exception 'Choose today or a later day.' using errcode = '23514';
  end if;
  return w;
end
$$;


-- ---------------------------------------------------------------------------------------------
-- 2. Recall, per work order
-- ---------------------------------------------------------------------------------------------

create function public.scheduling_recall_work_order(work_order_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  w   public.work_orders;
  why text := nullif(btrim(coalesce(scheduling_recall_work_order.reason, '')), '');
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into w from public.work_orders x where x.id = scheduling_recall_work_order.work_order_id and x.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  -- Work order 1 is the job: today's recall, word for word.
  if w.number = 1 then
    perform public.scheduling_recall(w.job_id, scheduling_recall_work_order.reason);
    return;
  end if;
  perform 1 from public.jobs j where j.id = w.job_id for update;
  if public.jobs_work_order_out_message(w.id) is null then
    raise exception 'This work order isn''t out on a tablet.' using errcode = '23514';
  end if;
  if why is null then
    raise exception 'Say why you''re recalling it.' using errcode = '23514';
  end if;
  perform public.jobs_mark_work_order_recalled(w.id, why);
end
$$;

revoke execute on function public.scheduling_recall_work_order(uuid, text) from public, anon, service_role;
grant execute on function public.scheduling_recall_work_order(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. The view: the Out badge per work order
-- ---------------------------------------------------------------------------------------------

create or replace view public.scheduling_work_order_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.job_number, w.number, w.title, w.status,
         w.work_on, w.start_time, w.expected_minutes, w.required_kind_ids,
         j.status as job_status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id,
         sup.user_id as supervisor_id, sup.person_name as supervisor_name,
         coalesce(cr.ids, '{}'::uuid[]) as crew_ids, coalesce(cr.names, '{}'::text[]) as crew_names,
         public.scheduling_work_order_warnings(w.id) as warnings,
         co.work_order_id is not null as checked_out, co.user_id as checked_out_by, co.person_name as checked_out_by_name
  from public.work_order_v1 w
  join public.jobs_job_v1 j on j.id = w.job_id
  left join public.scheduling_work_order_people_v1 sup on sup.work_order_id = w.id and sup.role = 'supervisor'
  left join lateral (
    select array_agg(c.user_id order by c.person_name, c.user_id) as ids,
           array_agg(coalesce(c.person_name, '') order by c.person_name, c.user_id) as names
    from public.scheduling_work_order_people_v1 c
    where c.work_order_id = w.id and c.role = 'crew') cr on true
  left join public.jobs_work_order_checkout_v1 co on co.work_order_id = w.id;


-- ---------------------------------------------------------------------------------------------
-- 4. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.6.0', updated_at = now() where module = 'scheduling';