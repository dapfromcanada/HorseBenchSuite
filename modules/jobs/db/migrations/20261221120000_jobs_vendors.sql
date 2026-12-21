-- jobs, Phase 5 slice 5.4 part 2 (Derek approved 2026-12-21; oversight/SPEC_DRAFT_5_4_planning.md and
-- jobs SPEC "Slice 5.4"): the vendor on outside work, its cost and how long its quote is good.
-- Needs customers' vendors (migration 20261221030000_customers_vendors.sql).
--
-- Adds (add-only):
--   work_orders.vendor_id               -> customers' vendors(id); only on outside work orders
--   work_orders.vendor_quote_good_until  date; only on outside work orders
--   work_order_vendor_costs  (client data, audited): the vendor's quoted cost of one outside work
--     order, in cents. Its own table, not a work_orders column, so only people with see_cost can
--     read it (a restrictive read rule): work_orders is read by everyone in the business, and
--     column rights on it would break the many rules that read whole work order rows.
--   jobs_set_work_order_vendor(work_order_id, vendor_id, good_until)
--   jobs_set_work_order_vendor_cost(work_order_id, cost_cents)   null removes it; needs see_cost
--   jobs_save_work_order_plan(..., vendor_id, vendor_cost_cents, vendor_quote_good_until): the Work
--     order form with the vendor, one call, all or nothing
--   jobs_caller_sees_cost() -> boolean   for the screens: show the cost or not
--   work_order_v1 gains vendor_id, vendor_quote_good_until (at the end)
--   warnings (jobs_work_order_warnings_v1, kind 'vendor'), never blocks:
--     an open or scheduled outside work order with no vendor: "Pick the vendor for this outside work."
--     its quote's good-until date is before the shop's today: "Bayview Concrete's quote was good
--     until 2026-12-15."
--   module_versions jobs 0.9.0 (still: the same slice as part 1, not yet merged)
--
-- Who: vendor, good-until and cost are changed with 'jobs' (as kind, 5.4 part 1); the cost also
-- needs see_cost, to change and to read. Without see_cost the form leaves the cost as it is.
-- A vendor from another business or an archived one is refused with customers' words
-- (customers_check_vendor). Changing an outside work order to ours or client takes its vendor,
-- good-until and cost off.
--
-- New words (for the overseer):
--   "Only outside work orders have a vendor."
--   "You can't see costs. Ask an admin to turn it on for you."
--   "Pick the vendor for this outside work."                  (the SPEC's)
--   "Bayview Concrete's quote was good until 2026-12-15."      (the SPEC's)

-- ---------------------------------------------------------------------------------------------
-- 1. The vendor on a work order
-- ---------------------------------------------------------------------------------------------

alter table public.work_orders add column vendor_id uuid references public.vendors (id);
alter table public.work_orders add column vendor_quote_good_until date;
create index work_orders_vendor_id_idx on public.work_orders (vendor_id);

-- Only outside work orders have a vendor; the vendor is the business's own and not archived
-- (customers' check and words). Runs after jobs_rules (who, done/cancelled) and jobs_rules_kind.
create function public.jobs_work_order_vendor_rule()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.kind <> 'outside' and (new.vendor_id is not null or new.vendor_quote_good_until is not null) then
    raise exception 'Only outside work orders have a vendor.' using errcode = '23514';
  end if;
  if new.vendor_id is not null and (tg_op = 'INSERT' or new.vendor_id is distinct from old.vendor_id) then
    perform public.customers_check_vendor(new.client_id, new.vendor_id);
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_work_order_vendor_rule() from public, anon, authenticated, service_role;

create trigger jobs_rules_vendor
  before insert or update of vendor_id, vendor_quote_good_until, kind on public.work_orders
  for each row execute function public.jobs_work_order_vendor_rule();

create function public.jobs_set_work_order_vendor(work_order_id uuid, vendor_id uuid, good_until date)
returns void
language plpgsql
set search_path = ''
as $$
begin
  perform public.jobs_require_changer();
  if not exists (select 1 from public.work_orders w where w.id = jobs_set_work_order_vendor.work_order_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  update public.work_orders w
  set vendor_id = jobs_set_work_order_vendor.vendor_id,
      vendor_quote_good_until = jobs_set_work_order_vendor.good_until
  where w.id = jobs_set_work_order_vendor.work_order_id
    and (w.vendor_id is distinct from jobs_set_work_order_vendor.vendor_id
         or w.vendor_quote_good_until is distinct from jobs_set_work_order_vendor.good_until);
end
$$;
revoke execute on function public.jobs_set_work_order_vendor(uuid, uuid, date) from public, anon;
grant execute on function public.jobs_set_work_order_vendor(uuid, uuid, date) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. The vendor's cost (see_cost only)
-- ---------------------------------------------------------------------------------------------

create table public.work_order_vendor_costs (
  work_order_id uuid primary key references public.work_orders (id) on delete cascade,
  client_id     uuid not null references public.clients (id),
  cost_cents    integer not null,
  updated_by    uuid references public.users (id) default auth.uid(),
  updated_at    timestamptz not null default now(),
  constraint work_order_vendor_costs_cost check (cost_cents >= 0)
);
create index work_order_vendor_costs_client_id_idx on public.work_order_vendor_costs (client_id);

select public.foundation_protect_table('public.work_order_vendor_costs');

-- Does the signed-in person see costs? Never raises (nobody signed in: false).
create function public.jobs_caller_sees_cost()
returns boolean
language sql
stable
set search_path = ''
as $$
  select auth.uid() is not null and coalesce(public.foundation_caller_can('see_cost'), false)
$$;
revoke execute on function public.jobs_caller_sees_cost() from public, anon;
grant execute on function public.jobs_caller_sees_cost() to authenticated, service_role;

create policy jobs_vendor_costs_who on public.work_order_vendor_costs as restrictive for select
  to authenticated using (public.jobs_caller_sees_cost());

-- Changing a cost: 'jobs' and see_cost; an outside work order of this business; 0 or more.
create function public.jobs_vendor_costs_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  w record;
begin
  perform public.jobs_require_changer();
  -- current_user as jobs_require_changer: the owner's own clean-up (jobs_drop_vendor_cost) passes.
  if current_user in ('anon', 'authenticated') and not public.jobs_caller_sees_cost() then
    raise exception 'You can''t see costs. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if tg_op = 'UPDATE' and new.work_order_id <> old.work_order_id then
    raise exception 'Remove it and add the right one instead.' using errcode = '23514';
  end if;
  select x.kind, x.status, x.client_id into w from public.work_orders x where x.id = new.work_order_id;
  if not found or w.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if w.kind <> 'outside' then
    raise exception 'Only outside work orders have a vendor.' using errcode = '23514';
  end if;
  if new.cost_cents is null or new.cost_cents < 0 then
    raise exception 'The cost can''t be less than 0.' using errcode = '23514';
  end if;
  new.updated_at := now();
  if auth.uid() is not null then
    new.updated_by := auth.uid();
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_vendor_costs_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules
  before insert or update or delete on public.work_order_vendor_costs
  for each row execute function public.jobs_vendor_costs_rules();
create trigger foundation_audit
  after insert or update or delete on public.work_order_vendor_costs
  for each row execute function public.foundation_audit();

-- An outside work order changed to ours or client loses its cost too, even when the person
-- changing it can't see costs (so it runs as its owner). The audit log keeps the removed row.
create function public.jobs_drop_vendor_cost()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.work_order_vendor_costs c where c.work_order_id = new.id;
  return null;
end
$$;
revoke execute on function public.jobs_drop_vendor_cost() from public, anon, authenticated, service_role;

create trigger jobs_drop_vendor_cost
  after update of kind on public.work_orders
  for each row when (old.kind = 'outside' and new.kind <> 'outside')
  execute function public.jobs_drop_vendor_cost();

-- null removes the cost. Needs 'jobs' and see_cost (the row rule says so).
create function public.jobs_set_work_order_vendor_cost(work_order_id uuid, cost_cents integer)
returns void
language plpgsql
set search_path = ''
as $$
declare
  me uuid;
begin
  perform public.jobs_require_changer();
  if not public.jobs_caller_sees_cost() then
    raise exception 'You can''t see costs. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  select w.client_id into me from public.work_orders w where w.id = jobs_set_work_order_vendor_cost.work_order_id;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if jobs_set_work_order_vendor_cost.cost_cents is null then
    delete from public.work_order_vendor_costs c where c.work_order_id = jobs_set_work_order_vendor_cost.work_order_id;
    return;
  end if;
  insert into public.work_order_vendor_costs (work_order_id, client_id, cost_cents)
  values (jobs_set_work_order_vendor_cost.work_order_id, me, jobs_set_work_order_vendor_cost.cost_cents)
  on conflict on constraint work_order_vendor_costs_pkey
  do update set cost_cents = excluded.cost_cents;
end
$$;
revoke execute on function public.jobs_set_work_order_vendor_cost(uuid, integer) from public, anon;
grant execute on function public.jobs_set_work_order_vendor_cost(uuid, integer) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. The Work order form, with the vendor
-- ---------------------------------------------------------------------------------------------

-- As part 1's jobs_save_work_order_plan, then the vendor. Kind ours or client: the vendor and
-- good-until come off first (the cost goes with the kind). Outside: vendor and good-until as given;
-- the cost as given when the person sees costs; without see_cost, a cost given is refused and
-- none given leaves it as it is. One call, all or nothing. Returns the work order's id.
create function public.jobs_save_work_order_plan(work_order_id uuid, job_id uuid, title text, work_on date,
                                                 start_time time, expected_minutes integer, notes text, kind_ids uuid[],
                                                 kind text, waits_for_ids uuid[], vendor_id uuid,
                                                 vendor_cost_cents integer, vendor_quote_good_until date)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  saved uuid;
  now_kind text;
begin
  saved := public.jobs_save_work_order(jobs_save_work_order_plan.work_order_id, jobs_save_work_order_plan.job_id,
                                       jobs_save_work_order_plan.title, jobs_save_work_order_plan.work_on,
                                       jobs_save_work_order_plan.start_time, jobs_save_work_order_plan.expected_minutes,
                                       jobs_save_work_order_plan.notes, jobs_save_work_order_plan.kind_ids);
  select w.kind into now_kind from public.work_orders w where w.id = saved;
  now_kind := coalesce(jobs_save_work_order_plan.kind, now_kind);
  if now_kind <> 'outside' then
    perform public.jobs_set_work_order_vendor(saved, null, null);
    if jobs_save_work_order_plan.kind is not null then
      perform public.jobs_set_work_order_kind(saved, jobs_save_work_order_plan.kind);
    end if;
    if jobs_save_work_order_plan.vendor_id is not null or jobs_save_work_order_plan.vendor_cost_cents is not null
       or jobs_save_work_order_plan.vendor_quote_good_until is not null then
      raise exception 'Only outside work orders have a vendor.' using errcode = '23514';
    end if;
  else
    perform public.jobs_set_work_order_kind(saved, 'outside');
    perform public.jobs_set_work_order_vendor(saved, jobs_save_work_order_plan.vendor_id,
                                              jobs_save_work_order_plan.vendor_quote_good_until);
    if public.jobs_caller_sees_cost() or jobs_save_work_order_plan.vendor_cost_cents is not null then
      perform public.jobs_set_work_order_vendor_cost(saved, jobs_save_work_order_plan.vendor_cost_cents);
    end if;
  end if;
  if jobs_save_work_order_plan.waits_for_ids is not null then
    perform public.jobs_set_waits_for(saved, jobs_save_work_order_plan.waits_for_ids);
  end if;
  return saved;
end
$$;
revoke execute on function public.jobs_save_work_order_plan(uuid, uuid, text, date, time, integer, text, uuid[], text, uuid[], uuid, integer, date) from public, anon;
grant execute on function public.jobs_save_work_order_plan(uuid, uuid, text, date, time, integer, text, uuid[], text, uuid[], uuid, integer, date) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. Warnings: the vendor ones after waits-for and permits
-- ---------------------------------------------------------------------------------------------

create or replace function public.jobs_planning_warnings_for(work_order_id uuid, as_out boolean)
returns text[]
language sql
stable
set search_path = ''
as $$
  with w as (
    select x.id, x.job_id, x.status, x.work_on, o.kind, o.vendor_id, o.vendor_quote_good_until, o.client_id,
           jobs_planning_warnings_for.as_out
           or exists (select 1 from public.job_checkouts c where c.work_order_id = x.id and c.state = 'out') as is_out
    from public.work_order_v1 x
    join public.work_orders o on o.id = x.id
    where x.id = jobs_planning_warnings_for.work_order_id
  ), lines as (
    select 1 as grp, b.number as n1, ''::text as n2,
           format('Waits for WO %s %s, which isn''t done yet.', b.number, b.title) as message
    from w
    join public.work_order_waits_for f on f.work_order_id = w.id
    join public.work_orders b on b.id = f.waits_for_id
    where (w.is_out or w.status = 'done') and b.status not in ('done', 'cancelled')
    union all
    select 2, 0, p.kind || p.id::text,
           case when p.status <> 'approved' then format('%s isn''t approved yet.', p.kind)
                when p.valid_to is not null and w.work_on > p.valid_to
                  then format('%s runs out on %s, before this work order''s day.', p.kind, to_char(p.valid_to, 'YYYY-MM-DD'))
                else format('%s starts on %s, after this work order''s day.', p.kind, to_char(p.valid_from, 'YYYY-MM-DD')) end
    from w
    join public.job_permit_work_orders pw on pw.work_order_id = w.id
    join public.job_permits p on p.id = pw.permit_id
    where w.status in ('open', 'scheduled')
      and (p.status <> 'approved'
           or (w.work_on is not null and p.valid_to is not null and w.work_on > p.valid_to)
           or (w.work_on is not null and p.valid_from is not null and w.work_on < p.valid_from))
    union all
    select 3, 0, '', 'Pick the vendor for this outside work.'
    from w
    where w.kind = 'outside' and w.status in ('open', 'scheduled') and w.vendor_id is null
    union all
    select 3, 1, '', format('%s''s quote was good until %s.', v.name, to_char(w.vendor_quote_good_until, 'YYYY-MM-DD'))
    from w
    join public.customers_vendor_v1 v on v.id = w.vendor_id
    where w.kind = 'outside' and w.status in ('open', 'scheduled')
      and w.vendor_quote_good_until < public.foundation_client_today(w.client_id)
  )
  select coalesce(array_agg(message order by grp, n1, n2), '{}') from lines
$$;

create or replace view public.jobs_work_order_warnings_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.number, x.kind, x.message, x.position
  from public.work_order_v1 w
  cross join lateral (
    select 'certification'::text as kind, regexp_replace(m.message, '^Warning: ', '') as message, m.position::integer
    from unnest(coalesce(public.scheduling_work_order_warnings(w.id), '{}'::text[])) with ordinality as m(message, position)
    union all
    select case when m.message like 'Waits for %' then 'waits_for'
                when m.message = 'Pick the vendor for this outside work.'
                  or m.message like '%''s quote was good until %' then 'vendor'
                else 'permit' end,
           m.message, 1000 + m.position::integer
    from unnest(public.jobs_work_order_planning_warnings(w.id)) with ordinality as m(message, position)
  ) x;

-- work_order_v1 gains vendor_id and vendor_quote_good_until, at the end (the cost is not in it).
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
         w.kind, w.vendor_id, w.vendor_quote_good_until
  from public.work_orders w
  join public.jobs_job_v1 j on j.id = w.job_id
  left join public.scheduling_assignment_v1 a on a.job_id = w.job_id and w.number = 1;

-- ---------------------------------------------------------------------------------------------
-- 5. Fix (shell's report, 2026-12-21): someone not signed in reading permits or documents got
--    "permission denied for function jobs_caller_sees_work_order" instead of no rows, which stopped
--    foundation's isolation test. The three read rules apply to signed-in people only (to authenticated);
--    anon never gets past foundation's own read rule (no business, no rows), and the
--    definer helpers stay closed to anon (foundation_definer_anon.sql). Test: anon_reads.sql.
-- ---------------------------------------------------------------------------------------------

create or replace function public.jobs_caller_sees_job_work(job_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and public.foundation_current_client_id() is not null
     and (public.foundation_caller_can('jobs') or public.foundation_caller_can('schedule')
          or exists (select 1 from public.work_orders w
                     where w.job_id = jobs_caller_sees_job_work.job_id
                       and w.client_id = public.foundation_current_client_id()
                       and public.jobs_caller_sees_work_order(w.id)))
$$;
alter policy jobs_permits_who on public.job_permits to authenticated;
alter policy jobs_permit_work_orders_who on public.job_permit_work_orders to authenticated;
alter policy jobs_documents_who on public.work_order_documents to authenticated;
-- ---------------------------------------------------------------------------------------------
-- 6. Version
-- ---------------------------------------------------------------------------------------------

insert into public.module_versions (module, version) values ('jobs', '0.9.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
