-- jobs: audit D9, first point (scheduling's note 2026-12-24, sent on by the overseer). As Priya, a
-- direct update put work order 2 of job 1352 on 2026-12-17 (today was 2026-12-24) and it saved,
-- status scheduled [measured by the audit]. jobs_work_orders_rules() never looked at work_on;
-- scheduling_assign refuses a past day, but the Work order form writes work_orders directly.
--
-- New trigger jobs_rules_past_day (before insert, or update of work_on; it fires after jobs_rules by
-- name, so those sentences come first): an app person can't put a work order on a day before the
-- business's today (foundation_client_today(client_id), never current_date), on a new work order or
-- when the day really changes. "Choose today or a later day." (scheduling's words, 23514). A work
-- order whose day has passed can still have its title or notes changed. Every kind of work order
-- (ours, outside, client) until Derek says otherwise. Our side (the seed, jobs' and scheduling's
-- security definer functions, work order 1 following its job) is not stopped.
-- No new words. module_versions jobs 0.10.6 (with the person rule, audit D3).

create function public.jobs_work_order_past_day_rule()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated')
     and new.work_on is not null
     and (tg_op = 'INSERT' or new.work_on is distinct from old.work_on)
     and new.work_on < public.foundation_client_today(new.client_id) then
    raise exception 'Choose today or a later day.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_work_order_past_day_rule() from public, anon, authenticated, service_role;

create trigger jobs_rules_past_day
  before insert or update of work_on on public.work_orders
  for each row execute function public.jobs_work_order_past_day_rule();

insert into public.module_versions (module, version) values ('jobs', '0.10.6')
  on conflict (module) do update set version = excluded.version, updated_at = now();
