-- jobs, slice 5.7: the to-buy warning (Derek approved 2026-12-23, "Approve 5.7"; SPEC "Slice 5.7",
-- oversight/SPEC_DRAFT_5_7_to_buy.md). Warns, never blocks.
--
-- Changes (add-only):
--   jobs_planning_warnings_for(work_order_id, as_out): one more line, last, while the work order
--     has to-buy lines still requested or ordered (inventory_buy_v1), and the inventory add-on is
--     on for the business (foundation_module_is_on): "2 things still to buy: Anchor bolt 5/8 in
--     (ordered), Shims (requested)." / "1 thing still to buy: Shims (requested)." Lines in the
--     order they were asked for (then by name, for lines asked for in one save). It goes away when every line is received or cancelled.
--     Every other line is exactly as before (latest: 20261221120000_jobs_vendors.sql).
--   jobs_work_order_warnings_v1: kind 'to_buy' for that line (same columns, same rows otherwise).
--   The tablet packet gets it through jobs_packet_with_planning, which already appends
--     jobs_planning_warnings_for(.., true): no change there.
--   module_versions jobs 0.10.3
--
-- New words (for the overseer): "N things still to buy: ...", "1 thing still to buy: ...", each
-- line "<what> (<status>)", status in the list's own words (requested, ordered).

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
  ), buy as (
    select b.what, b.status, b.requested_at, b.id
    from w
    join public.inventory_buy_v1 b on b.work_order_id = w.id
    where b.status in ('requested', 'ordered')
      and public.foundation_module_is_on('inventory')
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
    union all
    select 4, 0, '',
           format('%s %s still to buy: %s.', count(*), case when count(*) = 1 then 'thing' else 'things' end,
                  string_agg(format('%s (%s)', buy.what, buy.status), ', ' order by buy.requested_at, buy.what, buy.id))
    from buy
    having count(*) > 0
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
                when m.message ~ '^[0-9]+ things? still to buy: ' then 'to_buy'
                else 'permit' end,
           m.message, 1000 + m.position::integer
    from unnest(public.jobs_work_order_planning_warnings(w.id)) with ordinality as m(message, position)
  ) x;

insert into public.module_versions (module, version) values ('jobs', '0.10.3')
  on conflict (module) do update set version = excluded.version, updated_at = now();
