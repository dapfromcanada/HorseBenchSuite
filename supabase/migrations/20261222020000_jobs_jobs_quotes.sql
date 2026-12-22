-- jobs, Phase 5 slice 5.5 (Derek approved 2026-12-21; oversight/SPEC_DRAFT_5_5_quotes.md and jobs
-- SPEC "Slice 5.5"): a job made from an accepted quote, and a change order's work orders.
-- Agreed with money by mail (2026-12-21-jobs-5-5-make-job-function.md, money's OK the same day).
--
-- Adds (add-only):
--   jobs.quote_id               uuid, blank for every existing job; at most one job per quote.
--                               No foreign key: money's tables come in a later migration
--                               (20261222030000_money_quotes.sql). Only the function below sets it.
--   work_orders.change_order_id uuid, blank unless a change order added the work order. Same.
--   jobs_make_job_from_quote(quote_id, customer_id, site_id, equipment_id, job_type_id, description,
--                            due_on, work_orders jsonb) -> jsonb
--   jobs_add_change_order_work_orders(job_id, change_order_id, work_orders jsonb) -> jsonb
--   jobs_job_v1 gains quote_id, work_order_v1 gains change_order_id (both at the end)
--   module_versions jobs 0.10.0
--
-- The work_orders list: [{"planned_id": uuid, "title": text, "kind": "ours"|"outside"|"client",
-- "vendor_id": uuid or null}], in order. Both functions answer
-- {"work_orders": [{"planned_id", "work_order_id", "number"}]} (make job adds "job_id", "job_number").
--
-- Who: money calls both from its own security definer functions, so nobody else may run them
-- (execute revoked from everyone). They check the signed-in person themselves, by auth.uid():
-- a person of a business, with 'jobs' (jobs_caller_can_change, the same as every new job). Then
-- they write as our side, and the row rules check the rest as for every new job: customers' check
-- on the customer, site and machine and that they are this business's, the job type this
-- business's and not archived, a vendor this business's and only on outside work.
--
-- New words (for the overseer):
--   "Pick a job type for this quote before making the job."                 (money asks first)
--   "Work orders are turned off. Turn them on in Settings to make more than one."
--   "This quote already has job 1050."                                       (money asks first, with
--                                                                             "Q-2031 already has job 1050.")
--   "Job 1050 is done. A change order can't be added."                       (the SPEC's)
--   "Job 1050 is cancelled. A change order can't be added."
--   "Only a quote or change order sets this."

-- ---------------------------------------------------------------------------------------------
-- 1. The columns
-- ---------------------------------------------------------------------------------------------

alter table public.jobs add column quote_id uuid;
create unique index jobs_quote_id_key on public.jobs (quote_id) where quote_id is not null;

alter table public.work_orders add column change_order_id uuid;
create index work_orders_change_order_id_idx on public.work_orders (change_order_id)
  where change_order_id is not null;

-- Only the two functions below (our side) set them; the app can't set or change them.
create function public.jobs_quote_link_rule()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    if tg_table_name = 'jobs' then
      if (tg_op = 'INSERT' and new.quote_id is not null)
         or (tg_op = 'UPDATE' and new.quote_id is distinct from old.quote_id) then
        raise exception 'Only a quote or change order sets this.' using errcode = '42501';
      end if;
    elsif (tg_op = 'INSERT' and new.change_order_id is not null)
          or (tg_op = 'UPDATE' and new.change_order_id is distinct from old.change_order_id) then
      raise exception 'Only a quote or change order sets this.' using errcode = '42501';
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_quote_link_rule() from public, anon, authenticated, service_role;

create trigger jobs_rules_quote
  before insert or update of quote_id on public.jobs
  for each row execute function public.jobs_quote_link_rule();
create trigger jobs_rules_change_order
  before insert or update of change_order_id on public.work_orders
  for each row execute function public.jobs_quote_link_rule();

-- ---------------------------------------------------------------------------------------------
-- 2. The caller: a person of a business with 'jobs'. Returns their business.
-- ---------------------------------------------------------------------------------------------

create function public.jobs_quote_caller()
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if auth.uid() is null or me is null or not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  return me;
end
$$;
revoke execute on function public.jobs_quote_caller() from public, anon, authenticated, service_role;

-- Adds the listed work orders to a job, after its last one (open, no day). The first `skip` items
-- are left out (make job puts the first on work order 1). Our side; the caller is checked first.
create function public.jobs_add_listed_work_orders(job_id uuid, client_id uuid, change_order_id uuid,
                                                   work_orders jsonb, skip integer)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  item  record;
  made  public.work_orders;
  added jsonb := '[]'::jsonb;
begin
  for item in
    select e.value as v, e.n
    from jsonb_array_elements(jobs_add_listed_work_orders.work_orders) with ordinality as e(value, n)
    where e.n > jobs_add_listed_work_orders.skip
    order by e.n
  loop
    insert into public.work_orders (client_id, job_id, title, kind, vendor_id, change_order_id, created_by)
    values (jobs_add_listed_work_orders.client_id, jobs_add_listed_work_orders.job_id,
            item.v ->> 'title', coalesce(nullif(item.v ->> 'kind', ''), 'ours'),
            nullif(item.v ->> 'vendor_id', '')::uuid, jobs_add_listed_work_orders.change_order_id, auth.uid())
    returning * into made;
    added := added || jsonb_build_object('planned_id', item.v -> 'planned_id',
                                         'work_order_id', made.id, 'number', made.number);
  end loop;
  return added;
end
$$;
revoke execute on function public.jobs_add_listed_work_orders(uuid, uuid, uuid, jsonb, integer)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Make a job from an accepted quote (money's Make job)
-- ---------------------------------------------------------------------------------------------

-- One job (quote_id set), its work order 1 and the rest of the list, all or nothing. No list (null
-- or []): work order 1 only, titled with the description. Work orders off: a list of more than one
-- is refused (money sends [] then).
create function public.jobs_make_job_from_quote(quote_id uuid, customer_id uuid, site_id uuid, equipment_id uuid,
                                                job_type_id uuid, description text, due_on date, work_orders jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.jobs_quote_caller();
  list  jsonb := case when jsonb_typeof(jobs_make_job_from_quote.work_orders) = 'array'
                      then jobs_make_job_from_quote.work_orders else '[]'::jsonb end;
  had   integer;
  j     public.jobs;
  first jsonb;
  wo1   public.work_orders;
  added jsonb := '[]'::jsonb;
begin
  if jobs_make_job_from_quote.job_type_id is null then
    raise exception 'Pick a job type for this quote before making the job.' using errcode = '23502';
  end if;
  if jsonb_array_length(list) > 1 and not public.jobs_work_orders_on() then
    raise exception 'Work orders are turned off. Turn them on in Settings to make more than one.'
      using errcode = '23514';
  end if;
  if jobs_make_job_from_quote.quote_id is not null then
    select x.number into had from public.jobs x
    where x.quote_id = jobs_make_job_from_quote.quote_id and x.client_id = me;
    if found then
      raise exception 'This quote already has job %.', had using errcode = '23505';
    end if;
  end if;

  insert into public.jobs (client_id, customer_id, site_id, equipment_id, job_type_id, description, due_on,
                           quote_id, created_by)
  values (me, jobs_make_job_from_quote.customer_id, jobs_make_job_from_quote.site_id,
          jobs_make_job_from_quote.equipment_id, jobs_make_job_from_quote.job_type_id,
          jobs_make_job_from_quote.description, jobs_make_job_from_quote.due_on,
          jobs_make_job_from_quote.quote_id, auth.uid())
  returning * into j;

  -- Work order 1 (made by the job's own trigger, titled after the job type): the list's first, or
  -- the description when there is no list.
  first := list -> 0;
  update public.work_orders w
  set title = coalesce(first ->> 'title', j.description),
      kind = coalesce(nullif(first ->> 'kind', ''), 'ours'),
      vendor_id = nullif(first ->> 'vendor_id', '')::uuid
  where w.job_id = j.id and w.number = 1
  returning * into wo1;
  if first is not null then
    added := jsonb_build_array(jsonb_build_object('planned_id', first -> 'planned_id',
                                                  'work_order_id', wo1.id, 'number', wo1.number));
  end if;
  added := added || public.jobs_add_listed_work_orders(j.id, me, null, list, 1);

  return jsonb_build_object('job_id', j.id, 'job_number', j.number, 'work_orders', added);
end
$$;
revoke execute on function public.jobs_make_job_from_quote(uuid, uuid, uuid, uuid, uuid, text, date, jsonb)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. An accepted change order's work orders (money's Record answer: accepted)
-- ---------------------------------------------------------------------------------------------

-- Adds the list to the job (open, no day, change_order_id set), all or nothing. The job must be
-- this business's and not done or cancelled. [] does nothing.
create function public.jobs_add_change_order_work_orders(job_id uuid, change_order_id uuid, work_orders jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.jobs_quote_caller();
  list jsonb := case when jsonb_typeof(jobs_add_change_order_work_orders.work_orders) = 'array'
                     then jobs_add_change_order_work_orders.work_orders else '[]'::jsonb end;
  j    public.jobs;
begin
  select * into j from public.jobs x
  where x.id = jobs_add_change_order_work_orders.job_id and x.client_id = me
  for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status in ('done', 'cancelled') then
    raise exception 'Job % is %. A change order can''t be added.', j.number, j.status using errcode = '23514';
  end if;
  if jsonb_array_length(list) > 0 and not public.jobs_work_orders_on() then
    raise exception 'Work orders are turned off. Turn them on in Settings to make more than one.'
      using errcode = '23514';
  end if;
  return jsonb_build_object('work_orders',
    public.jobs_add_listed_work_orders(j.id, me, jobs_add_change_order_work_orders.change_order_id, list, 0));
end
$$;
revoke execute on function public.jobs_add_change_order_work_orders(uuid, uuid, jsonb)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. The views gain the links, at the end
-- ---------------------------------------------------------------------------------------------

create or replace view public.jobs_job_v1 with (security_invoker = true) as
  select j.id, j.number, j.customer_id, j.site_id, j.equipment_id, j.job_type_id,
         t.name as job_type_name, j.status, j.due_on, j.done_on, j.labour_minutes, j.created_at,
         j.quote_id
  from public.jobs j
  join public.job_types t on t.id = j.job_type_id;

create or replace view public.work_order_v1 with (security_invoker = true) as
  select w.id, w.job_id, j.number as job_number, w.number, w.title, w.status,
         case when w.number = 1 and a.job_id is not null then a.work_on else w.work_on end as work_on,
         case when w.number = 1 and a.job_id is not null then a.start_time else w.start_time end as start_time,
         case when w.number = 1 and a.job_id is not null then a.expected_minutes else w.expected_minutes end
           as expected_minutes,
         w.notes,
         coalesce((select array_agg(c.kind_id order by c.kind_id)
                   from public.work_order_certifications c where c.work_order_id = w.id), '{}'::uuid[])
           as required_kind_ids,
         j.job_type_id, j.customer_id, j.site_id, w.created_at,
         w.kind, w.vendor_id, w.vendor_quote_good_until,
         w.change_order_id
  from public.work_orders w
  join public.jobs_job_v1 j on j.id = w.job_id
  left join public.scheduling_assignment_v1 a on a.job_id = w.job_id and w.number = 1;

-- ---------------------------------------------------------------------------------------------
-- 6. Version
-- ---------------------------------------------------------------------------------------------

insert into public.module_versions (module, version) values ('jobs', '0.10.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
