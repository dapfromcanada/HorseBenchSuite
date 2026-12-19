-- Phase 5 slice 5.1 step 2: what people's Invite person and Person page need from foundation
-- (mail from people, 2026-12-19; oversight/SPEC_DRAFT_5_1_roles_switches.md, Screens and the
-- "Invite limit" test). users and plans are foundation's, so people changes them only through
-- these functions (docs/CONTRACTS.md: "Writing to another module's table: only through a
-- database function the owner provides").
--
-- 1. The plan's people limit. A seat is a person who is active or invited; a disabled person
--    holds none. Checked (under one lock per business, so two admins can't both take the last
--    seat) when an admin invites someone and when an admin turns someone back on. The plain
--    foundation_add_invited_user stays as it was: it is our side's own tool (backoffice, tests),
--    and HorseBenchSuite may add people past a plan ("Contact us to add more").
-- 2. foundation_set_person_role / foundation_set_person_status: admin only, own business, an
--    audit row each (the users table's audit trigger, with the admin as the actor).
-- 3. foundation_person_in_business: our side's lookup for invite-user's "Send invite again".

-- ---------------------------------------------------------------------------------------------
-- 1. The limit
-- ---------------------------------------------------------------------------------------------

-- The same lock foundation_users_rules takes for "at least one admin": one people change at a
-- time per business.
create function public.foundation_lock_people(client_id uuid)
returns void
language sql
set search_path = ''
as $$
  select pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(client_id::text, 0))
$$;

revoke execute on function public.foundation_lock_people(uuid) from public, anon, authenticated;
grant execute on function public.foundation_lock_people(uuid) to service_role;

-- Null when the business has room for one more person; else the sentence that says why not.
-- No such business: null (the caller's own check refuses it).
create function public.foundation_plan_refusal(client_id uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select case when (select count(*) from public.users u
                    where u.client_id = foundation_plan_refusal.client_id
                      and u.status in ('active', 'invited')) >= p.max_people
              then format('Your plan allows %s %s. Contact us to add more.', p.max_people,
                          case when p.max_people = 1 then 'person' else 'people' end)
         end
  from public.clients c
  join public.plans p on p.code = c.plan_code
  where c.id = foundation_plan_refusal.client_id
$$;

revoke execute on function public.foundation_plan_refusal(uuid) from public, anon, authenticated;
grant execute on function public.foundation_plan_refusal(uuid) to service_role;

-- invite-user's step 2: foundation_add_invited_user, inside the plan's limit.
create function public.foundation_add_invited_user_within_plan(
  client_id uuid,
  auth_id   uuid,
  email     text,
  full_name text,
  role      text
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  refusal text;
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  perform public.foundation_lock_people(foundation_add_invited_user_within_plan.client_id);
  refusal := public.foundation_plan_refusal(foundation_add_invited_user_within_plan.client_id);
  if refusal is not null then
    raise exception '%', refusal using errcode = '23514';
  end if;
  perform public.foundation_add_invited_user(
    foundation_add_invited_user_within_plan.client_id, foundation_add_invited_user_within_plan.auth_id,
    foundation_add_invited_user_within_plan.email, foundation_add_invited_user_within_plan.full_name,
    foundation_add_invited_user_within_plan.role);
end
$$;

revoke execute on function public.foundation_add_invited_user_within_plan(uuid, uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.foundation_add_invited_user_within_plan(uuid, uuid, text, text, text)
  to service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Change role, turn off, turn back on
-- ---------------------------------------------------------------------------------------------

-- Inside these security definer functions current_user is the owner, so foundation_users_rules
-- treats the update as our side: its admin check is done here instead (the same sentence), and
-- its "at least one admin" check still runs. auth.uid() is still the admin: the audit row names
-- them.
create function public.foundation_set_person_role(user_id uuid, role text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_menu_admin_client();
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

-- 'disabled' turns the person off; 'active' turns them back on: active if they have chosen a
-- password, else invited again (they can then be sent the invite again). Turning back on takes a
-- seat, so the plan's limit applies. Returns the status the person has now.
create function public.foundation_set_person_status(user_id uuid, status text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  me      uuid := public.foundation_menu_admin_client();
  r       text := public.foundation_menu_person_role(me, foundation_set_person_status.user_id);
  now_status text;
  target  text;
  refusal text;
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
    refusal := public.foundation_plan_refusal(me);
    if refusal is not null then
      raise exception '%', refusal using errcode = '23514';
    end if;
  end if;

  update public.users u set status = target
  where u.id = foundation_set_person_status.user_id and u.client_id = me
    and u.status is distinct from target;
  return target;
end
$$;

revoke execute on function public.foundation_set_person_role(uuid, text) from public, anon;
revoke execute on function public.foundation_set_person_status(uuid, text) from public, anon;
grant execute on function public.foundation_set_person_role(uuid, text) to authenticated, service_role;
grant execute on function public.foundation_set_person_status(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Our side's lookup for "Send invite again"
-- ---------------------------------------------------------------------------------------------

-- The person, if they are in this business; nothing otherwise (same answer for another
-- business's person and for nobody).
create function public.foundation_person_in_business(client_id uuid, user_id uuid)
returns table (email text, full_name text, status text)
language sql
stable
set search_path = ''
as $$
  select u.email, u.full_name, u.status
  from public.users u
  where u.id = foundation_person_in_business.user_id
    and u.client_id = foundation_person_in_business.client_id
$$;

revoke execute on function public.foundation_person_in_business(uuid, uuid) from public, anon, authenticated;
grant execute on function public.foundation_person_in_business(uuid, uuid) to service_role;
