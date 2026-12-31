-- money, explore fix #17 (Derek, 2026-12-30; SPEC "Explore fix #17"): Make job also passes the quote's
-- permit lines to jobs, which adds each as a needed permit on the new job, in the same step. Job 1361
-- from Q-1004 had no permit for its quoted "Building permit" line. Test: db/tests/quoted_permits.sql.
--
-- money_make_job is the same as in 20261222030000_money_quotes.sql, except the call to
-- jobs_add_quoted_permits after the work orders are matched.

create or replace function public.money_make_job(quote_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me      uuid := public.money_quote_client('quotes');
  q       public.money_quotes;
  job     uuid;
  n       integer;
  r       jsonb;
  w       jsonb;
  permits jsonb;
begin
  select * into q from public.money_quotes x where x.id = money_make_job.quote_id and x.client_id = me for update;
  if not found then
    raise exception 'That quote isn''t in this business.' using errcode = '42501';
  end if;
  if q.job_id is not null then
    select j.number into n from public.jobs j where j.id = q.job_id;
    raise exception '% already has job %.', public.money_quote_label(q.number), n using errcode = '23514';
  end if;
  if q.status <> 'accepted' then
    raise exception 'Only an accepted quote can become a job.' using errcode = '23514';
  end if;
  if q.job_type_id is null then
    raise exception 'Pick a job type for this quote before making the job.' using errcode = '23514';
  end if;
  r := public.jobs_make_job_from_quote(q.id, q.customer_id, q.site_id, q.equipment_id, q.job_type_id,
                                       coalesce(nullif(q.title, ''), public.money_quote_label(q.number)),
                                       null, public.money_planned_json(q.id, null));
  job := (r ->> 'job_id')::uuid;
  for w in select * from jsonb_array_elements(coalesce(r -> 'work_orders', '[]'::jsonb)) loop
    update public.money_planned_work_orders x set work_order_id = (w ->> 'work_order_id')::uuid
    where x.id = (w ->> 'planned_id')::uuid and x.quote_id = q.id;
  end loop;
  -- The permit lines, each with the work order made from its expected one (null when it has none).
  select jsonb_agg(jsonb_build_object('description', l.description,
                                      'cost_cents', round(l.qty * l.unit_price_cents)::integer,
                                      'work_order_id', p.work_order_id)
                   order by l.position, l.id)
  into permits
  from public.money_quote_lines l
  left join public.money_planned_work_orders p on p.id = l.planned_work_order_id and p.quote_id = q.id
  where l.quote_id = q.id and l.kind = 'permit';
  if permits is not null then
    perform public.jobs_add_quoted_permits(job, permits);
  end if;
  update public.money_quotes x set job_id = job where x.id = q.id;
  return job;
end
$$;

update public.module_versions set version = '0.6.6', updated_at = now() where module = 'money';
