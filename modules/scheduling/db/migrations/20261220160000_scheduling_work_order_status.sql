-- scheduling, slice 5.2 fix (overseer and jobs, 2026-12-20): work order 2 and up is "scheduled"
-- when it has a day and a supervisor, and "open" again when the supervisor is taken off.
-- The day is jobs' (work_orders.work_on, its own trigger); the supervisor is ours, so after any
-- change to work_order_people we ask jobs to set the status (jobs_work_order_status_follow, jobs'
-- 20261220150000). That covers our three writers, work order 1's assignment trigger (jobs skips
-- work order 1: it follows its job) and our side. Done and cancelled never change.
--
-- Adds (add-only): function scheduling_work_order_people_follow(), trigger
-- scheduling_status_follow on work_order_people. No new words.

create function public.scheduling_work_order_people_follow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op <> 'INSERT' then
    perform public.jobs_work_order_status_follow(old.work_order_id);
  end if;
  if tg_op <> 'DELETE' and (tg_op = 'INSERT' or new.work_order_id is distinct from old.work_order_id) then
    perform public.jobs_work_order_status_follow(new.work_order_id);
  end if;
  return null;
end
$$;

revoke execute on function public.scheduling_work_order_people_follow() from public, anon, authenticated, service_role;

create trigger scheduling_status_follow
  after insert or update or delete on public.work_order_people
  for each row execute function public.scheduling_work_order_people_follow();
