-- jobs, Phase 1, slice (g): job types, the certifications each needs, jobs and their numbers
-- (modules/jobs/SPEC.md). The office part only: marking a job scheduled, unscheduled and done
-- needs scheduling and comes in slice (h). The statuses `scheduled` and `done` exist now, because
-- the fake shop's 365 jobs have them.
--
-- Adds (add-only):
--   job_types, job_type_certifications, jobs, job_numbers  (client data: foundation_protect_table, audited)
--   jobs_cancel(job_id, reason)     open -> cancelled
--   jobs_save_job_type(...)         the Job type form's save: a type and its certifications at once
--   jobs_setup_status()             the "Jobs" setup step's check
--   views jobs_job_v1, jobs_job_type_v1
--   module row (core), module_versions jobs 0.1.0, setup step "Jobs" (required, after foundation, people)
--
-- Who is who (as in foundation): "app user" = database role anon or authenticated. "Our side" =
-- service_role or postgres (the seed, migrations, our scripts). Row rules apply to app users.
--
-- Status only through functions: an app user can never set status, done_on, done_by,
-- labour_minutes, done_note or cancel_reason, by insert or update. jobs' own status functions
-- (jobs_cancel now; jobs_mark_scheduled / _unscheduled / _done in slice h) are security definer:
-- they check the caller themselves (who, own business, the move) and then change the row as our
-- side. Our side may also insert a job with its real status, number and done details (the seed
-- loads the fake shop's 365 jobs that way).
--
-- Trigger order: Postgres fires BEFORE triggers in name order, so foundation's _foundation_client_id
-- (the wall) runs first, then jobs_rules. A row sent for another business is refused with the
-- wall's message before anything here runs.

-- ---------------------------------------------------------------------------------------------
-- 1. The module and its version
-- ---------------------------------------------------------------------------------------------

select public.foundation_register_module('jobs', 'Jobs', true, '{}');

insert into public.module_versions (module, version) values ('jobs', '0.1.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();

-- ---------------------------------------------------------------------------------------------
-- 2. Who may change jobs
-- ---------------------------------------------------------------------------------------------

-- Is the signed-in person an active Admin (role code owner) or office person of their own
-- business? Filters on auth.uid(), so it answers for the caller even inside a security definer
-- function.
create function public.jobs_caller_can_change()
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

-- App users must be an Admin or office person to add, change or cancel anything here.
create function public.jobs_require_changer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. The tables
-- ---------------------------------------------------------------------------------------------

create table public.job_types (
  id                   uuid primary key default gen_random_uuid(),
  client_id            uuid not null references public.clients (id),
  name                 text not null,
  usual_labour_minutes integer,
  archived_at          timestamptz,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  constraint job_types_usual_labour_minutes check (usual_labour_minutes is null or usual_labour_minutes >= 0)
);

-- Unique per business ignoring case, archived ones included (SPEC "Tables").
create unique index job_types_name_key on public.job_types (client_id, lower(name));

create table public.job_type_certifications (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  job_type_id uuid not null references public.job_types (id),
  kind_id     uuid not null references public.certification_kinds (id),
  created_at  timestamptz not null default now(),
  constraint job_type_certifications_pair unique (job_type_id, kind_id)
);

create index job_type_certifications_client_idx on public.job_type_certifications (client_id);
create index job_type_certifications_kind_idx on public.job_type_certifications (kind_id);

create table public.jobs (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null references public.clients (id),
  number         integer not null,
  customer_id    uuid not null references public.customers (id),
  site_id        uuid not null references public.customer_sites (id),
  equipment_id   uuid references public.customer_equipment (id),
  job_type_id    uuid not null references public.job_types (id),
  description    text not null,
  due_on         date,
  status         text not null default 'open',
  done_on        date,
  labour_minutes integer,
  done_note      text,
  cancel_reason  text,
  created_by     uuid references public.users (id),
  done_by        uuid references public.users (id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint jobs_number_key unique (client_id, number),
  constraint jobs_number_positive check (number >= 1),
  constraint jobs_status check (status in ('open', 'scheduled', 'done', 'cancelled')),
  constraint jobs_labour_minutes check (labour_minutes is null or labour_minutes >= 0),
  -- A done job always says when and how long; nothing else has a done date.
  constraint jobs_done_details check (
    (status = 'done' and done_on is not null and labour_minutes is not null)
    or (status <> 'done' and done_on is null))
);

create index jobs_customer_idx on public.jobs (customer_id);
create index jobs_site_idx on public.jobs (site_id);
create index jobs_equipment_idx on public.jobs (equipment_id);
create index jobs_job_type_idx on public.jobs (job_type_id);
create index jobs_client_status_idx on public.jobs (client_id, status);

create table public.job_numbers (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  next_number integer not null,
  updated_at  timestamptz not null default now(),
  constraint job_numbers_one_per_client unique (client_id),
  constraint job_numbers_next_number check (next_number >= 1)
);

select public.foundation_protect_table('public.job_types');
select public.foundation_protect_table('public.job_type_certifications');
select public.foundation_protect_table('public.jobs');
select public.foundation_protect_table('public.job_numbers');

-- ---------------------------------------------------------------------------------------------
-- 4. Row rules
-- ---------------------------------------------------------------------------------------------

-- job_types: who; never deleted from the app (archive); a name, unique (any case); usual time >= 0.
create function public.jobs_job_types_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  other text;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    if current_user in ('anon', 'authenticated') then
      raise exception 'Job types can''t be deleted. Archive it instead.' using errcode = '42501';
    end if;
    return old;
  end if;

  new.name := btrim(coalesce(new.name, ''));
  if new.name = '' then
    raise exception 'Add a name.' using errcode = '23514';
  end if;
  if new.usual_labour_minutes is not null and new.usual_labour_minutes < 0 then
    raise exception 'The usual time can''t be less than 0.' using errcode = '23514';
  end if;
  select t.name into other
  from public.job_types t
  where t.client_id = new.client_id and lower(t.name) = lower(new.name) and t.id <> new.id;
  if other is not null then
    raise exception 'There''s already a job type called %', other || case when other like '%.' then '' else '.' end
      using errcode = '23505';
  end if;

  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

-- job_type_certifications: who; the job type and the kind are this row's business's; the kind
-- isn't archived (when added or changed); once per job type. App users read people's kinds
-- through people_certification_kind_v1 (own business only, so another business's kind is "not
-- found"). Our side sees every business, and that view shows it nothing, so it checks the kind's
-- business on certification_kinds itself (docs/DEPENDENCIES.md).
create function public.jobs_job_type_certifications_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app        boolean := current_user in ('anon', 'authenticated');
  jt_client  uuid;
  kind_name  text;
  kind_gone  boolean;
  kind_owner uuid;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    return old;  -- an admin or office person takes a certification off a job type (audited)
  end if;

  select t.client_id into jt_client from public.job_types t where t.id = new.job_type_id;
  if (found and jt_client <> new.client_id)
     or (not found and app and new.job_type_id is not null) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;

  if app then
    select k.name, k.archived into kind_name, kind_gone
    from public.people_certification_kind_v1 k where k.id = new.kind_id;
    if not found and new.kind_id is not null then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  else
    select k.name, k.archived_at is not null, k.client_id into kind_name, kind_gone, kind_owner
    from public.certification_kinds k where k.id = new.kind_id;
    if found and kind_owner <> new.client_id then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;

  if kind_gone and (tg_op = 'INSERT' or new.kind_id is distinct from old.kind_id) then
    raise exception '% is archived. Bring it back first.', kind_name using errcode = '23514';
  end if;
  if exists (select 1 from public.job_type_certifications c
             where c.job_type_id = new.job_type_id and c.kind_id = new.kind_id and c.id <> new.id) then
    raise exception 'This job type already needs %.', kind_name using errcode = '23505';
  end if;

  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

-- job_numbers: who; at least 1; never at or below a number already given (that number would be
-- refused as a duplicate later). Never deleted from the app.
create function public.jobs_job_numbers_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  top integer;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    if current_user in ('anon', 'authenticated') then
      raise exception 'The next job number can''t be removed. Change it instead.' using errcode = '42501';
    end if;
    return old;
  end if;

  if new.next_number is null or new.next_number < 1 then
    raise exception 'The first job number must be 1 or more.' using errcode = '23514';
  end if;
  select max(j.number) into top from public.jobs j where j.client_id = new.client_id;
  if top is not null and new.next_number <= top then
    raise exception 'Job numbers already go up to %. Choose a number above %.', top, top using errcode = '23514';
  end if;
  new.updated_at := now();
  return new;
end
$$;

-- jobs: who; no deletes from the app (cancel); done and cancelled jobs never change; numbers given
-- here; status and done details only through jobs' functions; setup first; a place, a type and a
-- description; the place fits (customers_check_place); the job type is this business's and not
-- archived.
create function public.jobs_jobs_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app       boolean := current_user in ('anon', 'authenticated');
  owner     uuid;
  jt        public.job_types;
  given     integer;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    if app then
      raise exception 'Jobs can''t be deleted. Cancel it instead.' using errcode = '42501';
    end if;
    return old;
  end if;

  if tg_op = 'UPDATE' then
    if old.status = 'done' then
      raise exception 'This job is done and can''t be changed.' using errcode = '23514';
    end if;
    if old.status = 'cancelled' then
      raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
    end if;
    if new.number is distinct from old.number then
      raise exception 'Job numbers are given automatically.' using errcode = '42501';
    end if;
    if app and (new.status is distinct from old.status
                or new.done_on is distinct from old.done_on
                or new.done_by is distinct from old.done_by
                or new.labour_minutes is distinct from old.labour_minutes
                or new.done_note is distinct from old.done_note
                or new.cancel_reason is distinct from old.cancel_reason) then
      raise exception 'Use Mark done, Schedule or Cancel to change a job''s status.' using errcode = '42501';
    end if;
    new.created_at := old.created_at;
    new.created_by := old.created_by;
    new.updated_at := now();
  else
    if app then
      if new.number is not null then
        raise exception 'Job numbers are given automatically.' using errcode = '42501';
      end if;
      if new.status is distinct from 'open' or new.done_on is not null or new.done_by is not null
         or new.labour_minutes is not null or new.done_note is not null or new.cancel_reason is not null then
        raise exception 'Use Mark done, Schedule or Cancel to change a job''s status.' using errcode = '42501';
      end if;
      new.created_by := auth.uid();
    end if;
    -- Setup first (SPEC "Setup step"): no job type, or no first job number, blocks every new job.
    if not exists (select 1 from public.job_types t
                   where t.client_id = new.client_id and t.archived_at is null) then
      raise exception 'Add a job type first.' using errcode = '23514';
    end if;
    if new.number is null
       and not exists (select 1 from public.job_numbers n where n.client_id = new.client_id) then
      raise exception 'Choose your first job number in Setup.' using errcode = '23514';
    end if;
  end if;

  -- A place, a type and a description, in the form's order.
  new.description := btrim(coalesce(new.description, ''));
  if new.customer_id is null then
    raise exception 'Choose a customer.' using errcode = '23502';
  end if;
  if new.site_id is null then
    raise exception 'Choose a site.' using errcode = '23502';
  end if;
  if new.job_type_id is null then
    raise exception 'Choose a job type.' using errcode = '23502';
  end if;
  if new.description = '' then
    raise exception 'Add a description.' using errcode = '23514';
  end if;

  -- The place: checked when the job is made and whenever its customer, site or machine changes.
  if tg_op = 'INSERT' or new.customer_id is distinct from old.customer_id
     or new.site_id is distinct from old.site_id or new.equipment_id is distinct from old.equipment_id then
    perform public.customers_check_place(new.customer_id, new.site_id, new.equipment_id);
    -- An app user sees only their own business's customers, so the check above already refused
    -- another business's. Our side sees every business: the customer must be this row's.
    if not app then
      select c.client_id into owner from public.customers c where c.id = new.customer_id;
      if owner is distinct from new.client_id then
        raise exception 'This record belongs to another business.' using errcode = '42501';
      end if;
    end if;
  end if;

  -- The job type: this business's, and not archived, when the job is made or its type changes.
  if tg_op = 'INSERT' or new.job_type_id is distinct from old.job_type_id then
    select * into jt from public.job_types t where t.id = new.job_type_id;
    if not found or jt.client_id <> new.client_id then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    if jt.archived_at is not null then
      raise exception '% is archived. Bring it back first.', jt.name using errcode = '23514';
    end if;
  end if;

  -- The number, last. The UPDATE takes the business's job_numbers row lock until this
  -- transaction ends, so a second job saved at the same moment waits, then gets the next number:
  -- never the same one, never a gap. Our side loading a job with its real number moves the next
  -- number past it.
  if tg_op = 'INSERT' then
    if new.number is null then
      update public.job_numbers n set next_number = n.next_number + 1
      where n.client_id = new.client_id
      returning n.next_number - 1 into given;
      if given is null then
        raise exception 'Choose your first job number in Setup.' using errcode = '23514';
      end if;
      new.number := given;
    else
      -- Update first: an upsert would run job_numbers' insert rule on the attempted row before
      -- seeing the conflict (and refuse a number below the highest given, the wrong words).
      update public.job_numbers n set next_number = greatest(n.next_number, new.number + 1)
      where n.client_id = new.client_id;
      if not found then
        insert into public.job_numbers (client_id, next_number) values (new.client_id, new.number + 1);
      end if;
    end if;
  end if;
  return new;
end
$$;

create trigger jobs_rules
  before insert or update or delete on public.job_types
  for each row execute function public.jobs_job_types_rules();
create trigger jobs_rules
  before insert or update or delete on public.job_type_certifications
  for each row execute function public.jobs_job_type_certifications_rules();
create trigger jobs_rules
  before insert or update or delete on public.jobs
  for each row execute function public.jobs_jobs_rules();
create trigger jobs_rules
  before insert or update or delete on public.job_numbers
  for each row execute function public.jobs_job_numbers_rules();

create trigger foundation_audit
  after insert or update or delete on public.job_types
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.job_type_certifications
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.jobs
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.job_numbers
  for each row execute function public.foundation_audit();

revoke execute on function public.jobs_job_types_rules() from public, anon, authenticated, service_role;
revoke execute on function public.jobs_job_type_certifications_rules() from public, anon, authenticated, service_role;
revoke execute on function public.jobs_job_numbers_rules() from public, anon, authenticated, service_role;
revoke execute on function public.jobs_jobs_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Status changes (functions only)
-- ---------------------------------------------------------------------------------------------

-- Cancel: open -> cancelled, with an optional reason. A scheduled job is cancelled through
-- scheduling (which removes its assignment first; slice h). Security definer: it checks the caller
-- itself (an active admin or office person, the job in their own business), then changes the row
-- as our side, which jobs_rules allows. The audit row still names the caller (auth.uid()).
create function public.jobs_cancel(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  j  public.jobs;
begin
  if me is null or not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = jobs_cancel.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'scheduled' then
    raise exception 'Take this job off the schedule before cancelling it.' using errcode = '23514';
  end if;
  update public.jobs x set status = 'cancelled', cancel_reason = nullif(btrim(jobs_cancel.reason), '')
  where x.id = j.id;
end
$$;

revoke execute on function public.jobs_cancel(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_cancel(uuid, text) to authenticated;

-- The Job type form's "Save": the job type and the certifications it needs, in one transaction
-- (all or nothing). New when job_type_id is null. kind_ids is the whole list (empty = none):
-- certifications not in it are taken off, new ones added. Runs as the caller: every row rule
-- above applies. Returns the job type's id.
create function public.jobs_save_job_type(job_type_id uuid, name text, usual_labour_minutes integer, kind_ids uuid[])
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  saved uuid := jobs_save_job_type.job_type_id;
  wanted uuid[] := array(select distinct k from unnest(coalesce(jobs_save_job_type.kind_ids, '{}')) k where k is not null);
begin
  perform public.jobs_require_changer();
  if saved is null then
    insert into public.job_types (name, usual_labour_minutes)
    values (jobs_save_job_type.name, jobs_save_job_type.usual_labour_minutes)
    returning id into saved;
  else
    update public.job_types t
    set name = jobs_save_job_type.name, usual_labour_minutes = jobs_save_job_type.usual_labour_minutes
    where t.id = saved;
    if not found then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;
  delete from public.job_type_certifications c where c.job_type_id = saved and not (c.kind_id = any (wanted));
  insert into public.job_type_certifications (job_type_id, kind_id)
  select saved, k from unnest(wanted) k
  where not exists (select 1 from public.job_type_certifications c where c.job_type_id = saved and c.kind_id = k);
  return saved;
end
$$;

revoke execute on function public.jobs_save_job_type(uuid, text, integer, uuid[]) from public, anon;
grant execute on function public.jobs_save_job_type(uuid, text, integer, uuid[]) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. The setup step (docs/CONTRACTS.md §9)
-- ---------------------------------------------------------------------------------------------

-- Done when the signed-in person's business has a job type that isn't archived and has chosen its
-- first job number. One row, or none when nobody (or nobody with a business) is signed in.
create function public.jobs_setup_status()
returns table (done boolean, missing text[])
language sql
stable
set search_path = ''
as $$
  select has_type and has_number,
         array_remove(array[
           case when not has_type then 'Add at least one job type.' end,
           case when not has_number then 'Choose your first job number.' end], null)
  from (
    select exists (select 1 from public.job_types t where t.client_id = me.id and t.archived_at is null) as has_type,
           exists (select 1 from public.job_numbers n where n.client_id = me.id) as has_number
    from (select public.foundation_current_client_id() as id) me
    where me.id is not null
  ) x
$$;

revoke execute on function public.jobs_setup_status() from public, anon;
grant execute on function public.jobs_setup_status() to authenticated, service_role;

-- Required, after Business details and Certifications (job types name certifications). The screen
-- is the Job types list, which also holds the first job number; the shell wires /m/jobs/*.
select public.foundation_register_setup_step('jobs', 'Jobs', true, array['foundation', 'people'],
                                             '/m/jobs/types', false);

-- ---------------------------------------------------------------------------------------------
-- 7. The views other modules read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- security_invoker: each view reads through the caller's own row rules (own business only).
create view public.jobs_job_v1 with (security_invoker = true) as
  select j.id, j.number, j.customer_id, j.site_id, j.equipment_id, j.job_type_id,
         t.name as job_type_name, j.status, j.due_on, j.done_on, j.labour_minutes, j.created_at
  from public.jobs j
  join public.job_types t on t.id = j.job_type_id;

create view public.jobs_job_type_v1 with (security_invoker = true) as
  select t.id, t.name,
         coalesce((select array_agg(c.kind_id order by c.kind_id)
                   from public.job_type_certifications c where c.job_type_id = t.id), '{}'::uuid[])
           as required_kind_ids,
         t.usual_labour_minutes,
         t.archived_at is not null as archived
  from public.job_types t;

revoke all on public.jobs_job_v1, public.jobs_job_type_v1 from public, anon, authenticated, service_role;
grant select on public.jobs_job_v1, public.jobs_job_type_v1 to authenticated, service_role;
