-- Scheduling uses foundation's one office check (Derek, 2026-12-10, outside audit B7; foundation
-- SPEC "One 'is this person office?' check").
--
-- Every scheduling rule that asks "may the caller change the schedule?" goes through
-- scheduling_caller_can_change() (scheduling_assign, scheduling_unassign, scheduling_cancel_job,
-- scheduling_recall). Until now it kept its own list, role in ('owner', 'office'). It now asks
-- foundation instead, so a new role can't be added to one list and missed in ours. Same name and
-- arguments, so nothing that calls it changes. Rules about the tech themselves (a tech sees their
-- own assignments) stay as they were.

create or replace function public.scheduling_caller_can_change()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_office()
$$;
