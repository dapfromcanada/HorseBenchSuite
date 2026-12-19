-- ai: approving and skipping AI suggestions ask foundation_caller_can('ai_approve') (Phase 5 slice
-- 5.1, approved by Derek 2026-12-19; SPEC "Phase 5, slice 5.1: roles and switches"; foundation's
-- step 1, 20261219150000_roles_and_switches).
--
-- ai_approve_suggestion, ai_skip_suggestion and ai_approve_all now start with ai_require_approver():
--   1. ai_require_person(): signed in, ai turned on, AI on for the business (unchanged words);
--   2. a person, not an agent's token: "A person has to do this." (unchanged);
--   3. foundation_caller_can('ai_approve'): the person's switch, else the shop's default for their
--      role, else the built-in default (admin and office on, tech off). Without it: an office
--      person switched off gets "You can't approve AI suggestions. Ask an admin to turn it on for
--      you."; anyone else keeps "Only an admin or office staff can change the schedule." (a tech
--      by default, as before);
--   4. approving books the job through scheduling_assign as the caller, so approve and Approve all
--      also need scheduling's own check, scheduling_caller_can_change(). Without it the job would
--      be refused inside and the suggestion wrongly marked "out of date"; instead it is refused
--      first: an office person (schedule switched off) gets "You can't change the schedule. Ask an
--      admin to turn it on for you."; anyone else "Only an admin or office staff can change the
--      schedule.". Skipping books nothing and needs ai_approve only.
-- With no switches set, that is the same people and the same words as before, so every existing
-- test passes unchanged.
--
-- Unchanged on purpose (SPEC): pressing Suggest techs (ai_suggest_context, ai_require_scheduler:
-- office), reading suggestions (ai_suggestions_office: office and admin), the question-log read rule
-- (own or office), usage for everyone and AI settings (admin only).

create function public.ai_require_approver(books boolean)
returns public.users
language plpgsql
stable
set search_path = ''
as $$
declare
  who public.users := public.ai_require_person();
begin
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  if not public.foundation_caller_can('ai_approve') then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t approve AI suggestions. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  if books and not public.scheduling_caller_can_change() then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t change the schedule. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  return who;
end
$$;
revoke execute on function public.ai_require_approver(boolean) from public, anon, service_role;
grant execute on function public.ai_require_approver(boolean) to authenticated;

-- Approve one: scheduled, or marked stale with the SPEC's words.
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
  message := case when status = 'stale'
                  then 'This suggestion is out of date. Press Suggest techs again.' end;
  return next;
end
$$;
revoke execute on function public.ai_approve_suggestion(uuid) from public, anon, service_role;
grant execute on function public.ai_approve_suggestion(uuid) to authenticated;

-- Skip one.
create or replace function public.ai_skip_suggestion(id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  who public.users := public.ai_require_approver(false);
  s   public.ai_suggestions;
begin
  select * into s from public.ai_suggestions x
  where x.id = ai_skip_suggestion.id and x.client_id = who.client_id
  for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if s.status <> 'proposed' then
    raise exception 'This suggestion was already decided.' using errcode = '23514';
  end if;
  update public.ai_suggestions x set status = 'skipped', decided_by = who.id, decided_at = now()
  where x.id = s.id;
end
$$;
revoke execute on function public.ai_skip_suggestion(uuid) from public, anon, service_role;
grant execute on function public.ai_skip_suggestion(uuid) to authenticated;

-- Approve every still-proposed suggestion of one press, one at a time, each re-checked on its
-- own (in day and time order); one that no longer passes is marked stale and the rest go on.
create or replace function public.ai_approve_all(agent_log_id uuid)
returns table (scheduled integer, stale integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  who public.users := public.ai_require_approver(true);
  s   public.ai_suggestions;
  n_ok integer := 0;
  n_stale integer := 0;
begin
  if not exists (select 1 from public.agent_log l
                 where l.id = ai_approve_all.agent_log_id and l.client_id = who.client_id and l.kind = 'suggest') then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  for s in
    select * from public.ai_suggestions x
    where x.agent_log_id = ai_approve_all.agent_log_id and x.client_id = who.client_id and x.status = 'proposed'
    order by x.work_on, x.start_time, x.created_at, x.id
    for update
  loop
    if public.ai_decide_one(s, who) = 'approved' then
      n_ok := n_ok + 1;
    else
      n_stale := n_stale + 1;
    end if;
  end loop;
  scheduled := n_ok;
  stale := n_stale;
  return next;
end
$$;
revoke execute on function public.ai_approve_all(uuid) from public, anon, service_role;
grant execute on function public.ai_approve_all(uuid) to authenticated;

update public.module_versions set version = '0.4.0', updated_at = now() where module = 'ai';
