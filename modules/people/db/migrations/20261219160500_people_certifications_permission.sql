-- People's switch-over to permissions (Phase 5 slice 5.1, approved by Derek 2026-12-19; SPEC
-- "Phase 5, slice 5.1: roles and switches"; foundation's step 1, 20261219150000_roles_and_switches).
--
-- Recording other people's certifications (add, change, remove a person_certifications row) now
-- asks foundation_caller_can('certifications'): the person's switch, else the shop's default for
-- their role, else the built-in default (admin and office on, tech off). With no switches set,
-- that is the same people as before, so every existing test passes unchanged.
--
-- Unchanged on purpose:
--   - the certification list (certification_kinds) and the "We don't track certifications" choice
--     (people_settings, which turns the check off for the whole business) stay admin and office:
--     people_check_app_writer() and people_caller_can_edit() are as they were.
--   - the read rule (people_own_only: own, or admin and office) stays on the office check (SPEC).
--     So a tech switched on can add a certification for someone else but still reads only their
--     own; changing or removing another person's row needs reading it first.
--   - nobody records their own certification (people_no_self_certify, which runs after this).
--   - a person, not an agent (foundation_caller_is_person()).
--
-- Refusal words, in this order: module off; then, for someone without the permission: an office
-- person switched off gets "You can't record certifications. Ask an admin to turn it on for you.";
-- anyone else keeps "Only an admin or office staff can change certifications." (a tech by default,
-- as before); then "A person has to do this."

create function public.people_check_cert_writer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    if public.foundation_current_client_id() is not null
       and not public.foundation_module_is_on('people') then
      raise exception 'People isn''t turned on for this business.' using errcode = '42501';
    end if;
    if not public.foundation_caller_can('certifications') then
      if public.foundation_caller_is_office() then
        raise exception 'You can''t record certifications. Ask an admin to turn it on for you.' using errcode = '42501';
      end if;
      raise exception 'Only an admin or office staff can change certifications.' using errcode = '42501';
    end if;
    if not public.foundation_caller_is_person() then
      raise exception 'A person has to do this.' using errcode = '42501';
    end if;
  end if;
end
$$;

revoke execute on function public.people_check_cert_writer() from public;
grant execute on function public.people_check_cert_writer() to anon, authenticated, service_role;

-- The trigger's two lookups, past the row rules: a tech switched on can't read other people's
-- users rows or certifications (both stay own or office), yet must be told "not in this business"
-- and "already has it" correctly. Narrow on purpose: one name, one yes/no, and only for someone
-- allowed to record certifications (anyone else learns nothing from calling them). For a signed-in person
-- only their own business (the wall's trigger, _foundation_client_id, has already refused another
-- business's client_id); our side (nobody signed in) any business, as before.
create function public.people_cert_person_name(user_id uuid, client_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select u.full_name from public.users u
  where u.id = people_cert_person_name.user_id and u.client_id = people_cert_person_name.client_id
    and (auth.uid() is null or (people_cert_person_name.client_id = public.foundation_current_client_id()
                                and public.foundation_caller_can('certifications')))
$$;

create function public.people_cert_held(user_id uuid, kind_id uuid, except_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.person_certifications pc
    where pc.user_id = people_cert_held.user_id and pc.kind_id = people_cert_held.kind_id
      and pc.id <> people_cert_held.except_id
      and (auth.uid() is null or (pc.client_id = public.foundation_current_client_id()
                                  and public.foundation_caller_can('certifications'))))
$$;

revoke execute on function public.people_cert_person_name(uuid, uuid) from public, anon;
revoke execute on function public.people_cert_held(uuid, uuid, uuid) from public, anon;
grant execute on function public.people_cert_person_name(uuid, uuid) to authenticated, service_role;
grant execute on function public.people_cert_held(uuid, uuid, uuid) to authenticated, service_role;

-- The same rules as 20261207100000_people_phase1.sql, with the first line asking
-- people_check_cert_writer() instead of people_check_app_writer(), and the person and "already has it"
-- lookups through the two helpers above.
create or replace function public.people_person_certifications_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  person_name text;
  kind   public.certification_kinds;
begin
  perform public.people_check_cert_writer();
  if tg_op = 'DELETE' then
    return old;  -- someone allowed removes a cert entered by mistake (audited)
  end if;

  if new.issued_on is null then
    raise exception 'Add the date it was issued.' using errcode = '23514';
  end if;
  if new.expires_on is not null and new.expires_on < new.issued_on then
    raise exception 'The expiry date can''t be before the issue date.' using errcode = '23514';
  end if;

  -- Same business: the person and the kind must both be this row's business. An app user can't
  -- even see another business's rows, so "not found" and "found elsewhere" get the same answer.
  person_name := public.people_cert_person_name(new.user_id, new.client_id);
  if person_name is null then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into kind from public.certification_kinds k where k.id = new.kind_id and k.client_id = new.client_id;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;

  if kind.archived_at is not null
     and (tg_op = 'INSERT' or new.kind_id is distinct from old.kind_id) then
    raise exception '% is archived. Bring it back first.', kind.name using errcode = '23514';
  end if;

  if public.people_cert_held(new.user_id, new.kind_id, new.id) then
    raise exception '% already has %. Change the dates on it instead.', person_name, kind.name
      using errcode = '23505';
  end if;

  new.note := nullif(btrim(new.note), '');
  new.updated_at := now();
  new.updated_by := auth.uid();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

update public.module_versions set version = '0.6.0', updated_at = now() where module = 'people';
