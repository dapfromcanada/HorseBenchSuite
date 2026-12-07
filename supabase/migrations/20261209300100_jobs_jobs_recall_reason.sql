-- jobs, Phase 2 slice (i) fix: jobs_mark_recalled needs a reason (overseer finding 57).
--
-- scheduling_recall already refuses a blank reason, but an admin or office person could call
-- jobs_mark_recalled directly and recall with none. Now it refuses too, with scheduling's words
-- (approved in scheduling's SPEC), checked right after who is calling and before the job's state.
-- Everything else is as in 20261209300000_jobs_phase2.sql.

create or replace function public.jobs_mark_recalled(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  why text := nullif(btrim(coalesce(jobs_mark_recalled.reason, '')), '');
  j   public.jobs;
  co  public.job_checkouts;
begin
  if me is null or not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  if why is null then
    raise exception 'Say why you''re recalling it.' using errcode = '23514';
  end if;
  select * into j from public.jobs x where x.id = jobs_mark_recalled.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into co from public.job_checkouts c where c.job_id = j.id and c.state = 'out' for update;
  if not found then
    raise exception 'This job isn''t out on a tablet.' using errcode = '23514';
  end if;
  update public.job_checkouts c
  set state = 'recalled', recalled_at = now(), recalled_by = auth.uid(), recall_reason = why
  where c.id = co.id;
  if j.status = 'checked_out' then
    update public.jobs x set status = 'scheduled' where x.id = j.id;
  end if;
end
$$;
revoke execute on function public.jobs_mark_recalled(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_mark_recalled(uuid, text) to authenticated;
