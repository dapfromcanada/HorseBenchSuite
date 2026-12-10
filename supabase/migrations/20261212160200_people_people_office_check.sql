-- People's "who may change the matrix" check comes from foundation's one list (Derek, 2026-12-10,
-- outside audit B7; foundation SPEC "One 'is this person office?' check").
--
-- people_caller_can_edit() kept its own role in ('owner', 'office'). It now asks
-- foundation_caller_is_office(): an active admin or office person of an active business. Same
-- people, same answers; every people rule that checks the caller (people_check_app_writer, used
-- by each table's trigger) goes through this one function, so nothing else changes.
--
-- Not a role list, so unchanged: people_missing_certifications' "is the person being checked an
-- active member of this business" (about the person, not the caller).

create or replace function public.people_caller_can_edit()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_office()
$$;
