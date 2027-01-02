-- Audit rows of station_keys are read like badges: admins, and office people with the stations
-- permission (audit E11 follow-up; overseer 2027-01-01). key_hash is already hidden (0.17.1), so stations
-- can attach foundation_audit to the table after this. The function is otherwise as it was.
-- Test: db/tests/audit_station_keys.sql. Version 0.17.2.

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
    when table_name in ('badges', 'station_keys') then 'stations'
    when table_name in ('person_certifications', 'job_cert_warnings', 'mfg_order_steps') then 'certifications'
    when table_name in ('job_permits', 'job_permit_costs', 'job_permit_work_orders',
                        'work_order_documents') then 'jobs_or_schedule'
    when table_name in (
      'ai_settings', 'assignments', 'certification_kinds', 'client_role_permissions', 'clients',
      'customer_equipment', 'customer_sites', 'customers', 'inventory_buy_lines', 'inventory_items',
      'inventory_locations', 'inventory_moves', 'inventory_settings', 'job_checkins', 'job_checkouts',
      'job_notes', 'job_numbers', 'job_photos', 'job_type_certifications', 'job_types', 'jobs',
      'jobs_settings', 'manuals', 'mfg_bom_lines', 'mfg_orders', 'mfg_products', 'mfg_routing_steps',
      'money_settings', 'people_settings', 'person_menu',
      'person_permissions', 'stations', 'users', 'work_order_certifications', 'work_order_people',
      'work_order_waits_for', 'work_orders') then 'office'
  end
$$;

update public.module_versions set version = '0.17.2', updated_at = now() where module = 'foundation';
