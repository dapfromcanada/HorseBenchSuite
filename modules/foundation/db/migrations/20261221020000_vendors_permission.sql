-- Slice 5.4 (Derek approved 2026-12-21, "Approve 5.4"; oversight/SPEC_DRAFT_5_4_planning.md):
-- the `vendors` permission joins the fixed list. Admin on (an admin always has every permission),
-- office on, tech off. Label: "Add and change vendors". Sort order 15, next to customers, since the
-- Vendors list sits beside Customers on screen.
--
-- foundation_caller_can, foundation_person_can, the two set functions and
-- foundation_person_permissions all read this view, so nothing else changes: a shop default or a
-- person's switch for `vendors` works as for any other permission.
--
-- Version 0.10.0 (minor bump, approved in the overseer's note 2026-12-21).

create or replace view public.foundation_permissions with (security_invoker = true) as
select code::text, label::text, sort_order::integer, office_default::boolean, tech_default::boolean
from (values
  ('customers',       'Add and change customers, sites, equipment; import',               10, true, false),
  ('vendors',         'Add and change vendors',                                           15, true, false),
  ('jobs',            'Add and change jobs and job types; mark someone else''s job done', 20, true, false),
  ('schedule',        'Assign people, move and recall work',                              30, true, false),
  ('stock',           'Receive stock, count stock, put parts on any job',                 40, true, false),
  ('billing',         'Invoices and payments: make, approve, void, record paid',          50, true, false),
  ('certifications',  'Record other people''s certifications',                            60, true, false),
  ('see_others_time', 'Read other people''s time entries',                                70, true, false),
  ('see_sale_prices', 'See part sale prices',                                             80, true, false),
  ('see_cost',        'See part cost',                                                    90, true, false),
  ('ai_approve',      'Approve or skip AI suggestions',                                  100, true, false)
) as l (code, label, sort_order, office_default, tech_default);

revoke all on public.foundation_permissions from public, anon, authenticated, service_role;
grant select on public.foundation_permissions to anon, authenticated, service_role;

update public.module_versions set version = '0.10.0', updated_at = now() where module = 'foundation';
