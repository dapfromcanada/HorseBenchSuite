-- jobs, explore #17 (Derek decided 2026-12-30, "Yes, add the permit"; SPEC "Explore fix #17"): when
-- a job is made from an accepted quote, each quote line of kind permit becomes a permit on the new
-- job, in the same all-or-nothing step. Before, job 1361 from Q-1004 had no permit for its quoted
-- "Building permit" line.
--
-- Adds (add-only; jobs_make_job_from_quote keeps its signature):
--   jobs_add_quoted_permits(job_id uuid, permits jsonb) -> jsonb
--     money's Make job calls it right after jobs_make_job_from_quote, in the same transaction.
--     permits: [{"description": text, "cost_cents": number, "work_order_id": uuid or null}].
--     For each: a job_permits row (kind = description, cost_cents rounded to whole cents, status
--     needed, created_by the signed-in person) and, when work_order_id is set, a
--     job_permit_work_orders row. A blank description reads "Permit"; a cost below 0 is left blank
--     (a quote line never blocks the job). Not an array, or [], does nothing.
--     Answers {"permits": [{"permit_id", "work_order_id"}]}, in the list's order.
--   module_versions jobs 0.10.12
--
-- Who: as jobs_make_job_from_quote. Execute revoked from everyone; money's own security definer
-- function calls it. It checks the signed-in person itself (jobs_quote_caller: a person of a
-- business who can change jobs), then that the job is that business's ("This record belongs to
-- another business."). The row rules check the rest: the work order is this business's and on the
-- same job ("That work order isn't on this permit's job.").
-- The permit warns like any other ("Building permit isn't approved yet."), never blocks.
-- Test: db/tests/quoted_permits.sql.

create function public.jobs_add_quoted_permits(job_id uuid, permits jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.jobs_quote_caller();
  list  jsonb := case when jsonb_typeof(jobs_add_quoted_permits.permits) = 'array'
                      then jobs_add_quoted_permits.permits else '[]'::jsonb end;
  item  jsonb;
  cents integer;
  wo    uuid;
  made  public.job_permits;
  added jsonb := '[]'::jsonb;
begin
  if not exists (select 1 from public.jobs x where x.id = jobs_add_quoted_permits.job_id and x.client_id = me) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;

  for item in select e.value from jsonb_array_elements(list) with ordinality as e(value, n) order by e.n loop
    cents := round(nullif(item ->> 'cost_cents', '')::numeric)::integer;
    if cents < 0 then
      cents := null;
    end if;
    wo := nullif(item ->> 'work_order_id', '')::uuid;

    insert into public.job_permits (client_id, job_id, kind, cost_cents, status, created_by)
    values (me, jobs_add_quoted_permits.job_id,
            coalesce(nullif(btrim(coalesce(item ->> 'description', '')), ''), 'Permit'),
            cents, 'needed', auth.uid())
    returning * into made;

    if wo is not null then
      insert into public.job_permit_work_orders (client_id, permit_id, work_order_id)
      values (me, made.id, wo);
    end if;

    added := added || jsonb_build_array(jsonb_build_object('permit_id', made.id, 'work_order_id', wo));
  end loop;

  return jsonb_build_object('permits', added);
end
$$;
revoke execute on function public.jobs_add_quoted_permits(uuid, jsonb) from public, anon, authenticated, service_role;

insert into public.module_versions (module, version) values ('jobs', '0.10.12')
  on conflict (module) do update set version = excluded.version, updated_at = now();
