-- Slice 5.7 (Derek approved 2026-12-23, "Approve 5.7"; oversight/SPEC_DRAFT_5_7_to_buy.md):
-- the `buy` permission joins the fixed list (slice 5.1 reserved the name).
--   buy  "Order and receive parts on the to-buy list"  admin always, office on, tech off
-- Sort order 45, right after stock (40), since the to-buy list lives under Inventory.
--
-- foundation_caller_can, foundation_person_can, the two set functions and
-- foundation_person_permissions all read this view, so nothing else changes.
--
-- Version 0.11.1 (patch bump, the overseer's note 2026-12-23).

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
  ('certifications',  'Record other people''s certifications',                            60, true,  false),
  ('see_others_time', 'Read other people''s time entries',                                70, true,  false),
  ('see_sale_prices', 'See part sale prices',                                             80, true,  false),
  ('see_cost',        'See part cost',                                                    90, true,  false),
  ('ai_approve',      'Approve or skip AI suggestions',                                  100, true,  false)
) as l (code, label, sort_order, office_default, tech_default);

revoke all on public.foundation_permissions from public, anon, authenticated, service_role;
grant select on public.foundation_permissions to anon, authenticated, service_role;

update public.module_versions set version = '0.11.1', updated_at = now() where module = 'foundation';
