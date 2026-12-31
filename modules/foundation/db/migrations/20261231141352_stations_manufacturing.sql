-- The `stations` and `manufacturing` permissions (Phase 6 slices 6.2 and 6.3,
-- modules/stations/SPEC.md and modules/manufacturing/SPEC.md; overseer 2026-12-31): who may manage
-- stations, keys and badges, and who may plan production. Admin on (always), office on, tech off.
--
-- Each belongs to its add-on (`add_on`), so foundation_person_permissions shows it on the
-- Permissions tab only while the business has that add-on on. No function changes. The other rows
-- are as in 20261231141252_manuals_permission.sql.
create or replace view public.foundation_permissions with (security_invoker = true) as
select code::text, label::text, sort_order::integer, office_default::boolean, tech_default::boolean,
       add_on::text
from (values
  ('customers',       'Add and change customers, sites, equipment; import',               10, true,  false, null),
  ('vendors',         'Add and change vendors',                                           15, true,  false, null),
  ('jobs',            'Add and change jobs and job types; mark someone else''s job done', 20, true,  false, null),
  ('schedule',        'Assign people, move and recall work',                              30, true,  false, null),
  ('stock',           'Receive stock, count stock, put parts on any job',                 40, true,  false, null),
  ('buy',             'Order and receive parts on the to-buy list',                       45, true,  false, null),
  ('billing',         'Invoices and payments: make, approve, void, record paid',          50, true,  false, null),
  ('quotes',          'Write quotes and change orders',                                   55, true,  false, null),
  ('approve_quotes',  'Approve quotes to send',                                           56, false, false, null),
  ('certifications',  'See and record other people''s certifications',                    60, true,  false, null),
  ('see_others_time', 'Read other people''s time entries',                                70, true,  false, null),
  ('see_sale_prices', 'See part sale prices',                                             80, true,  false, null),
  ('see_cost',        'See costs (parts, permits, outside work)',                         90, true,  false, null),
  ('ai_approve',      'Approve or skip AI suggestions',                                  100, true,  false, null),
  ('manuals',         'Add and archive manuals',                                         110, true,  false, 'manuals'),
  ('stations',        'Manage stations, keys and badges',                                120, true,  false, 'stations'),
  ('manufacturing',   'Plan production',                                                 130, true,  false, 'manufacturing')
) as l (code, label, sort_order, office_default, tech_default, add_on);

revoke all on public.foundation_permissions from public, anon, authenticated, service_role;
grant select on public.foundation_permissions to anon, authenticated, service_role;

update public.module_versions set version = '0.16.0', updated_at = now() where module = 'foundation';
