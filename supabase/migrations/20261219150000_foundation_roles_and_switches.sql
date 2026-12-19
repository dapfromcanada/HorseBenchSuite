-- Roles and switches (Phase 5 slice 5.1, approved by Derek 2026-12-19; SPEC "Phase 5, slice 5.1",
-- oversight/SPEC_DRAFT_5_1_roles_switches.md). Foundation builds step 1: the base every later
-- Phase 5 slice asks "can this person do X?".
--
-- Each person keeps a basic role (admin, office, tech). An admin can turn single permissions on or
-- off for one person, or change the shop's default for a role. With nobody's switches touched,
-- everyone can do exactly what they can today: the built-in defaults copy today's rules.
--
-- Three layers, first match wins:
--   1. the person's switch (person_permissions)
--   2. the shop's default for the role (client_role_permissions)
--   3. the built-in default (foundation_permissions)
-- An admin always has every permission, so a shop can never lock itself out.
--
-- 1. foundation_permissions: the fixed list (a view; migrations only)
-- 2. client_role_permissions, person_permissions (client data, audited, written only through 4)
-- 3. foundation_caller_can(permission)
-- 4. foundation_set_person_permission, foundation_set_role_permission (admin only, own business)
-- 5. foundation_person_permissions(user_id): one person's list, for people's Permissions tab
-- 6. version 0.9.0
--
-- foundation_caller_is_office() and foundation_caller_is_admin() are unchanged: each module
-- switches over in its own commit.

-- ---------------------------------------------------------------------------------------------
-- 1. The fixed list
-- ---------------------------------------------------------------------------------------------

-- Not client data: the same for everyone, readable by all, changed by migrations only. A view
-- over a fixed list rather than a table: foundation's isolation test (unchanged) requires every
-- public table to hold client data or be on its short "not client data" list, and a view can't be
-- written at all. Later slices add their rows with `create or replace view`. An admin's default
-- is always on, so it has no column. tech_default for see_sale_prices is off: inventory makes its
-- "Techs can see part prices" setting the shop default for techs when it switches over.
create view public.foundation_permissions with (security_invoker = true) as
select code::text, label::text, sort_order::integer, office_default::boolean, tech_default::boolean
from (values
  ('customers',       'Add and change customers, sites, equipment; import',               10, true, false),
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

-- ---------------------------------------------------------------------------------------------
-- 2. Shop defaults and person switches
-- ---------------------------------------------------------------------------------------------

-- Only the switches that are set; no row = "use the default". Like person_menu, they go when the
-- person or business goes (our side's undo only).
create table public.client_role_permissions (
  client_id  uuid    not null references public.clients (id) on delete cascade,
  role       text    not null references public.roles (code) check (role in ('office', 'tech')),
  permission text    not null,
  is_on      boolean not null,
  primary key (client_id, role, permission)
);

create table public.person_permissions (
  client_id  uuid    not null references public.clients (id) on delete cascade,
  user_id    uuid    not null references public.users (id) on delete cascade,
  permission text    not null,
  is_on      boolean not null,
  primary key (client_id, user_id, permission)
);

create index person_permissions_user_id_idx on public.person_permissions (user_id);

select public.foundation_protect_table('public.client_role_permissions');
select public.foundation_protect_table('public.person_permissions');

-- Reading: everyone in the business reads the shop defaults (they say what each role may do).
-- A person reads their own switches; admin and office read everyone's in the business.
create policy foundation_person_permissions_own_or_office on public.person_permissions
  as restrictive
  for select
  using (user_id = (select auth.uid()) or (select public.foundation_caller_is_office()));

-- Every write, for everyone: app users are refused (they write only through the functions in 4,
-- which run as the database and check the caller is an admin of the same business). For a person
-- switch: the person is in the row's business and isn't an admin. Named after
-- _foundation_client_id, so another business's client_id gets the wall's message first.
create function public.foundation_permission_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  r text;
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Only an admin can change this.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if not exists (select 1 from public.foundation_permissions fp where fp.code = new.permission) then
    raise exception 'There is no such permission.' using errcode = 'P0002';
  end if;
  if tg_table_name = 'person_permissions' then
    select u.role into r from public.users u where u.id = new.user_id and u.client_id = new.client_id;
    if not found then
      raise exception 'That person isn''t in this business.' using errcode = '42501';
    end if;
    if r = 'owner' then
      raise exception 'An admin always has every permission.' using errcode = '23514';
    end if;
  end if;
  return new;
end
$$;

create trigger foundation_permission_rules
  before insert or update or delete on public.client_role_permissions
  for each row execute function public.foundation_permission_rules();
create trigger foundation_permission_rules
  before insert or update or delete on public.person_permissions
  for each row execute function public.foundation_permission_rules();

create trigger foundation_audit
  after insert or update or delete on public.client_role_permissions
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.person_permissions
  for each row execute function public.foundation_audit();

revoke execute on function public.foundation_permission_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Can the signed-in person do this?
-- ---------------------------------------------------------------------------------------------

-- The check every module's office wrapper switches to. Not security definer: it reads only the
-- caller's own users row, their own switches and their business's defaults, which the row rules
-- already let them read (when another module's security definer function calls it, every read is
-- still pinned to auth.uid() and the caller's business). So nobody signed in gets false, not an
-- error. An unknown permission name raises an error first, for everyone: never a yes.
-- False for: nobody signed in, no users row, an invited or disabled person, a business that isn't
-- active, and the service key (no auth.uid()).
create function public.foundation_caller_can(permission text)
returns boolean
language plpgsql
stable
set search_path = ''
as $$
declare
  p  public.foundation_permissions;
  me public.users;
  v  boolean;
begin
  select * into p from public.foundation_permissions fp where fp.code = foundation_caller_can.permission;
  if not found then
    raise exception 'There is no such permission.' using errcode = 'P0002';
  end if;

  select * into me from public.users u
  where u.id = auth.uid()
    and u.client_id = public.foundation_current_client_id()
    and u.status = 'active';
  if not found then
    return false;
  end if;

  if me.role = 'owner' then
    return true;                                       -- an admin always
  end if;

  select pp.is_on into v from public.person_permissions pp
  where pp.client_id = me.client_id and pp.user_id = me.id and pp.permission = p.code;
  if found then
    return v;                                          -- 1. the person's switch
  end if;

  select crp.is_on into v from public.client_role_permissions crp
  where crp.client_id = me.client_id and crp.role = me.role and crp.permission = p.code;
  if found then
    return v;                                          -- 2. the shop's default for the role
  end if;

  return case me.role when 'office' then p.office_default   -- 3. the built-in default
                      when 'tech'   then p.tech_default
                      else false end;
end
$$;

revoke execute on function public.foundation_caller_can(text) from public;
-- Every module's row rules and functions call it as the signed-in person.
grant execute on function public.foundation_caller_can(text) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. The admin's functions
-- ---------------------------------------------------------------------------------------------

-- The permission, or the refusal.
create function public.foundation_permission_code(permission text)
returns text
language plpgsql
stable
set search_path = ''
as $$
begin
  if not exists (select 1 from public.foundation_permissions fp where fp.code = foundation_permission_code.permission) then
    raise exception 'There is no such permission.' using errcode = 'P0002';
  end if;
  return permission;
end
$$;

revoke execute on function public.foundation_permission_code(text) from public, anon, authenticated, service_role;

-- One person's switch: on, off, or null ("use the default", removes it). Admin only, same
-- business; never for an admin (an admin always has every permission).
create function public.foundation_set_person_permission(user_id uuid, permission text, is_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_menu_admin_client();
  r    text := public.foundation_menu_person_role(me, foundation_set_person_permission.user_id);
  code text := public.foundation_permission_code(foundation_set_person_permission.permission);
begin
  if r = 'owner' then
    raise exception 'An admin always has every permission.' using errcode = '23514';
  end if;
  if foundation_set_person_permission.is_on is null then
    delete from public.person_permissions pp
    where pp.client_id = me and pp.user_id = foundation_set_person_permission.user_id and pp.permission = code;
  else
    insert into public.person_permissions as pp (client_id, user_id, permission, is_on)
    values (me, foundation_set_person_permission.user_id, code, foundation_set_person_permission.is_on)
    on conflict on constraint person_permissions_pkey do update set is_on = excluded.is_on
      where pp.is_on is distinct from excluded.is_on;
  end if;
end
$$;

-- The shop's default for a role (office or tech): on, off, or null (back to the built-in default).
-- Admin only, own business.
create function public.foundation_set_role_permission(role text, permission text, is_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_menu_admin_client();
  code text := public.foundation_permission_code(foundation_set_role_permission.permission);
begin
  if foundation_set_role_permission.role = 'owner' then
    raise exception 'An admin always has every permission.' using errcode = '23514';
  end if;
  if foundation_set_role_permission.role is null
     or foundation_set_role_permission.role not in ('office', 'tech') then
    raise exception 'There is no such role.' using errcode = 'P0002';
  end if;
  if foundation_set_role_permission.is_on is null then
    delete from public.client_role_permissions crp
    where crp.client_id = me and crp.role = foundation_set_role_permission.role and crp.permission = code;
  else
    insert into public.client_role_permissions as crp (client_id, role, permission, is_on)
    values (me, foundation_set_role_permission.role, code, foundation_set_role_permission.is_on)
    on conflict on constraint client_role_permissions_pkey do update set is_on = excluded.is_on
      where crp.is_on is distinct from excluded.is_on;
  end if;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 5. One person's list (people's Permissions tab)
-- ---------------------------------------------------------------------------------------------

-- Each permission in the list's order: its label, the default for the person's role (shop default,
-- else built-in), their own choice (null: "use the default"), what they may do, and whether an
-- admin can change it (and why not). The person themself, and admin or office of the same
-- business, may read it; only an admin changes it (4).
create function public.foundation_person_permissions(user_id uuid)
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
  order by fp.sort_order;
end
$$;

revoke execute on function public.foundation_set_person_permission(uuid, text, boolean) from public, anon;
revoke execute on function public.foundation_set_role_permission(text, text, boolean) from public, anon;
revoke execute on function public.foundation_person_permissions(uuid) from public, anon;
-- Signed-in people get the plain refusal; nobody signed in can't call them at all.
grant execute on function public.foundation_set_person_permission(uuid, text, boolean) to authenticated, service_role;
grant execute on function public.foundation_set_role_permission(text, text, boolean) to authenticated, service_role;
grant execute on function public.foundation_person_permissions(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.9.0', updated_at = now() where module = 'foundation';
