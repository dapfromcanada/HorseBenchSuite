-- people, Phase 1: the training matrix (modules/people/SPEC.md, approved by Derek 2026-12-05).
--
-- Why: scheduling and jobs must be able to block uncertified work (root CLAUDE.md, worst bug #2).
-- Each business keeps which certifications exist and who holds each one, from when until when,
-- and other modules ask people_missing_certifications(person, kinds, day) for a plain answer.
--
-- Adds (add-only):
--   certification_kinds    (client data) one kind a business tracks ("Lockout/tagout")
--   person_certifications  (client data) one person holding one kind, issued on / expires on
--   people_settings        (client data) the "We don't track certifications" choice
--   people_missing_certifications(user_id, kind_ids, on_day), people_setup_status(),
--   the views people_certification_v1 and people_certification_kind_v1,
--   the "Certifications" setup step, module_versions people 0.1.0.
--
-- Who is who (as in foundation): "app user" = database role anon or authenticated. "Our side" =
-- service_role or postgres (migrations, the seed). The rules about who may change the matrix
-- apply to app users; the value rules (names, dates, one row per person per kind, same business,
-- archived kinds) apply to everyone, the seed included.

select public.foundation_register_module('people', 'People', true, '{}');

-- ---------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------

create table public.certification_kinds (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  name        text not null,
  notes       text,
  archived_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

-- Backstop for the friendly check in people_kinds_rules: one name per business, any case.
create unique index certification_kinds_name_key on public.certification_kinds (client_id, lower(name));

create table public.person_certifications (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  user_id     uuid not null references public.users (id),
  kind_id     uuid not null references public.certification_kinds (id),
  issued_on   date not null,
  expires_on  date,
  note        text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  -- No foreign key, like audit_log.actor_user_id: who last changed it, null for our side.
  updated_by  uuid,
  constraint person_certifications_one_per_kind unique (user_id, kind_id),
  constraint person_certifications_dates check (expires_on is null or expires_on >= issued_on)
);

create index person_certifications_client_idx on public.person_certifications (client_id);
create index person_certifications_kind_idx on public.person_certifications (kind_id);

create table public.people_settings (
  id                    uuid primary key default gen_random_uuid(),
  client_id             uuid not null references public.clients (id),
  tracks_certifications boolean not null,
  updated_at            timestamptz not null default now(),
  updated_by            uuid,
  constraint people_settings_one_per_client unique (client_id)
);

select public.foundation_protect_table('public.certification_kinds');
select public.foundation_protect_table('public.person_certifications');
select public.foundation_protect_table('public.people_settings');

-- ---------------------------------------------------------------------------------------------
-- 2. Rules
-- ---------------------------------------------------------------------------------------------

-- May the signed-in person change the matrix? An active admin (code owner) or office person of
-- their own business. Reads users through its row rules.
create function public.people_caller_can_edit()
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.users u
    where u.id = auth.uid() and u.role in ('owner', 'office') and u.status = 'active'
      and u.client_id = public.foundation_current_client_id()
  )
$$;

-- The checks every app write to a people table starts with: module on, then who.
create function public.people_check_app_writer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    -- Nobody signed in (or no business): not "turned off", just not allowed.
    if public.foundation_current_client_id() is not null
       and not public.foundation_module_is_on('people') then
      raise exception 'People isn''t turned on for this business.' using errcode = '42501';
    end if;
    if not public.people_caller_can_edit() then
      raise exception 'Only an admin or office staff can change certifications.' using errcode = '42501';
    end if;
  end if;
end
$$;

-- certification_kinds: who, no deletes from the app, a name that is there and unique (any case).
-- Named after _foundation_client_id, so another business's client_id gets the wall's message first.
create function public.people_kinds_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  other text;
begin
  perform public.people_check_app_writer();
  if tg_op = 'DELETE' then
    if current_user in ('anon', 'authenticated') then
      raise exception 'Certifications can''t be deleted. Archive it instead.' using errcode = '42501';
    end if;
    return old;
  end if;

  new.name := nullif(btrim(new.name), '');
  new.notes := nullif(btrim(new.notes), '');
  if new.name is null then
    raise exception 'Add a name.' using errcode = '23514';
  end if;
  select k.name into other
  from public.certification_kinds k
  where k.client_id = new.client_id and lower(k.name) = lower(new.name) and k.id <> new.id;
  if other is not null then
    raise exception 'There''s already a certification called %.', other using errcode = '23505';
  end if;

  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

create trigger people_kinds_rules
  before insert or update or delete on public.certification_kinds
  for each row execute function public.people_kinds_rules();

-- person_certifications: who, dates, same business, not an archived kind, once per person.
create function public.people_person_certifications_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  person public.users;
  kind   public.certification_kinds;
begin
  perform public.people_check_app_writer();
  if tg_op = 'DELETE' then
    return old;  -- an admin or office person removes a cert entered by mistake (audited)
  end if;

  if new.issued_on is null then
    raise exception 'Add the date it was issued.' using errcode = '23514';
  end if;
  if new.expires_on is not null and new.expires_on < new.issued_on then
    raise exception 'The expiry date can''t be before the issue date.' using errcode = '23514';
  end if;

  -- Same business: the person and the kind must both be this row's business. An app user can't
  -- even see another business's rows, so "not found" and "found elsewhere" get the same answer.
  select * into person from public.users u where u.id = new.user_id and u.client_id = new.client_id;
  if not found then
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

  if exists (select 1 from public.person_certifications pc
             where pc.user_id = new.user_id and pc.kind_id = new.kind_id and pc.id <> new.id) then
    raise exception '% already has %. Change the dates on it instead.', person.full_name, kind.name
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

create trigger people_person_certifications_rules
  before insert or update or delete on public.person_certifications
  for each row execute function public.people_person_certifications_rules();

-- people_settings: who; one row per business (the unique constraint).
create function public.people_settings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  perform public.people_check_app_writer();
  if tg_op = 'DELETE' then
    return old;
  end if;
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end
$$;

create trigger people_settings_rules
  before insert or update or delete on public.people_settings
  for each row execute function public.people_settings_rules();

-- Every change is audited; a renewal's old dates stay in audit_log.
create trigger foundation_audit
  after insert or update or delete on public.certification_kinds
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.person_certifications
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.people_settings
  for each row execute function public.foundation_audit();

revoke execute on function public.people_kinds_rules() from public, anon, authenticated, service_role;
revoke execute on function public.people_person_certifications_rules() from public, anon, authenticated, service_role;
revoke execute on function public.people_settings_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. The check other modules call
-- ---------------------------------------------------------------------------------------------

-- Is this person certified for these kinds on that day? One row per problem; no rows = certified.
--   problem: missing (doesn't hold it, or the kind isn't one of this business's), expired,
--            not_yet_valid (the day is before issued_on), archived (the kind is archived),
--            not_active (the person isn't an active member of the caller's business: one row,
--            kind_id and kind_name empty; another business's person always gets this, never
--            their certifications).
-- Valid on a day when issued_on <= day and (expires_on is null or day <= expires_on). The day
-- is the day of the work, never today. Runs with the caller's own row rules (security invoker).
create function public.people_missing_certifications(user_id uuid, kind_ids uuid[], on_day date)
returns table (kind_id uuid, kind_name text, problem text, expires_on date)
language plpgsql
stable
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  who uuid := people_missing_certifications.user_id;
  work_day date := people_missing_certifications.on_day;
  wanted uuid[] := people_missing_certifications.kind_ids;
begin
  if me is null then
    raise exception 'Sign in to check certifications.' using errcode = '42501';
  end if;
  if work_day is null then
    raise exception 'A day is needed to check certifications.' using errcode = '22004';
  end if;
  if wanted is null or array_position(wanted, null) is not null then
    raise exception 'The certifications to check are needed (an empty list means none).' using errcode = '22004';
  end if;

  if not exists (select 1 from public.users u
                 where u.id = who and u.client_id = me and u.status = 'active') then
    return query select null::uuid, null::text, 'not_active'::text, null::date;
    return;
  end if;

  return query
    select w.k, ck.name, p.problem, pc.expires_on
    from (select distinct x as k from unnest(wanted) x) w
    left join public.certification_kinds ck on ck.id = w.k and ck.client_id = me
    left join public.person_certifications pc
      on pc.kind_id = w.k and pc.user_id = who and pc.client_id = me
    cross join lateral (select case
        when ck.id is null then 'missing'
        when ck.archived_at is not null then 'archived'
        when pc.id is null then 'missing'
        when work_day < pc.issued_on then 'not_yet_valid'
        when pc.expires_on is not null and work_day > pc.expires_on then 'expired'
      end as problem) p
    where p.problem is not null
    order by ck.name nulls last, w.k;
end
$$;

revoke execute on function public.people_missing_certifications(uuid, uuid[], date) from public, anon;
grant execute on function public.people_missing_certifications(uuid, uuid[], date) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. Views other modules read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

create view public.people_certification_v1 with (security_invoker = true) as
  select pc.user_id, pc.kind_id, ck.name as kind_name, pc.issued_on, pc.expires_on,
         ck.archived_at is not null as archived
  from public.person_certifications pc
  join public.certification_kinds ck on ck.id = pc.kind_id
  where pc.client_id = (select public.foundation_current_client_id());

create view public.people_certification_kind_v1 with (security_invoker = true) as
  select ck.id, ck.name, ck.archived_at is not null as archived
  from public.certification_kinds ck
  where ck.client_id = (select public.foundation_current_client_id());

revoke all on public.people_certification_v1, public.people_certification_kind_v1
  from public, anon, authenticated, service_role;
grant select on public.people_certification_v1, public.people_certification_kind_v1
  to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Setup step (docs/CONTRACTS.md §9)
-- ---------------------------------------------------------------------------------------------

-- Done when the business has a kind that isn't archived, or chose "We don't track
-- certifications". No row when nobody (or nobody with a business) is signed in.
create function public.people_setup_status()
returns table (done boolean, missing text[])
language sql
stable
set search_path = ''
as $$
  select d.done,
         case when d.done then '{}'::text[]
              else array['Add the certifications your people hold, or say you don''t track them.'] end
  from (select me.id,
               exists (select 1 from public.certification_kinds k
                       where k.client_id = me.id and k.archived_at is null)
               or exists (select 1 from public.people_settings s
                          where s.client_id = me.id and not s.tracks_certifications) as done
        from (select public.foundation_current_client_id() as id) me
        where me.id is not null) d
$$;

revoke execute on function public.people_setup_status() from public, anon;
grant execute on function public.people_setup_status() to authenticated, service_role;

select public.foundation_register_setup_step('people', 'Certifications', false, array['foundation'],
                                             '/m/people/certifications', false);

insert into public.module_versions (module, version) values ('people', '0.1.0');
