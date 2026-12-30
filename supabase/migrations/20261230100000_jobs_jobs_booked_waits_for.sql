-- jobs, explore #16 (Derek decided 2026-12-30, "Yes, warn"; SPEC "Explore fix #16"): a work order
-- that waits for another warns, never blocks, when it is booked to start before the other is
-- booked to end. Before, the waits-for warning showed only once the work order was out or done.
--
-- The rule (both work orders not done or cancelled; both have a day):
--   - this one's day is earlier than the other's: warns;
--   - the same day, both start times and the other's expected minutes known, and this one starts
--     before the other's end (start + expected minutes): warns;
--   - otherwise (a later day, the same day with no times, no day on either): no booking warning.
-- Days and times come from work_order_v1: work order 1's from scheduling's
-- scheduling_assignment_v1 when the job is assigned (as always), the others' from work_orders.
--
-- Words (the waits-for sentence's start, then the other's booked end):
--   "Waits for WO 1 Inspection, which is booked until 12:00 PM on Mar 10, 2027."
--   "Waits for WO 1 Inspection, which is booked on Mar 10, 2027."  (the other has no end time)
--
-- Changes (add-only; same names and columns):
--   jobs_work_order_planning_lines_v1: a new group 5 line, shown whether or not the work order is
--     out (out_only false), after every other planning line, so every line there before keeps its
--     place and position. Every other line word for word 20261223170000_jobs_warnings_speed.sql.
--     jobs_planning_warnings_for (the tablet packet) and scheduling's planning_warnings carry it with
--     no change of their own.
--   jobs_work_order_warnings_v1: group 5 is kind waits_for. Everything else word for word
--     20261223180000_jobs_overlap_warning.sql.
--   module_versions jobs 0.10.10
-- Test: db/tests/booked_waits_for.sql.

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

create or replace view public.jobs_work_order_warnings_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.number, x.kind, x.message, x.position
  from public.work_order_v1 w
  cross join lateral (
    select 'certification'::text as kind, regexp_replace(m.message, '^Warning: ', '') as message, m.position::integer
    from unnest(coalesce(public.scheduling_work_order_warnings(w.id), '{}'::text[])) with ordinality as m(message, position)
    union all
    select 'overlap'::text, m.message, 500 + m.position::integer
    from unnest(coalesce(public.scheduling_work_order_overlaps(w.id), '{}'::text[])) with ordinality as m(message, position)
  ) x
  union all
  select l.work_order_id, l.job_id, l.number,
         case l.grp when 1 then 'waits_for' when 2 then 'permit' when 3 then 'vendor' when 4 then 'to_buy' else 'waits_for' end,
         l.message,
         (1000 + row_number() over (partition by l.work_order_id order by l.grp, l.n1, l.n2))::integer
  from public.jobs_work_order_planning_lines_v1 l
  where l.shows;

insert into public.module_versions (module, version) values ('jobs', '0.10.10')
  on conflict (module) do update set version = excluded.version, updated_at = now();
