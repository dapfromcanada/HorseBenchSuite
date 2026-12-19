-- money: the billing permission (Phase 5 slice 5.1, approved by Derek 2026-12-19; SPEC "Phase 5,
-- slice 5.1: roles and switches"; foundation's step 1, 20261219150000_roles_and_switches).
--
-- Every money table and function that asked "is office?" now asks
-- foundation_caller_can('billing'): the person's switch, else the shop's default for their role,
-- else the built-in default (admin and office on, tech off). With no switches set that is the same
-- people as before, so every existing test passes unchanged.
--   * money_require_office(): the row rules of money_invoices, money_invoice_lines and
--     money_payments (deleting a draft; direct line and payment writes, refused anyway).
--   * money_office_client(): called first by every changing function (draft, lines, approve, void,
--     payments).
--   * the read rule money_office_only on money_invoices, money_invoice_lines, money_payments (and
--     so money_invoice_v1 and money_job_invoice_v1, which read through it).
-- Kept by name: other functions, the generated types and the tests call them.
--
-- Unchanged on purpose: money settings stay with the office check (money_caller_is_office()):
-- their read rule, and money_settings_rules() and money_next_number_rules() (X2) now ask
-- money_require_settings_office(), which is what money_require_office() was. An office person
-- switched off still can't set a used next number: X2 counts through money_highest_number().
-- A tech switched on still can't read or change settings. The setup step (money_setup_status)
-- is the same for everyone, as before.
--
-- Refusal words, in this order: someone without billing: an office person switched off gets
-- "You can't work on invoices. Ask an admin to turn it on for you."; anyone else keeps
-- "Only the office can see invoices." (a tech by default, as before); then "A person has to do
-- this." Tests: db/tests/billing.sql.

-- Settings: what money_require_office() was.
create function public.money_require_settings_office()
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

revoke execute on function public.money_require_settings_office() from public;
grant execute on function public.money_require_settings_office() to anon, authenticated, service_role;

-- Billing, or the refusal in the caller's words.
create function public.money_require_billing()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_caller_can('billing') then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t work on invoices. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only the office can see invoices.' using errcode = '42501';
  end if;
end
$$;

revoke execute on function public.money_require_billing() from public;
grant execute on function public.money_require_billing() to anon, authenticated, service_role;

create or replace function public.money_require_office()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  perform public.money_require_billing();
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
  if me is null then
    raise exception 'Only the office can see invoices.' using errcode = '42501';
  end if;
  perform public.money_require_billing();
  perform public.money_require_person();
  return me;
end
$$;

-- The same as 20261212200000_money_explore_fixes.sql, with the first line asking
-- money_require_settings_office() instead of money_require_office().
create or replace function public.money_settings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    perform public.money_require_settings_office();
    if tg_op = 'DELETE' then
      raise exception 'Money settings can''t be removed. Change them instead.' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if new.currency is null then
    select c.currency into new.currency from public.clients c where c.id = new.client_id;
  end if;
  new.tax_name := nullif(btrim(coalesce(new.tax_name, '')), '');
  -- E14: never a number already given in this business (a void one included).
  if new.next_invoice_number is not null and new.next_invoice_number > 0 then
    while exists (select 1 from public.money_invoices i
                  where i.client_id = coalesce(new.client_id, public.foundation_current_client_id())
                    and i.number = new.next_invoice_number) loop
      new.next_invoice_number := new.next_invoice_number + 1;
    end loop;
  end if;
  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

-- The same as 20261218170000_money_phase4_blocks.sql (X2), with the settings check instead of
-- money_require_office().
create or replace function public.money_next_number_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  top integer;
begin
  if current_user not in ('anon', 'authenticated') then
    return new;                                   -- our side (the seed) isn't checked
  end if;
  -- The settings rule (and a person) first, as in money_rules, which fires after this one.
  perform public.money_require_settings_office();
  if new.next_invoice_number is null
     or (tg_op = 'UPDATE' and new.next_invoice_number is not distinct from old.next_invoice_number) then
    return new;
  end if;
  top := public.money_highest_number();
  if top is not null and new.next_invoice_number <= top then
    raise exception 'Invoice numbers already go up to %. Choose a number above %.', top, top using errcode = '23514';
  end if;
  return new;
end
$$;

-- The read rule: billing for invoices, lines and payments; settings keep the office check.
do $$
declare
  t text;
begin
  foreach t in array array['money_invoices', 'money_invoice_lines', 'money_payments'] loop
    execute format('drop policy money_office_only on public.%I', t);
    execute format('create policy money_office_only on public.%I as restrictive for all to anon, authenticated '
                   'using ((select public.foundation_caller_can(''billing''))) '
                   'with check ((select public.foundation_caller_can(''billing'')))', t);
  end loop;
end
$$;

update public.module_versions set version = '0.4.0', updated_at = now() where module = 'money';
