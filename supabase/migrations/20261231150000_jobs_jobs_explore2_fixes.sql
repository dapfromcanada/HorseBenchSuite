-- Second exploratory pass (main e7d6189, 2026-12-31), jobs' database half. Words approved by the
-- overseer (Derek's 2026-12-31 go-ahead), mail 2026-12-31-overseer-explore2-fixes.md.
-- Tests: modules/jobs/db/tests/explore2_fixes.sql.
--
-- #5 A permit's name is at most 60 characters: "Keep the permit name to 60 characters or fewer."
--    On every insert and update of job_permits.kind (after jobs_rules trims it; triggers run in name
--    order). A quoted permit line longer than that never stops Make job: jobs_add_quoted_permits
--    names the permit with the line's first 60 characters and keeps the whole line in its notes.
--    Permits saved before this keep their names (only a change to the name is checked).
-- #6 Certifications apply to our own crew only. An outside or client work order keeps none:
--    a certification added to one is skipped (the job type's copy included), and a work order
--    changed to outside or client drops the ones it had (the audit log keeps them). Back to ours,
--    the office ticks again. Rows already there on outside or client work orders are removed.

-- ---------------------------------------------------------------- #5 the permit name
create function public.jobs_permit_kind_length()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if char_length(btrim(coalesce(new.kind, ''))) > 60 then
    raise exception 'Keep the permit name to 60 characters or fewer.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_permit_kind_length() from public, anon, authenticated, service_role;

create trigger jobs_rules_kind_length
  before insert or update of kind on public.job_permits
  for each row execute function public.jobs_permit_kind_length();

-- As 20261231120000_jobs_quoted_permits.sql, with the name cut to 60 and the whole line in notes.
create or replace function public.jobs_add_quoted_permits(job_id uuid, permits jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.jobs_quote_caller();
  list  jsonb := case when jsonb_typeof(jobs_add_quoted_permits.permits) = 'array' then jobs_add_quoted_permits.permits else '[]'::jsonb end;
  item  jsonb;
  words text;
  cents integer;
  wo    uuid;
  made  public.job_permits;
  added jsonb := '[]'::jsonb;
begin
  if not exists (select 1 from public.jobs x where x.id = jobs_add_quoted_permits.job_id and x.client_id = me) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  for item in select e.value from jsonb_array_elements(list) with ordinality as e(value, n) order by e.n loop
    words := coalesce(nullif(btrim(coalesce(item ->> 'description', '')), ''), 'Permit');
    cents := round(nullif(item ->> 'cost_cents', '')::numeric)::integer;
    if cents < 0 then
      cents := null;
    end if;
    wo := nullif(item ->> 'work_order_id', '')::uuid;
    insert into public.job_permits (client_id, job_id, kind, cost_cents, status, notes, created_by)
    values (me, jobs_add_quoted_permits.job_id, btrim(left(words, 60)), cents, 'needed',
            case when char_length(words) > 60 then words end, auth.uid())
    returning * into made;
    if wo is not null then
      insert into public.job_permit_work_orders (client_id, permit_id, work_order_id) values (me, made.id, wo);
    end if;
    added := added || jsonb_build_array(jsonb_build_object('permit_id', made.id, 'work_order_id', wo));
  end loop;
  return jsonb_build_object('permits', added);
end
$$;
revoke execute on function public.jobs_add_quoted_permits(uuid, jsonb) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------- #6 certifications, ours only
-- Runs before jobs_rules (name order): a certification for an outside or client work order is
-- skipped, not refused, so a save with ticks (or the job type's copy) still works.
create function public.jobs_work_order_certifications_ours_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if exists (select 1 from public.work_orders w where w.id = new.work_order_id and w.kind <> 'ours') then
    return null;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_work_order_certifications_ours_only() from public, anon, authenticated, service_role;

create trigger jobs_ours_only
  before insert or update of work_order_id on public.work_order_certifications
  for each row execute function public.jobs_work_order_certifications_ours_only();

-- A work order changed to outside or client drops its certifications, as our side (the person
-- changing the kind may change the work order; the audit log keeps the removed rows).
create function public.jobs_drop_work_order_certifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.work_order_certifications c where c.work_order_id = new.id;
  return null;
end
$$;
revoke execute on function public.jobs_drop_work_order_certifications() from public, anon, authenticated, service_role;

create trigger jobs_drop_certifications
  after insert or update of kind on public.work_orders
  for each row when (new.kind <> 'ours')
  execute function public.jobs_drop_work_order_certifications();

-- The Work order form's save, as 20261221120000_jobs_vendors.sql, plus: when the work order ends up
-- ours, the ticks sent are saved after the kind (a work order changed from outside or client back
-- to ours in one save keeps the office's ticks; saved before the kind they were skipped).
create or replace function public.jobs_save_work_order_plan(work_order_id uuid, job_id uuid, title text, work_on date,
                                                            start_time time, expected_minutes integer, notes text, kind_ids uuid[],
                                                            kind text, waits_for_ids uuid[], vendor_id uuid,
                                                            vendor_cost_cents integer, vendor_quote_good_until date)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  saved    uuid;
  now_kind text;
  wanted   uuid[] := array(select distinct k from unnest(coalesce(jobs_save_work_order_plan.kind_ids, '{}')) k where k is not null);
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
  if now_kind = 'ours' and jobs_save_work_order_plan.kind_ids is not null then
    insert into public.work_order_certifications (work_order_id, kind_id)
    select saved, k from unnest(wanted) k
    where not exists (select 1 from public.work_order_certifications c where c.work_order_id = saved and c.kind_id = k);
  end if;
  if jobs_save_work_order_plan.waits_for_ids is not null then
    perform public.jobs_set_waits_for(saved, jobs_save_work_order_plan.waits_for_ids);
  end if;
  return saved;
end
$$;

-- Rows already there on outside or client work orders.
delete from public.work_order_certifications c
using public.work_orders w
where w.id = c.work_order_id and w.kind <> 'ours';

insert into public.module_versions (module, version) values ('jobs', '0.10.13')
  on conflict (module) do update set version = excluded.version, updated_at = now();
