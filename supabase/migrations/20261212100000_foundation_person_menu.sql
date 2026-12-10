-- Menu per person (Derek, 2026-12-10; foundation SPEC "Menu per person").
--
-- An admin chooses what each office person or tech sees in the menu, starting from their role's
-- defaults. The menu is tidiness, not a lock: nothing here gives or takes away data.
--
--   Role defaults (fixed, the same in every business): admin and office see every module;
--   a tech sees every module but Money (Money is never offered to a tech).
--   An admin's own menu can't be changed: always everything that is on and built.
--   A module that is off for the business, or not built yet (modules.built), is in no menu.
--   Foundation has no menu item (Derek, 2026-12-05).
--
-- 1. modules.built and foundation_mark_module_built   (how a module counts as "not built yet")
-- 2. person_menu: only the differences from the role default
-- 3. foundation_set_person_menu, foundation_reset_person_menu, foundation_person_menu
-- 4. foundation_my_modules() gains in_menu
-- 5. version 0.4.0

-- ---------------------------------------------------------------------------------------------
-- 1. Built or not
-- ---------------------------------------------------------------------------------------------

-- Off until the owning module says its screens work, so a newly registered module stays out of
-- every menu. foundation_register_module never changes it.
alter table public.modules add column built boolean not null default false;

update public.modules set built = true
where code in ('foundation', 'customers', 'people', 'jobs', 'scheduling', 'money', 'inventory');

-- Migrations only: a module calls it in the migration of the slice whose screens make it usable.
create function public.foundation_mark_module_built(code text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated', 'service_role') then
    raise exception 'Modules are added by HorseBenchSuite updates only.' using errcode = '42501';
  end if;
  update public.modules m set built = true where m.code = foundation_mark_module_built.code;
  if not found then
    raise exception 'There is no such module.' using errcode = 'P0002';
  end if;
end
$$;

revoke execute on function public.foundation_mark_module_built(text) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. person_menu
-- ---------------------------------------------------------------------------------------------

-- One row per choice that differs from the person's role default. Like client_modules, these
-- are switches, so they go when the person or business goes (our side's undo only).
create table public.person_menu (
  client_id   uuid    not null references public.clients (id) on delete cascade,
  user_id     uuid    not null references public.users (id) on delete cascade,
  module_code text    not null references public.modules (code),
  shown       boolean not null,
  primary key (client_id, user_id, module_code)
);

create index person_menu_user_id_idx on public.person_menu (user_id);

select public.foundation_protect_table('public.person_menu');

-- Every write, for everyone:
--   app users: refused; they write only through the functions below (which run as the database
--   and check the caller is an admin of the same business).
--   everyone: the person is in the row's business; no row for Foundation; none for an admin;
--   Money never shown to a tech.
-- Named after _foundation_client_id, so another business's client_id gets the wall's message first.
create function public.foundation_person_menu_rules()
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
  select u.role into r from public.users u where u.id = new.user_id and u.client_id = new.client_id;
  if not found then
    raise exception 'That person isn''t in this business.' using errcode = '42501';
  end if;
  if new.module_code = 'foundation' then
    raise exception 'There is no such module.' using errcode = 'P0002';
  end if;
  if r = 'owner' then
    raise exception 'An admin always sees everything.' using errcode = '23514';
  end if;
  if r = 'tech' and new.module_code = 'money' and new.shown then
    raise exception 'Money is only for the office.' using errcode = '23514';
  end if;
  return new;
end
$$;

create trigger foundation_person_menu_rules
  before insert or update or delete on public.person_menu
  for each row execute function public.foundation_person_menu_rules();

create trigger foundation_audit
  after insert or update or delete on public.person_menu
  for each row execute function public.foundation_audit();

revoke execute on function public.foundation_person_menu_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. The admin's functions
-- ---------------------------------------------------------------------------------------------

-- The signed-in admin's business, or the refusal. Inside these security definer functions the
-- caller still comes from the request (auth.uid()), never from current_user.
create function public.foundation_menu_admin_client()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or not exists (select 1 from public.users u
                               where u.id = auth.uid() and u.client_id = me and u.role = 'owner') then
    raise exception 'Only an admin can change this.' using errcode = '42501';
  end if;
  return me;
end
$$;

-- The person's role, if they are in this business; else the refusal.
create function public.foundation_menu_person_role(client_id uuid, user_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  r text;
begin
  select u.role into r from public.users u
  where u.id = foundation_menu_person_role.user_id and u.client_id = foundation_menu_person_role.client_id;
  if not found then
    raise exception 'That person isn''t in this business.' using errcode = '42501';
  end if;
  return r;
end
$$;

revoke execute on function public.foundation_menu_admin_client() from public, anon, authenticated, service_role;
revoke execute on function public.foundation_menu_person_role(uuid, uuid) from public, anon, authenticated, service_role;

-- Show or hide one module for one person. A choice equal to the role default (or null) removes
-- the stored choice. A module that is off or not built yet is accepted: it never shows anyway.
create function public.foundation_set_person_menu(user_id uuid, module_code text, shown boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_menu_admin_client();
  r    text := public.foundation_menu_person_role(me, foundation_set_person_menu.user_id);
  dflt boolean;
begin
  if foundation_set_person_menu.module_code = 'foundation'
     or not exists (select 1 from public.modules m where m.code = foundation_set_person_menu.module_code) then
    raise exception 'There is no such module.' using errcode = 'P0002';
  end if;
  if r = 'owner' then
    raise exception 'An admin always sees everything.' using errcode = '23514';
  end if;
  if r = 'tech' and foundation_set_person_menu.module_code = 'money' and foundation_set_person_menu.shown then
    raise exception 'Money is only for the office.' using errcode = '23514';
  end if;

  dflt := not (r = 'tech' and foundation_set_person_menu.module_code = 'money');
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

-- "Back to role defaults": every stored choice for that person goes.
create function public.foundation_reset_person_menu(user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_menu_admin_client();
  r  text := public.foundation_menu_person_role(me, foundation_reset_person_menu.user_id);
begin
  delete from public.person_menu pm
  where pm.client_id = me and pm.user_id = foundation_reset_person_menu.user_id;
end
$$;

-- For the admin screen: each module that is on and built for the business (no Foundation), with
-- the person's role default, their stored choice (null: none), what they see, and whether it can
-- be changed (and why not). Columns as people's Person page asked (overseer, 2026-12-10).
create function public.foundation_person_menu(user_id uuid)
returns table (module_code text, name text, role_default boolean, choice boolean, shown boolean,
               changeable boolean, reason text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_menu_admin_client();
  r  text := public.foundation_menu_person_role(me, foundation_person_menu.user_id);
begin
  return query
  select m.code, m.name,
         d.dflt,
         case when r = 'owner' then null else pm.shown end,
         case when r = 'owner' then true
              when r = 'tech' and m.code = 'money' then false
              else coalesce(pm.shown, d.dflt) end,
         not (r = 'owner' or (r = 'tech' and m.code = 'money')),
         case when r = 'owner' then 'An admin always sees everything.'
              when r = 'tech' and m.code = 'money' then 'Money is only for the office.' end
  from public.modules m
  cross join lateral (select not (r = 'tech' and m.code = 'money') as dflt) d
  left join public.person_menu pm
    on pm.client_id = me and pm.user_id = foundation_person_menu.user_id and pm.module_code = m.code
  where m.code <> 'foundation' and m.built
    and (m.core or exists (select 1 from public.client_modules cm
                           where cm.client_id = me and cm.module = m.code and cm.is_on))
  order by m.core desc, m.name;
end
$$;

revoke execute on function public.foundation_set_person_menu(uuid, text, boolean) from public;
revoke execute on function public.foundation_reset_person_menu(uuid) from public;
revoke execute on function public.foundation_person_menu(uuid) from public;
-- Everyone may call them, so they get the plain message instead of a bare "permission denied".
grant execute on function public.foundation_set_person_menu(uuid, text, boolean) to anon, authenticated, service_role;
grant execute on function public.foundation_reset_person_menu(uuid) to anon, authenticated, service_role;
grant execute on function public.foundation_person_menu(uuid) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. foundation_my_modules() gains in_menu
-- ---------------------------------------------------------------------------------------------

-- Same rows as before (every module on for the business, core first, then by name); in_menu says
-- whether the signed-in person's menu shows it: role default, then their choice, then "not built"
-- and Foundation hide it. The return type changes, so it is dropped and made again.
drop function public.foundation_my_modules();

create function public.foundation_my_modules()
returns table (code text, name text, core boolean, in_menu boolean)
language sql
stable
set search_path = ''
as $$
  select m.code, m.name, m.core,
         m.code <> 'foundation' and m.built
         and case when me.role = 'owner' then true
                  when me.role = 'tech' and m.code = 'money' then false
                  else coalesce(pm.shown, true) end
  from public.modules m
  cross join (select u.id, u.client_id, u.role from public.users u
              where u.id = auth.uid() and u.client_id = public.foundation_current_client_id()) me
  left join public.person_menu pm
    on pm.client_id = me.client_id and pm.user_id = me.id and pm.module_code = m.code
  where m.core or exists (select 1 from public.client_modules cm
                          where cm.client_id = me.client_id and cm.module = m.code and cm.is_on)
  order by m.core desc, m.name
$$;

revoke execute on function public.foundation_my_modules() from public;
grant execute on function public.foundation_my_modules() to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.4.0', updated_at = now() where module = 'foundation';
