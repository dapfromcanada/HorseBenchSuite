-- Audit rules for the Phase 6 tables, and a device key's hash never kept (Phase 6 outside audit, E11;
-- overseer 2027-01-01). manuals, stations and manufacturing attach foundation_audit to their tables.
--
-- 1. foundation_audit_rule knows eight more tables, each as the table's own read rule for an office
--    person: manuals, stations, mfg_products, mfg_bom_lines, mfg_routing_steps, mfg_orders: office.
--    badges: the stations permission (new rule 'stations'), since a badge code is for people who
--    manage stations. mfg_order_steps: certifications, since its warnings can name a person's
--    certification gap (Derek, 2026-12-24).
-- 2. The read rule: 'stations'; 'certifications' also knows the person by person_id; and no row that
--    holds a key hash is read.
-- 3. foundation_audit() hides key_hash as it hides account_number, so station_keys can be audited.
-- 4. version 0.17.1
--
-- Everything else in all three is as it was. manual_pages has no rule on purpose: it isn't audited.

-- ---------------------------------------------------------------------------------------------
-- 1. What a table's audit rows need
-- ---------------------------------------------------------------------------------------------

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
    when table_name = 'badges' then 'stations'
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

-- ---------------------------------------------------------------------------------------------
-- 2. The read rule
-- ---------------------------------------------------------------------------------------------

alter policy foundation_audit_by_permission on public.audit_log
  using (
    case public.foundation_audit_rule(table_name)
      when 'office'  then true
      when 'billing' then (select public.foundation_caller_can('billing'))
      when 'quotes'  then (select public.foundation_caller_can('quotes'))
      when 'see_cost' then (select public.foundation_caller_can('see_cost'))
      when 'vendors' then (select public.foundation_caller_can('vendors'))
      when 'stations' then (select public.foundation_caller_can('stations'))
      when 'jobs_or_schedule' then (select public.foundation_caller_can('jobs'))
                                or (select public.foundation_caller_can('schedule'))
      -- Or the row is about the caller, before and after the change (user_id, or manufacturing's
      -- person_id).
      when 'certifications' then (select public.foundation_caller_can('certifications'))
        or (coalesce(changes -> 'old' ->> 'user_id', changes -> 'old' ->> 'person_id',
                     changes -> 'new' ->> 'user_id', changes -> 'new' ->> 'person_id') = (select auth.uid())::text
            and coalesce(changes -> 'new' ->> 'user_id', changes -> 'new' ->> 'person_id',
                         changes -> 'old' ->> 'user_id', changes -> 'old' ->> 'person_id') = (select auth.uid())::text)
      when 'see_others_time' then (select public.foundation_caller_can('see_others_time'))
      else (select public.foundation_caller_is_admin())
    end
    -- Any table: a row that holds a cost, or a sale price.
    and (coalesce(changes -> 'old' ->> 'cost_cents', changes -> 'new' ->> 'cost_cents',
                  changes -> 'old' ->> 'actual_cost_cents', changes -> 'new' ->> 'actual_cost_cents') is null
         or (select public.foundation_caller_can('see_cost')))
    and (coalesce(changes -> 'old' ->> 'price_cents', changes -> 'new' ->> 'price_cents') is null
         or (select public.foundation_caller_can('see_sale_prices')))
    -- Rows written before 0.14.2 may hold an account number, and the log can't be changed. A key hash
    -- was never kept; the same check holds it that way.
    and coalesce(changes -> 'old' ->> 'account_number', '(hidden)') in ('(hidden)', '(hidden, changed)')
    and coalesce(changes -> 'new' ->> 'account_number', '(hidden)') in ('(hidden)', '(hidden, changed)')
    and coalesce(changes -> 'old' ->> 'key_hash', '(hidden)') in ('(hidden)', '(hidden, changed)')
    and coalesce(changes -> 'new' ->> 'key_hash', '(hidden)') in ('(hidden)', '(hidden, changed)')
  );

-- ---------------------------------------------------------------------------------------------
-- 3. An account number or a key hash is never kept
-- ---------------------------------------------------------------------------------------------

-- As before, but for both columns (any table's): written as '(hidden)', or '(hidden, changed)' when
-- the save changed it to another one.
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
  secret  text;
  was     text;
  now_is  text;
begin
  if tg_op = 'UPDATE' and old_row = new_row then
    return null;  -- nothing changed
  end if;
  foreach secret in array array['account_number', 'key_hash'] loop
    was := old_row ->> secret;
    now_is := new_row ->> secret;
    if was is not null then
      old_row := old_row || jsonb_build_object(secret, '(hidden)');
    end if;
    if now_is is not null then
      new_row := new_row || jsonb_build_object(secret,
        case when was is not null and was <> now_is then '(hidden, changed)' else '(hidden)' end);
    end if;
  end loop;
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

update public.module_versions set version = '0.17.1', updated_at = now() where module = 'foundation';