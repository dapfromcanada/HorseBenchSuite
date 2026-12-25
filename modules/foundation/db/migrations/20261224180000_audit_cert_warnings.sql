-- Audit rows of jobs' new job_cert_warnings (a saved warning that names a person's certification
-- problem; Derek, 2026-12-24, outside audit D5): an admin, the certifications permission, and the
-- person named (overseer, 2026-12-24). The same rule as audit rows about people's certifications,
-- where the person now reads their own too, as on their own page. Techs still read no audit rows
-- (foundation_audit_office_only).
--
-- Everything else in both is as in 20261224160000_audit_certifications.sql.

create or replace function public.foundation_audit_rule(table_name text)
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
    when table_name in ('person_certifications', 'job_cert_warnings') then 'certifications'
    when table_name in ('job_permits', 'job_permit_costs', 'job_permit_work_orders',
                        'work_order_documents') then 'jobs_or_schedule'
    when table_name in (
      'ai_settings', 'assignments', 'certification_kinds', 'client_role_permissions', 'clients',
      'customer_equipment', 'customer_sites', 'customers', 'inventory_buy_lines', 'inventory_items',
      'inventory_locations', 'inventory_moves', 'inventory_settings', 'job_checkins', 'job_checkouts',
      'job_notes', 'job_numbers', 'job_photos', 'job_type_certifications', 'job_types', 'jobs',
      'jobs_settings', 'money_settings', 'people_settings', 'person_menu',
      'person_permissions', 'users', 'work_order_certifications', 'work_order_people',
      'work_order_waits_for', 'work_orders') then 'office'
  end
$$;

alter policy foundation_audit_by_permission on public.audit_log
  using (
    case public.foundation_audit_rule(table_name)
      when 'office'  then true
      when 'billing' then (select public.foundation_caller_can('billing'))
      when 'quotes'  then (select public.foundation_caller_can('quotes'))
      when 'see_cost' then (select public.foundation_caller_can('see_cost'))
      when 'vendors' then (select public.foundation_caller_can('vendors'))
      when 'jobs_or_schedule' then (select public.foundation_caller_can('jobs'))
                                or (select public.foundation_caller_can('schedule'))
      -- Or the row is about the caller, before and after the change.
      when 'certifications' then (select public.foundation_caller_can('certifications'))
        or (coalesce(changes -> 'old' ->> 'user_id', changes -> 'new' ->> 'user_id') = (select auth.uid())::text
            and coalesce(changes -> 'new' ->> 'user_id', changes -> 'old' ->> 'user_id') = (select auth.uid())::text)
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

update public.module_versions set version = '0.14.5', updated_at = now() where module = 'foundation';
