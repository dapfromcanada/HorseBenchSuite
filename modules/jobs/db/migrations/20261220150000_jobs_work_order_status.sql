-- Slice 5.2 fix (overseer, 2026-12-20; jobs SPEC statuses open / scheduled / done / cancelled).
-- Work order 2 and up is "scheduled" when it has a day and a supervisor, and "open" again when
-- either is taken away. Work order 1 still follows its job (jobs_job_work_orders_follow).
-- Done and cancelled never change here.
--
-- The day is ours (work_orders.work_on): a trigger follows it at once. The supervisor is
-- scheduling's (work_order_people): scheduling calls jobs_work_order_status_follow after its
-- people change (its own trigger, a later migration on its side).

-- Set one work order's status from its day and supervisor. Our side (security definer); not for
-- app users. Nothing happens for work order 1, a done or cancelled one, or one that isn't there.
create function public.jobs_work_order_status_follow(work_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  w    public.work_orders;
  want text;
begin
  select * into w from public.work_orders x where x.id = jobs_work_order_status_follow.work_order_id;
  if not found or w.number = 1 or w.status not in ('open', 'scheduled') then
    return;
  end if;
  want := case
            when w.work_on is not null
             and exists (select 1 from public.work_order_people p
                         where p.work_order_id = w.id and p.role = 'supervisor')
            then 'scheduled' else 'open' end;
  if want <> w.status then
    update public.work_orders x set status = want where x.id = w.id;
  end if;
end
$$;

revoke execute on function public.jobs_work_order_status_follow(uuid) from public, anon, authenticated, service_role;

-- The day changed (the Work order form, or our side): follow it.
create function public.jobs_work_order_day_follow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.jobs_work_order_status_follow(new.id);
  return null;
end
$$;

revoke execute on function public.jobs_work_order_day_follow() from public, anon, authenticated, service_role;

create trigger jobs_status_follows_day
  after update of work_on on public.work_orders
  for each row when (old.work_on is distinct from new.work_on and new.number <> 1)
  execute function public.jobs_work_order_day_follow();

-- Once: any work order 2 and up that already has a day and a supervisor.
select public.jobs_work_order_status_follow(w.id)
from public.work_orders w
where w.number <> 1 and w.status in ('open', 'scheduled');

-- module_versions
insert into public.module_versions (module, version) values ('jobs', '0.7.3')
  on conflict (module) do update set version = excluded.version, updated_at = now();
