-- The menu follows permissions (Phase 5 slice 5.1; shell's request, approved by the overseer,
-- 2026-12-19): Money shows for a person who has the 'billing' permission, not for "office".
--
-- Only Money changes. Customers and Scheduling stay shown to everyone, as today: their
-- permissions ('customers', 'schedule') are about adding and changing, and every tech reads
-- customers and the schedule without them. Tying those menu items to them would take
-- Customers and Scheduling out of every tech's menu, and the request says "keep today's menu
-- with the default switches". With the default switches nobody's menu changes: office and admins
-- have billing, techs don't.
--
-- Money's rule, everywhere it was "a tech never sees Money":
--   foundation_my_modules(): Money's in_menu = the caller may bill (foundation_caller_can), and
--     the person's own menu choice can still hide it. An invited person can't bill yet, so has no
--     Money until they choose a password (their menu isn't shown before that).
--   person_menu rules, foundation_set_person_menu, foundation_person_menu: Money can't be shown
--     to a person without billing. A tech without it keeps today's sentence ("Money is only for
--     the office."); an office person without it: "Money needs the invoices and payments
--     permission."
--
-- foundation_person_can(client_id, user_id, permission): one person's permission, the same
-- layers as foundation_caller_can (person's switch, shop default for the role, built-in default;
-- an admin always), for the admin's screens and the row rules, which ask about someone else.
-- Internal only. It ignores the person's status (an admin sets up an invited person's menu).

create function public.foundation_person_can(client_id uuid, user_id uuid, permission text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case when u.role = 'owner' then true
              else coalesce(pp.is_on, crp.is_on,
                            case u.role when 'office' then fp.office_default
                                        when 'tech'   then fp.tech_default
                                        else false end)
         end
  from public.users u
  join public.foundation_permissions fp on fp.code = foundation_person_can.permission
  left join public.person_permissions pp
    on pp.client_id = u.client_id and pp.user_id = u.id and pp.permission = fp.code
  left join public.client_role_permissions crp
    on crp.client_id = u.client_id and crp.role = u.role and crp.permission = fp.code
  where u.id = foundation_person_can.user_id and u.client_id = foundation_person_can.client_id
$$;

revoke execute on function public.foundation_person_can(uuid, uuid, text) from public, anon, authenticated, service_role;

-- Why Money can't be shown to this person (null: it can).
create function public.foundation_money_refusal(client_id uuid, user_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when coalesce(public.foundation_person_can(foundation_money_refusal.client_id,
                                                         foundation_money_refusal.user_id, 'billing'), false)
              then null
              when u.role = 'tech' then 'Money is only for the office.'
              else 'Money needs the invoices and payments permission.' end
  from public.users u
  where u.id = foundation_money_refusal.user_id and u.client_id = foundation_money_refusal.client_id
$$;

revoke execute on function public.foundation_money_refusal(uuid, uuid) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- The row rules on person_menu (every writer, our side too)
-- ---------------------------------------------------------------------------------------------

create or replace function public.foundation_person_menu_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  r       text;
  refusal text;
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
  if new.module_code = 'money' and new.shown then
    refusal := public.foundation_money_refusal(new.client_id, new.user_id);
    if refusal is not null then
      raise exception '%', refusal using errcode = '23514';
    end if;
  end if;
  return new;
end
$$;

revoke execute on function public.foundation_person_menu_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- The admin's functions
-- ---------------------------------------------------------------------------------------------

-- Show or hide one module for one person. A choice equal to the default (shown; for Money:
-- shown when the person may bill) or null removes the stored choice.
create or replace function public.foundation_set_person_menu(user_id uuid, module_code text, shown boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me      uuid := public.foundation_menu_admin_client();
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

-- For the admin screen: as before; Money's default, what shows, and whether it can be changed
-- now come from the person's billing permission.
create or replace function public.foundation_person_menu(user_id uuid)
returns table (module_code text, name text, role_default boolean, choice boolean, shown boolean,
               changeable boolean, reason text)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me    uuid := public.foundation_menu_admin_client();
  r     text := public.foundation_menu_person_role(me, foundation_person_menu.user_id);
  money text := public.foundation_money_refusal(me, foundation_person_menu.user_id);
begin
  return query
  select m.code, m.name,
         d.dflt,
         case when r = 'owner' then null else pm.shown end,
         case when r = 'owner' then true
              when d.blocked then false
              else coalesce(pm.shown, d.dflt) end,
         not (r = 'owner' or d.blocked),
         case when r = 'owner' then 'An admin always sees everything.'
              when d.blocked then money end
  from public.modules m
  cross join lateral (select (m.code = 'money' and money is not null) as blocked) b
  cross join lateral (select b.blocked, not b.blocked as dflt) d
  left join public.person_menu pm
    on pm.client_id = me and pm.user_id = foundation_person_menu.user_id and pm.module_code = m.code
  where m.code <> 'foundation' and m.built
    and (m.core or exists (select 1 from public.client_modules cm
                           where cm.client_id = me and cm.module = m.code and cm.is_on))
  order by m.core desc, m.name;
end
$$;

-- create or replace keeps the grants; restated so this file reads on its own.
revoke execute on function public.foundation_set_person_menu(uuid, text, boolean) from public;
revoke execute on function public.foundation_person_menu(uuid) from public;
grant execute on function public.foundation_set_person_menu(uuid, text, boolean) to anon, authenticated, service_role;
grant execute on function public.foundation_person_menu(uuid) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- The signed-in person's menu
-- ---------------------------------------------------------------------------------------------

-- Same rows and columns as before. Money: shown when the caller may bill (and their own choice
-- doesn't hide it); an admin always sees everything.
create or replace function public.foundation_my_modules()
returns table (code text, name text, core boolean, in_menu boolean)
language sql
stable
set search_path = ''
as $$
  select m.code, m.name, m.core,
         m.code <> 'foundation' and m.built
         and case when me.role = 'owner' then true
                  when m.code = 'money' then public.foundation_caller_can('billing') and coalesce(pm.shown, true)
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
