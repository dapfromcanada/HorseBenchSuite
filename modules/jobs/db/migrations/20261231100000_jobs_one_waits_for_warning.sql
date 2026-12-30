-- jobs, explore #16 follow-up (overseer 2026-12-30, after run 75; SPEC #16 "Clarified 2026-12-30"):
-- one waits-for warning per waited-for work order. Once this work order is out or done, only the
-- existing "Waits for WO n ..., which isn't done yet." shows; the booking one ("..., which is booked
-- until ...") shows only while this work order is neither out nor done. Before, an out work order
-- showed both for the same work order (job 1363 in the known-answer test, step 13a).
--
-- Changes (add-only; same names and columns):
--   jobs_work_order_planning_lines_v1: the group 5 booking line also needs this work order not out
--     (no job_checkouts row in state 'out'); done and cancelled were already left out. Everything
--     else word for word 20261230100000_jobs_booked_waits_for.sql.
--   jobs_planning_warnings_for: making the tablet packet (as_out true) leaves the booking line out,
--     since the work order is going out. Otherwise word for word 20261223170000_jobs_warnings_speed.sql.
--   module_versions jobs 0.10.11
-- Test: db/tests/booked_waits_for_out.sql.

create or replace view public.jobs_work_order_planning_lines_v1 with (security_invoker = true) as
  select x.id as work_order_id, x.job_id, x.number, l.grp, l.n1, l.n2, l.message, l.out_only,
         (not l.out_only
          or x.status = 'done'
          or exists (select 1 from public.job_checkouts c where c.work_order_id = x.id and c.state = 'out')) as shows
  from public.work_order_v1 x
  join public.work_orders o on o.id = x.id
  cross join lateral (
    select 1 as grp, b.number as n1, ''::text as n2,
           format('Waits for WO %s %s, which isn''t done yet.', b.number, b.title) as message, true as out_only
    from public.work_order_waits_for f
    join public.work_orders b on b.id = f.waits_for_id
    where f.work_order_id = x.id and b.status not in ('done', 'cancelled')
    union all
    select 5, b.number, 'booked',
           case when b.start_time is not null and b.expected_minutes is not null
                then format('Waits for WO %s %s, which is booked until %s on %s.', b.number, b.title,
                            to_char(b.work_on + b.start_time + make_interval(mins => b.expected_minutes), 'FMHH12:MI AM'),
                            to_char(b.work_on + b.start_time + make_interval(mins => b.expected_minutes), 'Mon FMDD, YYYY'))
                else format('Waits for WO %s %s, which is booked on %s.', b.number, b.title, to_char(b.work_on, 'Mon FMDD, YYYY'))
           end,
           false
    from public.work_order_waits_for f
    join public.work_order_v1 b on b.id = f.waits_for_id
    where f.work_order_id = x.id
      and b.status not in ('done', 'cancelled')
      and x.status not in ('done', 'cancelled')
      and not exists (select 1 from public.job_checkouts c where c.work_order_id = x.id and c.state = 'out')
      and x.work_on is not null and b.work_on is not null
      and (x.work_on < b.work_on
           or (x.work_on = b.work_on
               and x.start_time is not null and b.start_time is not null and b.expected_minutes is not null
               and x.work_on + x.start_time < b.work_on + b.start_time + make_interval(mins => b.expected_minutes)))
    union all
    select 2, 0, p.kind || p.id::text,
           case when p.status <> 'approved' then format('%s isn''t approved yet.', p.kind)
                when p.valid_to is not null and x.work_on > p.valid_to
                  then format('%s runs out on %s, before this work order''s day.', p.kind, to_char(p.valid_to, 'YYYY-MM-DD'))
                else format('%s starts on %s, after this work order''s day.', p.kind, to_char(p.valid_from, 'YYYY-MM-DD')) end,
           false
    from public.job_permit_work_orders pw
    join public.job_permits p on p.id = pw.permit_id
    where pw.work_order_id = x.id
      and x.status in ('open', 'scheduled')
      and (p.status <> 'approved'
           or (x.work_on is not null and p.valid_to is not null and x.work_on > p.valid_to)
           or (x.work_on is not null and p.valid_from is not null and x.work_on < p.valid_from))
    union all
    select 3, 0, '', 'Pick the vendor for this outside work.', false
    where o.kind = 'outside' and x.status in ('open', 'scheduled') and o.vendor_id is null
    union all
    select 3, 1, '', format('%s''s quote was good until %s.', v.name, to_char(o.vendor_quote_good_until, 'YYYY-MM-DD')), false
    from public.customers_vendor_v1 v
    where v.id = o.vendor_id
      and o.kind = 'outside' and x.status in ('open', 'scheduled')
      and o.vendor_quote_good_until < public.foundation_client_today(o.client_id)
    union all
    select 4, 0, '',
           format('%s %s still to buy: %s.', count(*), case when count(*) = 1 then 'thing' else 'things' end,
                  string_agg(format('%s (%s)', b.what, b.status), ', ' order by b.requested_at, b.what, b.id)),
           false
    from public.inventory_buy_v1 b
    where b.work_order_id = x.id and b.status in ('requested', 'ordered')
      and (select public.foundation_module_is_on('inventory'))  -- once per query, not per work order
    having count(*) > 0
  ) l;

create or replace function public.jobs_planning_warnings_for(work_order_id uuid, as_out boolean)
returns text[]
language sql
stable
set search_path = ''
as $$
  select coalesce(array_agg(l.message order by l.grp, l.n1, l.n2), '{}')
  from public.jobs_work_order_planning_lines_v1 l
  where l.work_order_id = jobs_planning_warnings_for.work_order_id
    and (l.shows or (jobs_planning_warnings_for.as_out and l.out_only))
    and not (jobs_planning_warnings_for.as_out and l.grp = 5)
$$;

insert into public.module_versions (module, version) values ('jobs', '0.10.11')
  on conflict (module) do update set version = excluded.version, updated_at = now();