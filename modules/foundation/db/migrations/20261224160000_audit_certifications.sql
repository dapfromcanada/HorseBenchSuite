-- Audit rows about a person's certifications need the certifications permission (Derek, 2026-12-24,
-- outside audit D5: other people's certifications are personal, "HR and boss"; people's request).
-- Until now any office person read them. An admin still reads them all.
--
-- Also job_permit_costs, jobs' new table for a permit's cost (audit D6): as the permit (jobs or
-- schedule), and see_cost because the row holds a cost. Listed before that table is merged; a name
-- with no table changes nothing.
--
-- Everything else in both is as in 20261224010000_audit_log_permissions.sql.
--
-- And the permission's label says what it now decides: "See and record other people's
-- certifications" (overseer approved 2026-12-24). The rest of the list is as in
-- 20261223010000_buy_permission.sql.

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
    when table_name = 'person_certifications' then 'certifications'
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
      when 'certifications' then (select public.foundation_caller_can('certifications'))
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
create or replace view public.foundation_permissions with (security_invoker = true) as
select code::text, label::text, sort_order::integer, office_default::boolean, tech_default::boolean
from (values
  ('customers',       'Add and change customers, sites, equipment; import',               10, true,  false),
  ('vendors',         'Add and change vendors',                                           15, true,  false),
  ('jobs',            'Add and change jobs and job types; mark someone else''s job done', 20, true,  false),
  ('schedule',        'Assign people, move and recall work',                              30, true,  false),
  ('stock',           'Receive stock, count stock, put parts on any job',                 40, true,  false),
  ('buy',             'Order and receive parts on the to-buy list',                       45, true,  false),
  ('billing',         'Invoices and payments: make, approve, void, record paid',          50, true,  false),
  ('quotes',          'Write quotes and change orders',                                   55, true,  false),
  ('approve_quotes',  'Approve quotes to send',                                           56, false, false),
  ('certifications',  'See and record other people''s certifications',                    60, true,  false),
  ('see_others_time', 'Read other people''s time entries',                                70, true,  false),
  ('see_sale_prices', 'See part sale prices',                                             80, true,  false),
  ('see_cost',        'See part cost',                                                    90, true,  false),
  ('ai_approve',      'Approve or skip AI suggestions',                                  100, true,  false)
) as l (code, label, sort_order, office_default, tech_default);

revoke all on public.foundation_permissions from public, anon, authenticated, service_role;
grant select on public.foundation_permissions to anon, authenticated, service_role;

update public.module_versions set version = '0.14.4', updated_at = now() where module = 'foundation';
