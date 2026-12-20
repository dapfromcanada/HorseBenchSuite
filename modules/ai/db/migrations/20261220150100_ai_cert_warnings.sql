-- ai, Phase 5 slice 5.2 (Derek approved 2026-12-20; CLAUDE.md "certifications warn, never block";
-- scheduling 20261220140000_scheduling_work_orders). scheduling_assign now saves a person whose
-- certification is missing or expired, and the work order shows the warning. So approving such a
-- suggestion goes ahead (it used to be refused inside and marked "out of date"), and whoever
-- approved sees the warning:
--   - ai_approve_suggestion: status 'approved', message = the job's work order 1 warnings (from
--     scheduling_work_order_warnings, e.g. "Warning: Tom Kowalczyk can't do this job on Dec 22,
--     2026: Lockout/tagout expired on Dec 19, 2026."), joined by a space; null when none. Same
--     columns as before.
--   - ai_suggestion_warnings(agent_log_id), new: for Approve all, one row per warning on the
--     press's approved suggestions (suggestion_id, warning). Security invoker: the row rules of
--     ai_suggestion_v1 (admin and office) and work_order_v1 apply.
-- "Out of date" stays for what really is: the job scheduled or cancelled meanwhile, a clashing
-- timed job, the person turned off, and every other refusal from scheduling.
-- Version 0.5.0.

create or replace function public.ai_approve_suggestion(id uuid)
returns table (status text, message text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  who public.users := public.ai_require_approver(true);
  s   public.ai_suggestions;
begin
  select * into s from public.ai_suggestions x
  where x.id = ai_approve_suggestion.id and x.client_id = who.client_id
  for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if s.status <> 'proposed' then
    raise exception 'This suggestion was already decided.' using errcode = '23514';
  end if;
  status := public.ai_decide_one(s, who);
  if status = 'stale' then
    message := 'This suggestion is out of date. Press Suggest techs again.';
  else
    select nullif(array_to_string(public.scheduling_work_order_warnings(w.id), ' '), '') into message
    from public.work_order_v1 w
    where w.job_id = s.job_id and w.number = 1;
  end if;
  return next;
end
$$;
revoke execute on function public.ai_approve_suggestion(uuid) from public, anon, service_role;
grant execute on function public.ai_approve_suggestion(uuid) to authenticated;

create function public.ai_suggestion_warnings(agent_log_id uuid)
returns table (suggestion_id uuid, warning text)
language sql
stable
security invoker
set search_path = ''
as $$
  select s.id, wn.warning
  from public.ai_suggestion_v1 s
  join public.work_order_v1 w on w.job_id = s.job_id and w.number = 1
  cross join lateral unnest(public.scheduling_work_order_warnings(w.id)) with ordinality as wn(warning, n)
  where s.agent_log_id = ai_suggestion_warnings.agent_log_id and s.status = 'approved'
  order by s.work_on, s.start_time, s.id, wn.n
$$;
revoke execute on function public.ai_suggestion_warnings(uuid) from public, anon, service_role;
grant execute on function public.ai_suggestion_warnings(uuid) to authenticated;

update public.module_versions set version = '0.5.0', updated_at = now() where module = 'ai';