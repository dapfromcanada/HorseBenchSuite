-- Audit rows follow the permissions of the table they came from (outside audit 2026-12-24, D2).
--
-- Since slice 5.1 money is read by permission, but audit_log still went by role. An office person
-- with billing, quotes, see_cost, see_sale_prices and vendors turned off read 1,198 invoice rows, 325
-- payments, part costs and vendor account numbers there.
--
-- 1. foundation_audit_rule(table_name): what a table's audit rows need.
-- 2. The read rule: still admins and office only, and now also the table's permission, see_cost for a
--    row that holds a cost, and see_sale_prices for a row that holds a sale price.
-- 3. foundation_audit() no longer keeps an account number, only that it was set, changed or cleared.
-- 4. version 0.14.2

-- ---------------------------------------------------------------------------------------------
-- 1. What a table's audit rows need
-- ---------------------------------------------------------------------------------------------

-- The same as the table's own read rule for an office person. Null: not listed, admins only, so a
-- new audited table is closed until someone adds it here (audit_permissions.sql fails until then).
create function public.foundation_audit_rule(table_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when table_name in ('money_invoices', 'money_invoice_lines', 'money_payments', 'money_outside_billing',
                        'money_outside_costs') then 'billing'
    when table_name in ('money_quotes', 'money_quote_lines', 'money_change_orders', 'money_quote_documents',
                        'money_planned_work_orders') then 'quotes'
    when table_name = 'work_order_vendor_costs' then 'see_cost'
    when table_name = 'vendors' then 'vendors'
    when table_name = 'job_time_entries' then 'see_others_time'
    when table_name in ('job_permits', 'job_permit_work_orders', 'work_order_documents') then 'jobs_or_schedule'
    when table_name in (
      'ai_settings', 'assignments', 'certification_kinds', 'client_role_permissions', 'clients',
      'customer_equipment', 'customer_sites', 'customers', 'inventory_buy_lines', 'inventory_items',
      'inventory_locations', 'inventory_moves', 'inventory_settings', 'job_checkins', 'job_checkouts',
      'job_notes', 'job_numbers', 'job_photos', 'job_type_certifications', 'job_types', 'jobs',
      'jobs_settings', 'money_settings', 'people_settings', 'person_certifications', 'person_menu',
      'person_permissions', 'users', 'work_order_certifications', 'work_order_people',
      'work_order_waits_for', 'work_orders') then 'office'
  end
$$;

revoke execute on function public.foundation_audit_rule(text) from public;
-- The read rule calls it as the signed-in person.
grant execute on function public.foundation_audit_rule(text) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. The read rule
-- ---------------------------------------------------------------------------------------------

-- Added to foundation_audit_office_only (admins and office) and the own-business rule; all must say
-- yes. An audit row is the whole row, so a cost can't be blanked: the row is hidden instead.
create policy foundation_audit_by_permission on public.audit_log
  as restrictive
  for select
  using (
    case public.foundation_audit_rule(table_name)
      when 'office'  then true
      when 'billing' then (select public.foundation_caller_can('billing'))
      when 'quotes'  then (select public.foundation_caller_can('quotes'))
      when 'see_cost' then (select public.foundation_caller_can('see_cost'))
      when 'vendors' then (select public.foundation_caller_can('vendors'))
      when 'jobs_or_schedule' then (select public.foundation_caller_can('jobs'))
                                or (select public.foundation_caller_can('schedule'))
      when 'see_others_time' then (select public.foundation_caller_can('see_others_time'))
      else (select public.foundation_caller_is_admin())
    end
    -- Any table: a row that holds a cost, or a sale price.
    and (coalesce(changes -> 'old' ->> 'cost_cents', changes -> 'new' ->> 'cost_cents',
                  changes -> 'old' ->> 'actual_cost_cents', changes -> 'new' ->> 'actual_cost_cents') is null
         or (select public.foundation_caller_can('see_cost')))
    and (coalesce(changes -> 'old' ->> 'price_cents', changes -> 'new' ->> 'price_cents') is null
         or (select public.foundation_caller_can('see_sale_prices')))
    -- Rows written before this migration may hold an account number, and the log can't be changed.
    and coalesce(changes -> 'old' ->> 'account_number', '(hidden)') in ('(hidden)', '(hidden, changed)')
    and coalesce(changes -> 'new' ->> 'account_number', '(hidden)') in ('(hidden)', '(hidden, changed)')
  );

-- ---------------------------------------------------------------------------------------------
-- 3. An account number is never kept
-- ---------------------------------------------------------------------------------------------

-- As before, but an account_number (any table's) is written as '(hidden)', or '(hidden, changed)'
-- when the save changed it to another one.
create or replace function public.foundation_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_row jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  new_row jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  r       jsonb := coalesce(new_row, old_row);
  reason  text  := nullif(current_setting('hbs.audit_reason', true), '');
  old_account text := old_row ->> 'account_number';
  new_account text := new_row ->> 'account_number';
begin
  if tg_op = 'UPDATE' and old_row = new_row then
    return null;  -- nothing changed
  end if;
  if old_account is not null then
    old_row := old_row || jsonb_build_object('account_number', '(hidden)');
  end if;
  if new_account is not null then
    new_row := new_row || jsonb_build_object('account_number',
      case when old_account is not null and old_account <> new_account then '(hidden, changed)' else '(hidden)' end);
  end if;
  insert into public.audit_log (client_id, actor_user_id, table_name, row_id, action, changes)
  values (
    coalesce((r ->> 'client_id')::uuid,
             case when tg_table_schema = 'public' and tg_table_name = 'clients'
                  then (r ->> 'id')::uuid end),
    auth.uid(),
    tg_table_name,
    r ->> 'id',
    lower(tg_op),
    jsonb_build_object('old', old_row, 'new', new_row)
      || case when reason is not null then jsonb_build_object('reason', reason) else '{}'::jsonb end
  );
  return null;
end
$$;

revoke execute on function public.foundation_audit() from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.14.2', updated_at = now() where module = 'foundation';
