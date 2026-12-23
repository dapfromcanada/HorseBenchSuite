-- Slice 5.10 (Derek approved 2026-12-23): past the plan's people limit is saved and recorded,
-- and Cancel invite.
--
-- 1. foundation_plan_overages: one row each time a save leaves a shop over its plan (an invite,
--    or Turn back on). No shop reads, adds, changes or deletes a row, its own included: it is a
--    protected client table (client_id, fill-in trigger, the four row rules, so isolation.sql
--    sweeps it like any other) plus one restrictive rule that allows nothing to app users.
--    Rows are written only by the functions below. Our side (service key: backoffice) reads them
--    and sets emailed_at once it has emailed us. No foreign keys to users on purpose: the record
--    outlives the person, and a row pointing at someone mustn't block Cancel invite.
-- 2. foundation_add_invited_user_within_plan no longer refuses at the limit. A new 6-argument
--    form records who invited (by_user_id); the 5-argument form stays and records nobody.
-- 3. foundation_set_person_status: Turn back on past the limit is saved and recorded.
-- 4. foundation_plan_over_sentence(client_id): the sentence the admin sees, or null.
-- 5. foundation_cancel_invite_refusal(client_id, user_id): why an invite can't be cancelled, or
--    null. invite-user then does our side's undo (directory, foundation_undo_invited_user, Auth).
-- 6. foundation_undo_plan_overage(person_id): an invite rolled back mid-way takes its (not yet
--    emailed) overage row with it. A later Cancel invite keeps the row: the shop did go over.
-- foundation_plan_refusal stays as it is; invite-user no longer calls it.
--
-- Also: foundation 0.13.0.

-- ---------------------------------------------------------------------------------------------
-- 1. The overage record
-- ---------------------------------------------------------------------------------------------

create table public.foundation_plan_overages (
  id              uuid primary key default gen_random_uuid(),
  client_id       uuid not null references public.clients (id),
  person_id       uuid,
  people_count    integer not null check (people_count > 0),
  plan_max_people integer not null check (plan_max_people > 0),
  by_user_id      uuid,
  at              timestamptz not null default now(),
  emailed_at      timestamptz
);

create index foundation_plan_overages_unsent_idx on public.foundation_plan_overages (at)
  where emailed_at is null;

select public.foundation_protect_table('public.foundation_plan_overages');

-- On top of the four row rules: nothing at all for app users, their own shop's rows included.
create policy foundation_plan_overages_our_side_only on public.foundation_plan_overages
  as restrictive for all to anon, authenticated
  using (false) with check (false);

-- The row rules do the refusing (so the client wall's own checks run on this table like any
-- other); our side reads and marks rows emailed, nothing more.
revoke all on public.foundation_plan_overages from public, anon, authenticated, service_role;
grant select, insert, update, delete on public.foundation_plan_overages to anon, authenticated;
grant select on public.foundation_plan_overages to service_role;
grant update (emailed_at) on public.foundation_plan_overages to service_role;

comment on table public.foundation_plan_overages is
  'One row each time a save leaves a shop over its plan (slice 5.10). Our side only: no shop reads it. Backoffice emails us and sets emailed_at.';

-- Writes the overage row if the shop is now over its plan. Call it after the save, under
-- foundation_lock_people. Returns true when a row was written.
create function public.foundation_record_plan_overage(client_id uuid, person_id uuid, by_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  seats integer;
  max_p integer;
begin
  select p.max_people into max_p
  from public.clients c join public.plans p on p.code = c.plan_code
  where c.id = foundation_record_plan_overage.client_id;
  select count(*) into seats from public.users u
  where u.client_id = foundation_record_plan_overage.client_id and u.status in ('active', 'invited');
  if max_p is null or seats <= max_p then
    return false;
  end if;
  insert into public.foundation_plan_overages (client_id, person_id, people_count, plan_max_people, by_user_id)
  values (foundation_record_plan_overage.client_id, foundation_record_plan_overage.person_id, seats, max_p,
          foundation_record_plan_overage.by_user_id);
  return true;
end
$$;

-- invite-user's step 2 runs as service_role (foundation_add_invited_user_within_plan is not a
-- security definer), so our side may call it; app users never.
revoke execute on function public.foundation_record_plan_overage(uuid, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.foundation_record_plan_overage(uuid, uuid, uuid) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Invite: saved past the limit, and recorded
-- ---------------------------------------------------------------------------------------------

create function public.foundation_add_invited_user_within_plan(
  client_id  uuid,
  auth_id    uuid,
  email      text,
  full_name  text,
  role       text,
  by_user_id uuid
)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  perform public.foundation_lock_people(foundation_add_invited_user_within_plan.client_id);
  perform public.foundation_add_invited_user(
    foundation_add_invited_user_within_plan.client_id, foundation_add_invited_user_within_plan.auth_id,
    foundation_add_invited_user_within_plan.email, foundation_add_invited_user_within_plan.full_name,
    foundation_add_invited_user_within_plan.role);
  perform public.foundation_record_plan_overage(
    foundation_add_invited_user_within_plan.client_id, foundation_add_invited_user_within_plan.auth_id,
    foundation_add_invited_user_within_plan.by_user_id);
end
$$;

revoke execute on function public.foundation_add_invited_user_within_plan(uuid, uuid, text, text, text, uuid)
  from public, anon, authenticated;
grant execute on function public.foundation_add_invited_user_within_plan(uuid, uuid, text, text, text, uuid)
  to service_role;

-- The 5-argument form (slice 5.1) stays for our side's own tools: the same, recorded by nobody.
create or replace function public.foundation_add_invited_user_within_plan(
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
begin
  perform public.foundation_add_invited_user_within_plan(
    foundation_add_invited_user_within_plan.client_id, foundation_add_invited_user_within_plan.auth_id,
    foundation_add_invited_user_within_plan.email, foundation_add_invited_user_within_plan.full_name,
    foundation_add_invited_user_within_plan.role, null::uuid);
end
$$;

revoke execute on function public.foundation_add_invited_user_within_plan(uuid, uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.foundation_add_invited_user_within_plan(uuid, uuid, text, text, text)
  to service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Turn back on: saved past the limit, and recorded
-- ---------------------------------------------------------------------------------------------

-- 'disabled' turns the person off; 'active' turns them back on: active if they have chosen a
-- password, else invited again. Turning back on takes a seat: past the plan it is saved and an
-- overage row is written (by the admin). Returns the status the person has now.
create or replace function public.foundation_set_person_status(user_id uuid, status text)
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

-- create or replace keeps the grants; restated so this file reads on its own.
revoke execute on function public.foundation_set_person_status(uuid, text) from public, anon;
grant execute on function public.foundation_set_person_status(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. The sentence
-- ---------------------------------------------------------------------------------------------

-- Our side names the shop; an admin names nothing (or their own shop). Null within the plan.
-- A security definer can't use foundation_is_our_side() (current_user is the owner here), so
-- the caller is told apart by the request's own claims: a signed-in person (a role of
-- "authenticated" or a user id) is always held to their own shop, as an admin.
create function public.foundation_plan_over_sentence(client_id uuid default null)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  claims text := nullif(current_setting('request.jwt.claims', true), '');
  shop  uuid;
  seats integer;
  max_p integer;
begin
  if auth.uid() is null and coalesce(claims::jsonb ->> 'role', '') in ('', 'service_role') then
    shop := foundation_plan_over_sentence.client_id;
  else
    shop := public.foundation_menu_admin_client();  -- refuses anyone but an admin
    if foundation_plan_over_sentence.client_id is not null and foundation_plan_over_sentence.client_id <> shop then
      raise exception 'Only an admin can change this.' using errcode = '42501';
    end if;
  end if;
  select p.max_people into max_p
  from public.clients c join public.plans p on p.code = c.plan_code where c.id = shop;
  select count(*) into seats from public.users u
  where u.client_id = shop and u.status in ('active', 'invited');
  if max_p is null or seats <= max_p then
    return null;
  end if;
  return format('You now have %s people; your plan covers %s. We''ll contact you about your plan.', seats, max_p);
end
$$;

revoke execute on function public.foundation_plan_over_sentence(uuid) from public, anon;
grant execute on function public.foundation_plan_over_sentence(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Cancel invite: can it be cancelled?
-- ---------------------------------------------------------------------------------------------

-- Null when the person is in this shop, still invited, has never signed in and has no data
-- (then our side's undo removes them). Otherwise the sentence the admin sees.
create function public.foundation_cancel_invite_refusal(client_id uuid, user_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
-- Service key only (the grant below). Security definer: it reads auth facts.
declare
  person public.users;
begin
  select * into person from public.users u
  where u.id = foundation_cancel_invite_refusal.user_id and u.client_id = foundation_cancel_invite_refusal.client_id;
  if not found then
    return 'That person isn''t in this business.';
  end if;
  if person.status <> 'invited' then
    return 'Only a person who is still invited can have the invite cancelled.';
  end if;
  if exists (select 1 from public.foundation_auth_facts(person.id) f where f.has_signed_in) then
    return format('%s has signed in. To change the email, contact us.', person.full_name);
  end if;
  if public.foundation_rows_pointing_at_user(person.id) > 0 then
    return format('%s already has work or records here, so the invite can''t be cancelled. Turn them off instead.',
                  person.full_name);
  end if;
  return null;
end
$$;

revoke execute on function public.foundation_cancel_invite_refusal(uuid, uuid) from public, anon, authenticated;
grant execute on function public.foundation_cancel_invite_refusal(uuid, uuid) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. A rolled-back invite takes its overage row with it
-- ---------------------------------------------------------------------------------------------

create function public.foundation_undo_plan_overage(person_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
-- Service key only (the grant below). Security definer: our side may not delete rows itself.
begin
  delete from public.foundation_plan_overages o
  where o.person_id = foundation_undo_plan_overage.person_id and o.emailed_at is null;
end
$$;

revoke execute on function public.foundation_undo_plan_overage(uuid) from public, anon, authenticated;
grant execute on function public.foundation_undo_plan_overage(uuid) to service_role;

update public.module_versions set version = '0.13.0', updated_at = now() where module = 'foundation';
