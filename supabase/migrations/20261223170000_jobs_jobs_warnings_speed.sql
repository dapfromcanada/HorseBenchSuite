-- jobs: make jobs_work_order_warnings_v1 fast (overseer, 2026-12-23: 4-6 s for one business on the
-- seed, so scheduling's planning_warnings and "my schedule, a tech" ran past Playwright's 5 s).
--
-- Why it was slow [measured on the seed, 362 work orders, as Tom and Priya]: the view called
-- jobs_work_order_planning_warnings(id) once per work order; each call ran its own queries over
-- work_order_v1, permits, vendors and inventory_buy_v1, and every table's row rule asked
-- foundation_current_client_id() again (about 25 times a call, about 0.4 ms each): 13-24 ms a work
-- order, about 6 s in all. scheduling_work_order_warnings (the certification part) is 35 ms for all.
--
-- What changes (no words, no order, no rule changes; add-only):
--   jobs_work_order_planning_lines_v1 (new, jobs' own; security invoker): every planning line of
--     every work order in one query, with grp/n1/n2 (the old ordering keys), out_only (a waits-for
--     line, shown only while the work order is out or done) and shows (shown now).
--   jobs_planning_warnings_for(work_order_id, as_out): reads that view for one work order, the same
--     lines in the same order (as_out: the packet, waits-for lines too).
--   jobs_work_order_warnings_v1: the planning lines come from that view in one pass (kind from the
--     line's group: 1 waits_for, 2 permit, 3 vendor, 4 to_buy; position 1000 + its place, as before).
--     The certification lines are unchanged (scheduling_work_order_warnings per work order).

create view public.jobs_work_order_planning_lines_v1 with (security_invoker = true) as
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

revoke all on public.jobs_work_order_planning_lines_v1 from public, anon, authenticated, service_role;
grant select on public.jobs_work_order_planning_lines_v1 to authenticated, service_role;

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
$$;

create or replace view public.jobs_work_order_warnings_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.number, x.kind, x.message, x.position
  from public.work_order_v1 w
  cross join lateral (
    select 'certification'::text as kind, regexp_replace(m.message, '^Warning: ', '') as message, m.position::integer
    from unnest(coalesce(public.scheduling_work_order_warnings(w.id), '{}'::text[])) with ordinality as m(message, position)
  ) x
  union all
  select l.work_order_id, l.job_id, l.number,
         case l.grp when 1 then 'waits_for' when 2 then 'permit' when 3 then 'vendor' else 'to_buy' end,
         l.message,
         (1000 + row_number() over (partition by l.work_order_id order by l.grp, l.n1, l.n2))::integer
  from public.jobs_work_order_planning_lines_v1 l
  where l.shows;
