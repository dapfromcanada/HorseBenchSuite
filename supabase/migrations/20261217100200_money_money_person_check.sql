-- money: a person makes every money change (outside audit C2; Derek 2026-12-12; foundation SPEC
-- "A person approves"; contract §5).
--
-- Before: only money_approve asked "a person?". Now every change in money's row needs one:
-- settings, draft from a job, add/change/remove a line, delete a draft, approve, void, payments.
-- An app caller whose token carries the agent mark (foundation_caller_is_person() is false) is
-- refused with "A person has to do this." (42501). Reading stays allowed.
--
-- Where the check sits (the office check stays first, so a tech's agent is still told
-- "Only the office can see invoices."):
--   * money_require_office(): used only by the four tables' row rules, for app callers
--     (current_user anon/authenticated): direct settings writes, deleting a draft, and the
--     direct line and payment writes (which are refused anyway).
--   * money_office_client(): called first by every changing function (draft, lines, void,
--     payments; approve after its own person check). Security definer callers run as postgres,
--     so this one looks at the token, not the database role.
-- money_approve keeps its own first check and message, "A person has to approve this invoice."
-- (approved in slice k; rules.sql tests it).
-- Our side (postgres with no token, the seed) never passes through these app checks.

-- Same test, one place: foundation's.
create or replace function public.money_caller_is_person()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_caller_is_person()
$$;

create function public.money_require_person()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
end
$$;
revoke execute on function public.money_require_person() from public;
grant execute on function public.money_require_person() to anon, authenticated, service_role;

create or replace function public.money_require_office()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.money_caller_is_office() then
    raise exception 'Only the office can see invoices.' using errcode = '42501';
  end if;
  perform public.money_require_person();
end
$$;

create or replace function public.money_office_client()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or not public.money_caller_is_office() then
    raise exception 'Only the office can see invoices.' using errcode = '42501';
  end if;
  perform public.money_require_person();
  return me;
end
$$;

update public.module_versions set version = '0.2.0', updated_at = now() where module = 'money';
