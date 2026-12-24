-- Every change needs a person (outside audit 2026-12-24, D3; Derek 2026-12-24: "All changes AI makes
-- need to be OK'd by us").
--
-- With an admin's token marked as an agent (hbs_agent), foundation_set_role_permission,
-- foundation_set_person_permission, foundation_set_person_role and foundation_set_person_status went
-- through: an agent could give itself, or anyone, every right.
--
-- 1. foundation_person_admin_client(): the admin check, then the person check.
-- 2. The six functions an admin changes people with use it. Nothing else in them changes.
-- 3. foundation_person_only(): the same check on the tables, for direct saves (business details,
--    one's own name) and for any function written later. Our side is not affected.
-- 4. version 0.14.3
--
-- The invite-user Edge Function works with the service key, so it asks for itself.

-- ---------------------------------------------------------------------------------------------
-- 1. An admin, and a person
-- ---------------------------------------------------------------------------------------------

-- The admin check comes first, so everyone else is still told "Only an admin can change this."
-- foundation_menu_admin_client() stays as it is: the reading functions use it, and an agent may read.
create function public.foundation_person_admin_client()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_menu_admin_client();
begin
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  return me;
end
$$;

revoke execute on function public.foundation_person_admin_client() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. The admin's functions (as before, but for the check; create or replace keeps the grants)
-- ---------------------------------------------------------------------------------------------

create or replace function public.foundation_set_person_permission(user_id uuid, permission text, is_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_person_admin_client();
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

create or replace function public.foundation_set_role_permission(role text, permission text, is_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_person_admin_client();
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

create or replace function public.foundation_set_person_role(user_id uuid, role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_person_admin_client();
  r  text := public.foundation_menu_person_role(me, foundation_set_person_role.user_id);
begin
  if foundation_set_person_role.role is null
     or not exists (select 1 from public.roles x where x.code = foundation_set_person_role.role) then
    raise exception 'There is no such role.' using errcode = 'P0002';
  end if;
  update public.users u set role = foundation_set_person_role.role
  where u.id = foundation_set_person_role.user_id and u.client_id = me
    and u.role is distinct from foundation_set_person_role.role;
end
$$;

create or replace function public.foundation_set_person_status(user_id uuid, status text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  me      uuid := public.foundation_person_admin_client();
  r       text := public.foundation_menu_person_role(me, foundation_set_person_status.user_id);
  now_status text;
  target  text;
begin
  if foundation_set_person_status.status is null
     or foundation_set_person_status.status not in ('active', 'disabled') then
    raise exception 'There is no such status.' using errcode = 'P0002';
  end if;
  perform public.foundation_lock_people(me);
  select u.status into now_status from public.users u
  where u.id = foundation_set_person_status.user_id and u.client_id = me
  for update;

  if foundation_set_person_status.status = 'disabled' then
    target := 'disabled';
  elsif now_status <> 'disabled' then
    return now_status;  -- already on (active or invited): nothing to change
  else
    target := case when exists (select 1 from auth.users a
                                where a.id = foundation_set_person_status.user_id
                                  and coalesce(a.encrypted_password, '') <> '')
                   then 'active' else 'invited' end;
  end if;

  update public.users u set status = target
  where u.id = foundation_set_person_status.user_id and u.client_id = me
    and u.status is distinct from target;
  if target <> 'disabled' then
    perform public.foundation_record_plan_overage(me, foundation_set_person_status.user_id, auth.uid());
  end if;
  return target;
end
$$;

create or replace function public.foundation_set_person_menu(user_id uuid, module_code text, shown boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me      uuid := public.foundation_person_admin_client();
  r       text := public.foundation_menu_person_role(me, foundation_set_person_menu.user_id);
  refusal text;
  dflt    boolean := true;
begin
  if foundation_set_person_menu.module_code = 'foundation'
     or not exists (select 1 from public.modules m where m.code = foundation_set_person_menu.module_code) then
    raise exception 'There is no such module.' using errcode = 'P0002';
  end if;
  if r = 'owner' then
    raise exception 'An admin always sees everything.' using errcode = '23514';
  end if;
  if foundation_set_person_menu.module_code = 'money' then
    refusal := public.foundation_money_refusal(me, foundation_set_person_menu.user_id);
    if refusal is not null and foundation_set_person_menu.shown then
      raise exception '%', refusal using errcode = '23514';
    end if;
    dflt := refusal is null;
  end if;

  if foundation_set_person_menu.shown is null or foundation_set_person_menu.shown = dflt then
    delete from public.person_menu pm
    where pm.client_id = me and pm.user_id = foundation_set_person_menu.user_id
      and pm.module_code = foundation_set_person_menu.module_code;
  else
    insert into public.person_menu as pm (client_id, user_id, module_code, shown)
    values (me, foundation_set_person_menu.user_id, foundation_set_person_menu.module_code,
            foundation_set_person_menu.shown)
    on conflict on constraint person_menu_pkey do update set shown = excluded.shown
      where pm.shown is distinct from excluded.shown;
  end if;
end
$$;

create or replace function public.foundation_reset_person_menu(user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_person_admin_client();
  r  text := public.foundation_menu_person_role(me, foundation_reset_person_menu.user_id);
begin
  delete from public.person_menu pm
  where pm.client_id = me and pm.user_id = foundation_reset_person_menu.user_id;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. The tables
-- ---------------------------------------------------------------------------------------------

-- For an app request only (foundation_request_is_app): our side, migrations and Supabase Auth's own
-- triggers go on as before. Named to run last, so the more exact refusals come first.
create function public.foundation_person_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.foundation_request_is_app() and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  return coalesce(new, old);
end
$$;

revoke execute on function public.foundation_person_only() from public, anon, authenticated, service_role;

create trigger foundation_z_person_only before insert or update or delete on public.clients
  for each row execute function public.foundation_person_only();
create trigger foundation_z_person_only before insert or update or delete on public.users
  for each row execute function public.foundation_person_only();
create trigger foundation_z_person_only before insert or update or delete on public.client_modules
  for each row execute function public.foundation_person_only();
create trigger foundation_z_person_only before insert or update or delete on public.person_menu
  for each row execute function public.foundation_person_only();
create trigger foundation_z_person_only before insert or update or delete on public.person_permissions
  for each row execute function public.foundation_person_only();
create trigger foundation_z_person_only before insert or update or delete on public.client_role_permissions
  for each row execute function public.foundation_person_only();

-- ---------------------------------------------------------------------------------------------
-- 4. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.14.3', updated_at = now() where module = 'foundation';