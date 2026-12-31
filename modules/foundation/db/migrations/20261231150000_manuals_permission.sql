-- The `manuals` permission (Phase 6 slice 6.1, modules/manuals/SPEC.md; overseer 2026-12-31): who may
-- add and archive manuals. Admin on (always), office on, tech off.
--
-- 1. The fixed list gains `manuals`, last, and a new column `add_on`: the add-on a permission
--    belongs to, or null. The other rows are as in 20261224160000_audit_certifications.sql.
-- 2. foundation_person_permissions leaves out a permission whose add-on is off for the business,
--    so the Permissions tab shows this switch only with Manuals on. The rest is as in
--    20261219150000_roles_and_switches.sql.
--
-- foundation_caller_can('manuals') answers for the person only. Whether the add-on is on is a
-- separate question (foundation_module_is_on), with its own message in the manuals module.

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
  ('see_cost',        'See part cost',                                                    90, true,  false, null),
  ('ai_approve',      'Approve or skip AI suggestions',                                  100, true,  false, null),
  ('manuals',         'Add and archive manuals',                                         110, true,  false, 'manuals')
) as l (code, label, sort_order, office_default, tech_default, add_on);

revoke all on public.foundation_permissions from public, anon, authenticated, service_role;
grant select on public.foundation_permissions to anon, authenticated, service_role;

create or replace function public.foundation_person_permissions(user_id uuid)
returns table (permission text, label text, role_default boolean, choice boolean, allowed boolean,
               changeable boolean, reason text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  r  text;
begin
  if me is null or auth.uid() is null then
    raise exception 'Only an admin or the office can see other people''s permissions.' using errcode = '42501';
  end if;
  r := public.foundation_menu_person_role(me, foundation_person_permissions.user_id);
  if foundation_person_permissions.user_id is distinct from auth.uid()
     and not public.foundation_caller_is_office() then
    raise exception 'Only an admin or the office can see other people''s permissions.' using errcode = '42501';
  end if;

  return query
  select fp.code, fp.label,
         case when r = 'owner' then true
              else coalesce(crp.is_on, case r when 'office' then fp.office_default
                                               when 'tech' then fp.tech_default else false end) end,
         case when r = 'owner' then null else pp.is_on end,
         case when r = 'owner' then true
              else coalesce(pp.is_on, crp.is_on, case r when 'office' then fp.office_default
                                                         when 'tech' then fp.tech_default else false end) end,
         r <> 'owner',
         case when r = 'owner' then 'An admin always has every permission.' end
  from public.foundation_permissions fp
  left join public.client_role_permissions crp
    on crp.client_id = me and crp.role = r and crp.permission = fp.code
  left join public.person_permissions pp
    on pp.client_id = me and pp.user_id = foundation_person_permissions.user_id and pp.permission = fp.code
  -- An add-on's permission: only while the business has the add-on on.
  where fp.add_on is null or public.foundation_module_is_on(fp.add_on)
  order by fp.sort_order;
end
$$;

update public.module_versions set version = '0.15.0', updated_at = now() where module = 'foundation';
