-- A person approves: one "is this a person?" check (Derek, 2026-12-12, outside audit C2;
-- SPEC section "A person approves").
--
-- Contract §5: agents propose; people approve anything touching money, customers, schedules or
-- certifications. Every module's changing functions and row rules require this check; each
-- switches over in its own commit (money's money_caller_is_person() then calls this one).
--
--   foundation_caller_is_person(): true only for a signed-in person: the `authenticated` role in
--     the token, a user id, and no agent mark (`hbs_agent: true`, at the top level or in
--     `app_metadata`). False for agents, anonymous callers and our side (the service key, or
--     postgres with no token).
--
-- Same test as money_caller_is_person() (money 20261209700000_money_phase3.sql).

create function public.foundation_caller_is_person()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(auth.jwt() ->> 'role', '') = 'authenticated'
     and auth.uid() is not null
     and coalesce(auth.jwt() ->> 'hbs_agent', 'false') <> 'true'
     and coalesce(auth.jwt() -> 'app_metadata' ->> 'hbs_agent', 'false') <> 'true'
$$;

revoke execute on function public.foundation_caller_is_person() from public;
-- Anonymous callers get false rather than an error, like foundation_caller_is_office().
grant execute on function public.foundation_caller_is_person() to anon, authenticated, service_role;

update public.module_versions set version = '0.6.0', updated_at = now() where module = 'foundation';
