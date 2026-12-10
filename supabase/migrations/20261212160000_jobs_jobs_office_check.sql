-- Jobs uses foundation's one office check (Derek, 2026-12-10, outside audit B7; foundation SPEC
-- "One 'is this person office?' check").
--
-- Every jobs rule that asks "is the caller an admin or office person?" goes through
-- jobs_caller_can_change() (jobs_require_changer, the row rules and the jobs_* functions). Until
-- now it kept its own list, role in ('owner', 'office'). It now asks foundation instead, so a new
-- role can't be added to one list and missed in ours. Same name and arguments, so nothing that
-- calls it changes. Rules about the tech themselves (the assigned person marking a job done, a
-- tech's own checkouts) stay as they were.

create or replace function public.jobs_caller_can_change()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_office()
$$;
