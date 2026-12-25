-- money (2026-12-24, overseer; after audit D6): no wrong permit number for someone who can't read the
-- permits. jobs lets a caller read every permit with 'jobs' or 'schedule'; anyone else reads only the
-- ones on their own work orders, or none. This view reads as the caller, so quotes and see_cost alone
-- showed $0.00 or part of the cost. Test: db/tests/permit_unreadable.sql.
--
-- The view is the same as 20261224140000_money_permit_cost.sql, except that the permit row's actual,
-- cost and difference also need 'jobs' or 'schedule' (blank without). Same columns; security invoker.
create or replace view public.money_quoted_vs_actual_v1 with (security_invoker = true) as
  with jq as (
    select q.id as quote_id, q.job_id, q.hourly_rate_cents, q.currency, q.client_id,
           j.labour_minutes,
           public.foundation_caller_can('see_cost') as sees_cost,
           (public.foundation_caller_can('see_cost')
            and (public.foundation_caller_can('jobs') or public.foundation_caller_can('schedule'))) as sees_permit_cost
    from public.money_quotes q
    join public.jobs_job_v1 j on j.id = q.job_id
    where q.job_id is not null
  ),
  ql as (
    select jq.job_id, l.kind, sum(l.amount_cents) as cents, sum(l.qty) filter (where l.kind = 'labour') as hours
    from jq
    join public.money_quote_lines l
      on l.quote_id = jq.quote_id
      or l.change_order_id in (select o.id from public.money_change_orders o where o.job_id = jq.job_id and o.status = 'accepted')
    group by jq.job_id, l.kind
  ),
  labour as (
    select jq.job_id,
           coalesce(jq.labour_minutes,
                    (select sum(f.minutes) from public.jobs_field_work_v1 f
                     where f.job_id = jq.job_id and f.kind = 'time' and not coalesce(f.needs_review, false)), 0) / 60.0 as hours,
           coalesce(jq.hourly_rate_cents,
                    (select round(sum(l.amount_cents) / nullif(sum(l.qty), 0)) from ql x
                     join public.money_quote_lines l on l.quote_id = jq.quote_id and l.kind = 'labour'
                     where x.job_id = jq.job_id and x.kind = 'labour'),
                    (select s.labour_rate_cents_per_h from public.money_settings s where s.client_id = jq.client_id)) as rate
    from jq
  ),
  parts as (
    select jq.job_id, sum(ip.qty * ip.price_cents) as sale_cents,
           sum(ip.qty * c.cost_cents) as cost_cents
    from jq
    join public.inventory_job_parts_v1 ip on ip.job_id = jq.job_id and ip.kind = 'use' and not coalesce(ip.needs_review, false)
    left join (select it.id, max(it.cost_cents) as cost_cents from public.inventory_item_v1 it group by it.id) c on c.id = ip.item_id
    group by jq.job_id
  ),
  outside as (
    select jq.job_id,
           sum(coalesce(oc.actual_cost_cents, vc.cost_cents)) as cost_cents
    from jq
    join public.work_order_v1 w on w.job_id = jq.job_id and w.kind = 'outside' and w.status <> 'cancelled'
    left join public.money_outside_costs oc on oc.work_order_id = w.id
    left join public.work_order_vendor_costs vc on vc.work_order_id = w.id
    group by jq.job_id
  ),
  permits as (
    select jq.job_id, sum(pc.cost_cents) as cost_cents
    from jq
    join public.job_permits p on p.job_id = jq.job_id
    join public.job_permit_costs pc on pc.permit_id = p.id
    group by jq.job_id
  ),
  rows as (
    select jq.job_id, k.kind, k.position, jq.currency,
           coalesce(ql.cents, 0) as quoted_cents,
           case when k.kind = 'labour' then coalesce(ql.hours, 0) end as quoted_hours,
           case k.kind
             when 'labour' then round(lb.hours * lb.rate)
             when 'material' then coalesce(pt.sale_cents, 0)
             when 'outside' then case when jq.sees_cost then coalesce(os.cost_cents, 0) end
             when 'permit' then case when jq.sees_permit_cost then coalesce(pm.cost_cents, 0) end
           end as actual_cents,
           case when k.kind = 'labour' then lb.hours end as actual_hours,
           case when not jq.sees_cost then null
                when k.kind = 'material' then coalesce(pt.cost_cents, 0)
                when k.kind = 'outside' then coalesce(os.cost_cents, 0)
                when k.kind = 'permit' and jq.sees_permit_cost then coalesce(pm.cost_cents, 0) end as actual_cost_cents
    from jq
    cross join (values ('labour', 1), ('material', 2), ('outside', 3), ('permit', 4), ('other', 5)) k(kind, position)
    left join ql on ql.job_id = jq.job_id and ql.kind = k.kind
    left join labour lb on lb.job_id = jq.job_id
    left join parts pt on pt.job_id = jq.job_id
    left join outside os on os.job_id = jq.job_id
    left join permits pm on pm.job_id = jq.job_id
  )
  select r.job_id, r.kind, r.position,
         r.quoted_cents::integer as quoted_cents,
         trim_scale(round(r.quoted_hours, 2)) as quoted_hours,
         r.actual_cents::integer as actual_cents,
         trim_scale(round(r.actual_hours, 2)) as actual_hours,
         r.actual_cost_cents::integer as actual_cost_cents,
         (r.actual_cents - r.quoted_cents)::integer as difference_cents,
         r.currency
  from rows r;

update public.module_versions set version = '0.6.3', updated_at = now() where module = 'money';
