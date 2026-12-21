-- jobs, Phase 5 slice 5.4 (Derek approved 2026-12-21, "Approve 5.4"; oversight/SPEC_DRAFT_5_4_planning.md
-- and jobs SPEC "Slice 5.4"): outside and client work, waits-for, permits, documents, warnings.
-- The vendor fields come in a later migration, once customers' vendors table is merged.
--
-- Adds (add-only):
--   work_orders.kind ('ours', 'outside', 'client'; default 'ours', so every existing row is ours)
--   work_order_waits_for     (client data, audited): a work order waits for another of its job
--   job_permits              (client data, audited): kind, issued by, number, cost, status, valid dates
--   job_permit_work_orders   (client data, audited): which work orders need a permit
--   work_order_documents     (client data, audited): PDF/JPG/PNG files, in the job-documents bucket
--   storage bucket job-documents, folder <client_id>/<job_id>/<document_id>.<pdf|jpg|png>, 20 MB
--   view jobs_work_order_warnings_v1: every warning per work order (certifications from 5.2 too)
--   jobs_work_order_planning_warnings(work_order_id) -> text[]   the planning warnings, for the packet
--   jobs_caller_sees_work_order(work_order_id) -> boolean         the document and permit read rule
--   jobs_set_work_order_kind, jobs_set_waits_for, jobs_save_work_order_plan (the form, all or nothing),
--   jobs_save_permit (the Permits tab)
--   work_order_v1 gains kind (at the end)
--   the tablet packet (jobs_check_out, jobs_check_out_work_order) gains documents and the
--     planning warnings (after the certification warnings, unchanged)
--   module_versions jobs 0.9.0
--
-- Who:
--   * Kind, waits-for, permits and documents are changed by people with 'jobs' (the row rules ask
--     jobs_require_changer, as work orders do in 5.2). The SPEC names this permission
--     plan_work_orders; it isn't in foundation's list yet, so 'jobs' stands for it (as in 5.2).
--   * Everyone in the business reads kinds and waits-for. Permits and documents: people with 'jobs'
--     or 'schedule' read them all; anyone else only those of work orders they're on (supervisor,
--     crew, or the one who took it out). The SPEC's see_all_work_orders isn't in foundation's list
--     yet, so 'jobs' or 'schedule' stands for it. A job-wide document (no work order) is read by
--     anyone on any of its job's work orders; a permit by anyone on a work order that needs it.
--
-- Outside and client work orders:
--   * can't be taken out on a tablet (both check-out functions, through a check-out rule) and have
--     no time lines (time entry rule): "Outside and client work orders aren't done on our tablets.
--     Mark it done here." The office marks them done with jobs_mark_work_order_done (as 5.2).
--   * Crew: scheduling refuses people on them (their side). Here: an "ours" work order with people
--     on it can't change kind ("Take the crew off this work order first."), nor one with time on it.
--
-- Warnings, never blocks (jobs_work_order_warnings_v1, the same list everywhere; no dismissing):
--   certification  scheduling_work_order_warnings (5.2), without its "Warning: " in front
--   waits_for      the work order is out on a tablet or done, and a work order it waits for isn't
--                  done or cancelled: "Waits for WO 2 Inspect slab, which isn't done yet."
--   permit         an open or scheduled work order needs a permit that isn't approved: "Building
--                  permit isn't approved yet."; approved but not valid on the work order's day:
--                  "Building permit runs out on 2027-01-10, before this work order's day." /
--                  "Building permit starts on 2027-01-10, after this work order's day."
-- Waits-for mistakes are bad data, so they're refused: another job, itself, loops.
--
-- New words (for the overseer):
--   "Pick ours, outside or client."
--   "Take the crew off this work order first."
--   "This work order has time on it, so it stays ours."
--   "Outside and client work orders aren't done on our tablets. Mark it done here."
--   "A work order can't wait for itself."
--   "A work order can only wait for work orders of the same job."
--   "WO 2 already waits for WO 4, so WO 4 can't wait for WO 2."
--   "WO 4 already waits for WO 2."
--   "Add what kind of permit this is."
--   "Pick needed, applied or approved."
--   "The cost can't be less than 0."
--   "The permit's end date can't be before its start date."
--   "That work order isn't on this permit's job."
--   "Building permit already covers WO 1."
--   "Pick what kind of document this is."
--   "Only PDF, JPG or PNG files can be added, up to 20 MB."
--   "The file didn't upload. Try again."
--   "That document's file is in another job's folder."
--   "That permit isn't on this document's job."
--   "That work order isn't on this document's job."
--   "Remove it and add the right one instead."
--   "Waits for WO 2 Inspect slab, which isn't done yet."
--   "Building permit isn't approved yet."
--   "Building permit runs out on 2027-01-10, before this work order's day."
--   "Building permit starts on 2027-01-10, after this work order's day."

-- ---------------------------------------------------------------------------------------------
-- 1. Work order kind
-- ---------------------------------------------------------------------------------------------

alter table public.work_orders add column kind text not null default 'ours';
alter table public.work_orders add constraint work_orders_kind check (kind in ('ours', 'outside', 'client'));

-- Does anyone stand on this work order (scheduling's people)? Our side, so a tech's narrower read
-- of the people never hides one.
create function public.jobs_work_order_has_people(work_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.scheduling_work_order_people_v1 p
                 where p.work_order_id = jobs_work_order_has_people.work_order_id)
$$;
revoke execute on function public.jobs_work_order_has_people(uuid) from public, anon;
grant execute on function public.jobs_work_order_has_people(uuid) to authenticated, service_role;

-- A kind is one of three; an "ours" work order with people or time on it stays ours. Runs after
-- jobs_rules (who, done/cancelled, the job), as triggers fire in name order.
create function public.jobs_work_order_kind_rule()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.kind is null or new.kind not in ('ours', 'outside', 'client') then
    raise exception 'Pick ours, outside or client.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' and old.kind = 'ours' and new.kind <> 'ours' then
    if public.jobs_work_order_has_people(new.id) then
      raise exception 'Take the crew off this work order first.' using errcode = '23514';
    end if;
    if exists (select 1 from public.job_time_entries t where t.work_order_id = new.id) then
      raise exception 'This work order has time on it, so it stays ours.' using errcode = '23514';
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_work_order_kind_rule() from public, anon, authenticated, service_role;

create trigger jobs_rules_kind
  before insert or update of kind on public.work_orders
  for each row execute function public.jobs_work_order_kind_rule();

-- Outside and client work orders aren't taken out, and have no time lines.
create function public.jobs_ours_only_rule()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.work_orders w where w.id = new.work_order_id and w.kind <> 'ours') then
    raise exception 'Outside and client work orders aren''t done on our tablets. Mark it done here.'
      using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_ours_only_rule() from public, anon, authenticated, service_role;

-- "zz" so the work order fill (jobs_work_order_fill) has named the work order first.
create trigger jobs_zz_ours_only
  before insert or update of work_order_id on public.job_checkouts
  for each row execute function public.jobs_ours_only_rule();
create trigger jobs_zz_ours_only
  before insert or update of work_order_id on public.job_time_entries
  for each row execute function public.jobs_ours_only_rule();

-- The Work order form saves kind with the rest (one call, all or nothing).
create function public.jobs_set_work_order_kind(work_order_id uuid, kind text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  perform public.jobs_require_changer();
  update public.work_orders w set kind = jobs_set_work_order_kind.kind
  where w.id = jobs_set_work_order_kind.work_order_id and w.kind is distinct from jobs_set_work_order_kind.kind;
  if not found and not exists (select 1 from public.work_orders w where w.id = jobs_set_work_order_kind.work_order_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
end
$$;
revoke execute on function public.jobs_set_work_order_kind(uuid, text) from public, anon;
grant execute on function public.jobs_set_work_order_kind(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Waits-for
-- ---------------------------------------------------------------------------------------------

create table public.work_order_waits_for (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  work_order_id uuid not null references public.work_orders (id) on delete cascade,
  waits_for_id  uuid not null references public.work_orders (id) on delete cascade,
  created_by    uuid references public.users (id),
  created_at    timestamptz not null default now(),
  constraint work_order_waits_for_pair unique (work_order_id, waits_for_id),
  constraint work_order_waits_for_not_self check (work_order_id <> waits_for_id)
);
create index work_order_waits_for_client_idx on public.work_order_waits_for (client_id);
create index work_order_waits_for_waits_idx on public.work_order_waits_for (waits_for_id);

select public.foundation_protect_table('public.work_order_waits_for');

-- 'jobs'; both work orders this business's and in the same job; not itself; no loops; once each;
-- the waiting work order isn't done or cancelled (app). Never changed in place (remove and add).
create function public.jobs_work_order_waits_for_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app  boolean := current_user in ('anon', 'authenticated');
  a    public.work_orders;
  b    public.work_orders;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    if app then
      select * into a from public.work_orders w where w.id = old.work_order_id;
      if found and a.status in ('done', 'cancelled') then
        raise exception 'This work order is % and can''t be changed.', a.status using errcode = '23514';
      end if;
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE' then
    raise exception 'Remove it and add the right one instead.' using errcode = '42501';
  end if;

  select * into a from public.work_orders w where w.id = new.work_order_id;
  if not found or a.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into b from public.work_orders w where w.id = new.waits_for_id;
  if not found or b.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if app and a.status in ('done', 'cancelled') then
    raise exception 'This work order is % and can''t be changed.', a.status using errcode = '23514';
  end if;
  if a.id = b.id then
    raise exception 'A work order can''t wait for itself.' using errcode = '23514';
  end if;
  if a.job_id <> b.job_id then
    raise exception 'A work order can only wait for work orders of the same job.' using errcode = '23514';
  end if;

  -- The job's lock: two added at the same moment can't make a loop between them.
  perform 1 from public.jobs j where j.id = a.job_id for update;

  if exists (select 1 from public.work_order_waits_for x
             where x.work_order_id = a.id and x.waits_for_id = b.id) then
    raise exception 'WO % already waits for WO %.', a.number, b.number using errcode = '23505';
  end if;
  -- A loop: b already waits (directly or through others) for a.
  if exists (
    with recursive chain(id) as (
      select x.waits_for_id from public.work_order_waits_for x where x.work_order_id = b.id
      union
      select x.waits_for_id from public.work_order_waits_for x join chain c on x.work_order_id = c.id
    )
    select 1 from chain where id = a.id
  ) then
    raise exception 'WO % already waits for WO %, so WO % can''t wait for WO %.', b.number, a.number, a.number, b.number
      using errcode = '23514';
  end if;

  if app then
    new.created_by := auth.uid();
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_work_order_waits_for_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules
  before insert or update or delete on public.work_order_waits_for
  for each row execute function public.jobs_work_order_waits_for_rules();
create trigger foundation_audit
  after insert or update or delete on public.work_order_waits_for
  for each row execute function public.foundation_audit();

-- The Work order form's "Waits for": the whole list (empty = none). Runs as the caller: every
-- rule above applies. All or nothing.
create function public.jobs_set_waits_for(work_order_id uuid, waits_for_ids uuid[])
returns void
language plpgsql
set search_path = ''
as $$
declare
  wanted uuid[] := array(select distinct k from unnest(coalesce(jobs_set_waits_for.waits_for_ids, '{}')) k where k is not null);
begin
  perform public.jobs_require_changer();
  if not exists (select 1 from public.work_orders w where w.id = jobs_set_waits_for.work_order_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  delete from public.work_order_waits_for x
  where x.work_order_id = jobs_set_waits_for.work_order_id and not (x.waits_for_id = any (wanted));
  insert into public.work_order_waits_for (work_order_id, waits_for_id)
  select jobs_set_waits_for.work_order_id, k from unnest(wanted) k
  where not exists (select 1 from public.work_order_waits_for x
                    where x.work_order_id = jobs_set_waits_for.work_order_id and x.waits_for_id = k);
end
$$;
revoke execute on function public.jobs_set_waits_for(uuid, uuid[]) from public, anon;
grant execute on function public.jobs_set_waits_for(uuid, uuid[]) to authenticated, service_role;

-- The Work order form's "Save" with kind and waits-for: one call, so all or nothing. As
-- jobs_save_work_order; then the kind (null = leave it) and the waits-for list (null = leave it).
-- Runs as the caller: every row rule applies. Returns the work order's id.
create function public.jobs_save_work_order_plan(work_order_id uuid, job_id uuid, title text, work_on date,
                                                 start_time time, expected_minutes integer, notes text, kind_ids uuid[],
                                                 kind text, waits_for_ids uuid[])
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  saved uuid;
begin
  saved := public.jobs_save_work_order(jobs_save_work_order_plan.work_order_id, jobs_save_work_order_plan.job_id,
                                       jobs_save_work_order_plan.title, jobs_save_work_order_plan.work_on,
                                       jobs_save_work_order_plan.start_time, jobs_save_work_order_plan.expected_minutes,
                                       jobs_save_work_order_plan.notes, jobs_save_work_order_plan.kind_ids);
  if jobs_save_work_order_plan.kind is not null then
    perform public.jobs_set_work_order_kind(saved, jobs_save_work_order_plan.kind);
  end if;
  if jobs_save_work_order_plan.waits_for_ids is not null then
    perform public.jobs_set_waits_for(saved, jobs_save_work_order_plan.waits_for_ids);
  end if;
  return saved;
end
$$;
revoke execute on function public.jobs_save_work_order_plan(uuid, uuid, text, date, time, integer, text, uuid[], text, uuid[]) from public, anon;
grant execute on function public.jobs_save_work_order_plan(uuid, uuid, text, date, time, integer, text, uuid[], text, uuid[]) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Who reads permits and documents
-- ---------------------------------------------------------------------------------------------

-- Does the signed-in person see this work order's permits and documents? 'jobs' or 'schedule'
-- (standing in for see_all_work_orders), or on it (supervisor, crew, or took it out). Our side, so
-- a tech's narrower read of scheduling's people still finds them. Never raises.
create function public.jobs_caller_sees_work_order(work_order_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or auth.uid() is null then
    return false;
  end if;
  if public.foundation_caller_can('jobs') or public.foundation_caller_can('schedule') then
    return true;
  end if;
  return exists (select 1 from public.scheduling_work_order_people_v1 p
                 where p.work_order_id = jobs_caller_sees_work_order.work_order_id and p.user_id = auth.uid())
      or exists (select 1 from public.job_checkouts c
                 where c.work_order_id = jobs_caller_sees_work_order.work_order_id and c.user_id = auth.uid()
                   and c.client_id = me);
end
$$;
revoke execute on function public.jobs_caller_sees_work_order(uuid) from public, anon, service_role;
grant execute on function public.jobs_caller_sees_work_order(uuid) to authenticated;

-- The same for a whole job: on any of its work orders.
create function public.jobs_caller_sees_job_work(job_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_can('jobs') or public.foundation_caller_can('schedule')
      or exists (select 1 from public.work_orders w
                 where w.job_id = jobs_caller_sees_job_work.job_id
                   and w.client_id = public.foundation_current_client_id()
                   and public.jobs_caller_sees_work_order(w.id))
$$;
revoke execute on function public.jobs_caller_sees_job_work(uuid) from public, anon, service_role;
grant execute on function public.jobs_caller_sees_job_work(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Permits
-- ---------------------------------------------------------------------------------------------

create table public.job_permits (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  job_id      uuid not null references public.jobs (id),
  kind        text not null,
  issued_by   text,
  number      text,
  cost_cents  integer,
  status      text not null default 'needed',
  valid_from  date,
  valid_to    date,
  notes       text,
  created_by  uuid references public.users (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint job_permits_status check (status in ('needed', 'applied', 'approved')),
  constraint job_permits_cost check (cost_cents is null or cost_cents >= 0),
  constraint job_permits_dates check (valid_from is null or valid_to is null or valid_to >= valid_from)
);
create index job_permits_client_idx on public.job_permits (client_id);
create index job_permits_job_idx on public.job_permits (job_id);

create table public.job_permit_work_orders (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  permit_id     uuid not null references public.job_permits (id) on delete cascade,
  work_order_id uuid not null references public.work_orders (id) on delete cascade,
  created_at    timestamptz not null default now(),
  constraint job_permit_work_orders_pair unique (permit_id, work_order_id)
);
create index job_permit_work_orders_client_idx on public.job_permit_work_orders (client_id);
create index job_permit_work_orders_wo_idx on public.job_permit_work_orders (work_order_id);

select public.foundation_protect_table('public.job_permits');
select public.foundation_protect_table('public.job_permit_work_orders');

-- Techs read only the permits of work orders they're on (restrictive: added to the wall, never
-- in place of it).
create policy jobs_permits_who on public.job_permits as restrictive for select
  using ((select public.foundation_caller_can('jobs')) or (select public.foundation_caller_can('schedule'))
         or exists (select 1 from public.job_permit_work_orders p
                    where p.permit_id = job_permits.id and public.jobs_caller_sees_work_order(p.work_order_id)));
create policy jobs_permit_work_orders_who on public.job_permit_work_orders as restrictive for select
  using (public.jobs_caller_sees_work_order(work_order_id));

-- job_permits: 'jobs'; the job is this business's and not done or cancelled (app); a kind; a
-- status of three; cost >= 0; the end not before the start.
create function public.jobs_permits_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app boolean := current_user in ('anon', 'authenticated');
  j   public.jobs;
begin
  perform public.jobs_require_changer();
  select * into j from public.jobs x where x.id = case when tg_op = 'DELETE' then old.job_id else new.job_id end;
  if tg_op = 'DELETE' then
    if app and found and j.status in ('done', 'cancelled') then
      raise exception 'This job is % and can''t be changed.', j.status using errcode = '23514';
    end if;
    return old;
  end if;
  if not found or j.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' then
    if new.job_id is distinct from old.job_id then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    new.created_at := old.created_at;
    new.created_by := old.created_by;
  elsif app then
    new.created_by := auth.uid();
  end if;
  if app and j.status in ('done', 'cancelled') then
    raise exception 'This job is % and can''t be changed.', j.status using errcode = '23514';
  end if;

  new.kind := btrim(coalesce(new.kind, ''));
  if new.kind = '' then
    raise exception 'Add what kind of permit this is.' using errcode = '23514';
  end if;
  new.issued_by := nullif(btrim(coalesce(new.issued_by, '')), '');
  new.number := nullif(btrim(coalesce(new.number, '')), '');
  new.notes := nullif(btrim(coalesce(new.notes, '')), '');
  if new.status is null or new.status not in ('needed', 'applied', 'approved') then
    raise exception 'Pick needed, applied or approved.' using errcode = '23514';
  end if;
  if new.cost_cents is not null and new.cost_cents < 0 then
    raise exception 'The cost can''t be less than 0.' using errcode = '23514';
  end if;
  if new.valid_from is not null and new.valid_to is not null and new.valid_to < new.valid_from then
    raise exception 'The permit''s end date can''t be before its start date.' using errcode = '23514';
  end if;
  new.updated_at := now();
  return new;
end
$$;
revoke execute on function public.jobs_permits_rules() from public, anon, authenticated, service_role;

-- job_permit_work_orders: 'jobs'; the permit and the work order are this business's and of the
-- same job; once each. Never changed in place.
create function public.jobs_permit_work_orders_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  p  record;
  w  public.work_orders;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    return old;
  end if;
  if tg_op = 'UPDATE' then
    raise exception 'Remove it and add the right one instead.' using errcode = '42501';
  end if;
  -- Our side reads the permit: a restrictive read rule must never make "not found" a refusal here.
  select x.client_id, x.job_id, x.kind into p from public.job_permits x where x.id = new.permit_id;
  if not found or p.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into w from public.work_orders x where x.id = new.work_order_id;
  if not found or w.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if w.job_id <> p.job_id then
    raise exception 'That work order isn''t on this permit''s job.' using errcode = '23514';
  end if;
  if exists (select 1 from public.job_permit_work_orders x
             where x.permit_id = new.permit_id and x.work_order_id = new.work_order_id) then
    raise exception '% already covers WO %.', p.kind, w.number using errcode = '23505';
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_permit_work_orders_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules
  before insert or update or delete on public.job_permits
  for each row execute function public.jobs_permits_rules();
create trigger jobs_rules
  before insert or update or delete on public.job_permit_work_orders
  for each row execute function public.jobs_permit_work_orders_rules();
create trigger foundation_audit
  after insert or update or delete on public.job_permits
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.job_permit_work_orders
  for each row execute function public.foundation_audit();

-- The Permits tab's "Save": the permit and which work orders need it, all or nothing. New when
-- permit_id is null (then job_id says which job). work_order_ids is the whole list. Runs as the
-- caller. Returns the permit's id.
create function public.jobs_save_permit(permit_id uuid, job_id uuid, kind text, issued_by text, number text,
                                        cost_cents integer, status text, valid_from date, valid_to date,
                                        notes text, work_order_ids uuid[])
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  saved  uuid := jobs_save_permit.permit_id;
  wanted uuid[] := array(select distinct k from unnest(coalesce(jobs_save_permit.work_order_ids, '{}')) k where k is not null);
begin
  perform public.jobs_require_changer();
  if saved is null then
    insert into public.job_permits (job_id, kind, issued_by, number, cost_cents, status, valid_from, valid_to, notes)
    values (jobs_save_permit.job_id, jobs_save_permit.kind, jobs_save_permit.issued_by, jobs_save_permit.number,
            jobs_save_permit.cost_cents, coalesce(jobs_save_permit.status, 'needed'), jobs_save_permit.valid_from,
            jobs_save_permit.valid_to, jobs_save_permit.notes)
    returning id into saved;
  else
    update public.job_permits x
    set kind = jobs_save_permit.kind, issued_by = jobs_save_permit.issued_by, number = jobs_save_permit.number,
        cost_cents = jobs_save_permit.cost_cents, status = jobs_save_permit.status,
        valid_from = jobs_save_permit.valid_from, valid_to = jobs_save_permit.valid_to, notes = jobs_save_permit.notes
    where x.id = saved;
    if not found then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;
  if jobs_save_permit.work_order_ids is not null then
    delete from public.job_permit_work_orders x where x.permit_id = saved and not (x.work_order_id = any (wanted));
    insert into public.job_permit_work_orders (permit_id, work_order_id)
    select saved, k from unnest(wanted) k
    where not exists (select 1 from public.job_permit_work_orders x where x.permit_id = saved and x.work_order_id = k);
  end if;
  return saved;
end
$$;
revoke execute on function public.jobs_save_permit(uuid, uuid, text, text, text, integer, text, date, date, text, uuid[]) from public, anon;
grant execute on function public.jobs_save_permit(uuid, uuid, text, text, text, integer, text, date, date, text, uuid[]) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Documents
-- ---------------------------------------------------------------------------------------------

-- One private bucket. Path: <client_id>/<job_id>/<document_id>.<pdf|jpg|png>. PDF, JPEG or PNG,
-- up to 20 MB (20 x 1024 x 1024), refused by the storage server before it reaches the folder.
insert into storage.buckets (id, name, public, allowed_mime_types, file_size_limit)
values ('job-documents', 'job-documents', false, array['application/pdf', 'image/jpeg', 'image/png'], 20971520)
on conflict (id) do update set allowed_mime_types = excluded.allowed_mime_types,
                               file_size_limit = excluded.file_size_limit;

create table public.work_order_documents (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  job_id        uuid not null references public.jobs (id),
  work_order_id uuid references public.work_orders (id) on delete cascade,
  permit_id     uuid references public.job_permits (id) on delete set null,
  kind          text not null default 'other',
  file_name     text not null,
  storage_path  text not null,
  uploaded_by   uuid references public.users (id),
  uploaded_at   timestamptz not null default now(),
  constraint work_order_documents_kind check (kind in ('instructions', 'drawing', 'sign_off', 'vendor_quote', 'permit', 'other')),
  constraint work_order_documents_path_key unique (storage_path)
);
create index work_order_documents_client_idx on public.work_order_documents (client_id);
create index work_order_documents_job_idx on public.work_order_documents (job_id);
create index work_order_documents_wo_idx on public.work_order_documents (work_order_id);

select public.foundation_protect_table('public.work_order_documents');

create policy jobs_documents_who on public.work_order_documents as restrictive for select
  using (case when work_order_id is null then public.jobs_caller_sees_job_work(job_id)
              else public.jobs_caller_sees_work_order(work_order_id) end);

-- Is the file in storage, in the signed-in person's business's folder? Our side (the read rule on the bucket asks for the document row, which
-- doesn't exist yet when it's being added).
create function public.jobs_document_file_exists(path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from storage.objects o where o.bucket_id = 'job-documents' and o.name = jobs_document_file_exists.path)
     and split_part(jobs_document_file_exists.path, '/', 1) = public.foundation_current_client_id()::text
$$;
revoke execute on function public.jobs_document_file_exists(text) from public, anon;
grant execute on function public.jobs_document_file_exists(text) to authenticated, service_role;

-- 'jobs'; the job (and the work order and permit, when named) this business's and the same job;
-- a kind of six; a PDF, JPG or PNG name; the file already in this business's folder for this job
-- (app). The file and job never change; kind, file name, work order and permit may.
create function public.jobs_documents_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app  boolean := current_user in ('anon', 'authenticated');
  j    public.jobs;
  w    public.work_orders;
  p    record;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    return old;
  end if;
  select * into j from public.jobs x where x.id = new.job_id;
  if not found or j.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if new.work_order_id is not null then
    select * into w from public.work_orders x where x.id = new.work_order_id;
    if not found or w.client_id <> new.client_id then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    if w.job_id <> new.job_id then
      raise exception 'That work order isn''t on this document''s job.' using errcode = '23514';
    end if;
  end if;
  if new.permit_id is not null then
    select x.client_id, x.job_id into p from public.job_permits x where x.id = new.permit_id;
    if not found or p.client_id <> new.client_id then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    if p.job_id <> new.job_id then
      raise exception 'That permit isn''t on this document''s job.' using errcode = '23514';
    end if;
  end if;
  if new.kind is null or new.kind not in ('instructions', 'drawing', 'sign_off', 'vendor_quote', 'permit', 'other') then
    raise exception 'Pick what kind of document this is.' using errcode = '23514';
  end if;
  new.file_name := btrim(coalesce(new.file_name, ''));
  if new.file_name !~* '\.(pdf|jpe?g|png)$' then
    raise exception 'Only PDF, JPG or PNG files can be added, up to 20 MB.' using errcode = '23514';
  end if;

  if tg_op = 'UPDATE' then
    if new.job_id is distinct from old.job_id or new.storage_path is distinct from old.storage_path then
      raise exception 'Remove it and add the right one instead.' using errcode = '42501';
    end if;
    new.uploaded_by := old.uploaded_by;
    new.uploaded_at := old.uploaded_at;
  else
    if new.storage_path is null
       or new.storage_path !~* ('^' || new.client_id::text || '/' || new.job_id::text || '/[0-9a-f-]{36}\.(pdf|jpe?g|png)$') then
      raise exception 'That document''s file is in another job''s folder.' using errcode = '42501';
    end if;
    if app then
      if not public.jobs_document_file_exists(new.storage_path) then
        raise exception 'The file didn''t upload. Try again.' using errcode = 'P0002';
      end if;
      new.uploaded_by := auth.uid();
      new.uploaded_at := now();
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_documents_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules
  before insert or update or delete on public.work_order_documents
  for each row execute function public.jobs_documents_rules();
create trigger foundation_audit
  after insert or update or delete on public.work_order_documents
  for each row execute function public.foundation_audit();

-- The bucket's rules: own business's folder only. Read: a file whose document the caller may
-- read, or anyone with 'jobs' (who adds them: the file is read back before its row exists).
-- Add: 'jobs', own folder. No one in the app changes or deletes a file (no rule).
create policy jobs_documents_read on storage.objects for select to authenticated
  using (bucket_id = 'job-documents'
         and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text
         and ((select public.foundation_caller_can('jobs'))
              or exists (select 1 from public.work_order_documents d where d.storage_path = objects.name)));
create policy jobs_documents_add on storage.objects for insert to authenticated
  with check (bucket_id = 'job-documents'
              and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text
              and (select public.foundation_caller_can('jobs')));

-- ---------------------------------------------------------------------------------------------
-- 6. Warnings
-- ---------------------------------------------------------------------------------------------

-- The planning warnings for one work order, in order: waits-for, then permits. as_out: count it as
-- out on a tablet (the check-out, before its row is saved). Runs as the caller (security invoker):
-- their own business only. Empty when there are none.
create function public.jobs_planning_warnings_for(work_order_id uuid, as_out boolean)
returns text[]
language sql
stable
set search_path = ''
as $$
  with w as (
    select x.id, x.job_id, x.status, x.work_on,
           jobs_planning_warnings_for.as_out
           or exists (select 1 from public.job_checkouts c where c.work_order_id = x.id and c.state = 'out') as is_out
    from public.work_order_v1 x where x.id = jobs_planning_warnings_for.work_order_id
  ), lines as (
    select 1 as grp, b.number as n1, ''::text as n2,
           format('Waits for WO %s %s, which isn''t done yet.', b.number, b.title) as message
    from w
    join public.work_order_waits_for f on f.work_order_id = w.id
    join public.work_orders b on b.id = f.waits_for_id
    where (w.is_out or w.status = 'done') and b.status not in ('done', 'cancelled')
    union all
    select 2, 0, p.kind || p.id::text,
           case when p.status <> 'approved' then format('%s isn''t approved yet.', p.kind)
                when p.valid_to is not null and w.work_on > p.valid_to
                  then format('%s runs out on %s, before this work order''s day.', p.kind, to_char(p.valid_to, 'YYYY-MM-DD'))
                else format('%s starts on %s, after this work order''s day.', p.kind, to_char(p.valid_from, 'YYYY-MM-DD')) end
    from w
    join public.job_permit_work_orders pw on pw.work_order_id = w.id
    join public.job_permits p on p.id = pw.permit_id
    where w.status in ('open', 'scheduled')
      and (p.status <> 'approved'
           or (w.work_on is not null and p.valid_to is not null and w.work_on > p.valid_to)
           or (w.work_on is not null and p.valid_from is not null and w.work_on < p.valid_from))
  )
  select coalesce(array_agg(message order by grp, n1, n2), '{}') from lines
$$;
revoke execute on function public.jobs_planning_warnings_for(uuid, boolean) from public, anon;
grant execute on function public.jobs_planning_warnings_for(uuid, boolean) to authenticated, service_role;

create function public.jobs_work_order_planning_warnings(work_order_id uuid)
returns text[]
language sql
stable
set search_path = ''
as $$
  select public.jobs_planning_warnings_for(jobs_work_order_planning_warnings.work_order_id, false)
$$;
revoke execute on function public.jobs_work_order_planning_warnings(uuid) from public, anon;
grant execute on function public.jobs_work_order_planning_warnings(uuid) to authenticated, service_role;

-- Every warning per work order, one row each, the same list for the job, the schedule and the
-- tablet. kind: certification (scheduling's check, 5.2, without its "Warning: " in front),
-- waits_for or permit. position orders them within a work order. Nothing can dismiss a warning:
-- it goes away when its cause is fixed. security_invoker: the caller's own business only.
create view public.jobs_work_order_warnings_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.number, x.kind, x.message, x.position
  from public.work_order_v1 w
  cross join lateral (
    select 'certification'::text as kind, regexp_replace(m.message, '^Warning: ', '') as message, m.position::integer
    from unnest(coalesce(public.scheduling_work_order_warnings(w.id), '{}'::text[])) with ordinality as m(message, position)
    union all
    select case when m.message like 'Waits for %' then 'waits_for' else 'permit' end,
           m.message, 1000 + m.position::integer
    from unnest(public.jobs_work_order_planning_warnings(w.id)) with ordinality as m(message, position)
  ) x;

revoke all on public.jobs_work_order_warnings_v1 from public, anon, authenticated, service_role;
grant select on public.jobs_work_order_warnings_v1 to authenticated, service_role;

-- work_order_v1 gains kind, at the end (docs/DEPENDENCIES.md; same rows, same columns before it).
create or replace view public.work_order_v1 with (security_invoker = true) as
  select w.id, w.job_id, j.number as job_number, w.number, w.title, w.status,
         case when w.number = 1 and a.job_id is not null then a.work_on else w.work_on end as work_on,
         case when w.number = 1 and a.job_id is not null then a.start_time else w.start_time end as start_time,
         case when w.number = 1 and a.job_id is not null then a.expected_minutes else w.expected_minutes end
           as expected_minutes,
         w.notes,
         coalesce((select array_agg(c.kind_id order by c.kind_id)
                   from public.work_order_certifications c where c.work_order_id = w.id), '{}'::uuid[])
           as required_kind_ids,
         j.job_type_id, j.customer_id, j.site_id, w.created_at,
         w.kind
  from public.work_orders w
  join public.jobs_job_v1 j on j.id = w.job_id
  left join public.scheduling_assignment_v1 a on a.job_id = w.job_id and w.number = 1;

-- ---------------------------------------------------------------------------------------------
-- 7. The tablet packet: documents and planning warnings
-- ---------------------------------------------------------------------------------------------

-- ---------------------------------------------------------------------------------------------
-- 7. The tablet packet: documents and planning warnings
-- ---------------------------------------------------------------------------------------------

-- A packet plus "documents" (the work order's own and the job-wide ones, oldest first; [] when
-- none: id, kind, file_name, storage_path, work_order_id) and the planning warnings appended to
-- its "warnings" (the certification warnings first, unchanged). The work order counts as out (it
-- is being taken out). Our side: only the check-out functions call it.
create function public.jobs_packet_with_planning(packet jsonb, work_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jobs_packet_with_planning.packet
         || jsonb_build_object(
              'documents',
              coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'file_name', d.file_name,
                                                            'storage_path', d.storage_path, 'work_order_id', d.work_order_id)
                                         order by d.uploaded_at, d.id)
                        from public.work_orders w
                        join public.work_order_documents d
                          on d.job_id = w.job_id and (d.work_order_id is null or d.work_order_id = w.id)
                        where w.id = jobs_packet_with_planning.work_order_id), '[]'::jsonb),
              'warnings',
              coalesce(jobs_packet_with_planning.packet -> 'warnings', '[]'::jsonb)
                || to_jsonb(public.jobs_planning_warnings_for(jobs_packet_with_planning.work_order_id, true)))
$$;
revoke execute on function public.jobs_packet_with_planning(jsonb, uuid) from public, anon, authenticated, service_role;

-- Today's "Take out" (latest: 20261220170000_jobs_field_work_per_work_order.sql). Slice 5.4: only
-- the documents and planning warnings line before the save is new. An outside or client work
-- order 1 is refused by the check-out rule above (jobs_zz_ours_only).
create or replace function public.jobs_check_out(job_id uuid, device_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  j        public.jobs;
  w1       public.work_orders;
  a        record;
  dev      text := btrim(coalesce(jobs_check_out.device_id, ''));
  kinds    uuid[];
  warning  text;
  new_id   uuid := gen_random_uuid();
  packet   jsonb;
  out_who  text;
begin
  if me is null then
    raise exception 'Only the person assigned to this job can take it out.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = jobs_check_out.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into w1 from public.work_orders w where w.job_id = j.id and w.number = 1;

  select u.full_name into out_who
  from public.job_checkouts c left join public.foundation_user_v1 u on u.id = c.user_id
  where c.work_order_id = w1.id and c.state = 'out';
  if found then
    raise exception 'This job is already out on %''s tablet.', coalesce(out_who, 'someone') using errcode = '23514';
  end if;
  if j.status <> 'scheduled' or w1.status is distinct from 'scheduled' then
    raise exception 'Only a scheduled job can be taken out.' using errcode = '23514';
  end if;

  select s.user_id, s.person_name, s.work_on, s.start_time, s.expected_minutes into a
  from public.scheduling_assignment_v1 s where s.job_id = j.id;
  if a.user_id is null or a.user_id is distinct from auth.uid()
     or not exists (select 1 from public.foundation_user_v1 u where u.id = auth.uid() and u.status = 'active') then
    raise exception 'Only the person assigned to this job can take it out.' using errcode = '42501';
  end if;
  if dev = '' then
    raise exception 'This device has no id. Reload the app and try again.' using errcode = '22023';
  end if;

  select t.required_kind_ids into kinds from public.jobs_job_type_v1 t where t.id = j.job_type_id;
  warning := public.jobs_cert_warning(j.id, a.work_on, a.person_name);

  select jsonb_build_object(
           'checkout_id', new_id,
           'job_id', j.id,
           'client_id', j.client_id,
           'user_id', a.user_id,
           'person_name', a.person_name,
           'device_id', dev,
           'work_on', a.work_on,
           'start_time', a.start_time,
           'expected_minutes', a.expected_minutes,
           'job_number', j.number,
           'description', j.description,
           'due_on', j.due_on,
           'job_type', t.name,
           'certifications', coalesce((select jsonb_agg(k.name order by k.name)
                                       from public.people_certification_kind_v1 k
                                       where k.id = any (coalesce(kinds, '{}'))), '[]'::jsonb),
           'warnings', case when warning is null then '[]'::jsonb else jsonb_build_array(warning) end,
           'customer', c.name,
           'customer_contact', c.contact_name,
           'customer_phone', c.phone,
           'site', jsonb_build_object('name', s.name, 'street', s.street, 'city', s.city,
                                      'province', s.province, 'postal_code', s.postal_code),
           'machine', case when e.id is null then null
                           else jsonb_build_object('name', e.name, 'make', e.make, 'model', e.model, 'serial', e.serial) end,
           'checked_out_at', now())
    into packet
  from public.job_types t
  left join public.customers_customer_v1 c on c.id = j.customer_id
  left join public.customers_site_v1 s on s.id = j.site_id
  left join public.customers_equipment_v1 e on e.id = j.equipment_id
  where t.id = j.job_type_id;

  if public.foundation_module_is_on('inventory') then
    packet := packet || jsonb_build_object('parts', public.inventory_packet_parts(j.id));
  end if;

  -- Slice 5.4: documents and the planning warnings.
  packet := public.jobs_packet_with_planning(packet, w1.id);

  insert into public.job_checkouts (id, client_id, job_id, work_order_id, user_id, device_id, work_on, packet)
  values (new_id, me, j.id, w1.id, a.user_id, dev, a.work_on, packet);
  update public.jobs x set status = 'checked_out' where x.id = j.id;
  return packet;
end
$$;
revoke execute on function public.jobs_check_out(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_check_out(uuid, text) to authenticated;

-- The tablet's "Take out" for one work order (latest: 20261220170000_jobs_field_work_per_work_order.sql).
-- Slice 5.4: documents and the planning warnings added to the packet, as above.
-- (Was: the tablet's "Take out" for one work order, any number.) Refuses, in this order: another
-- business's work order; one already out; one that isn't scheduled; anyone but its supervisor
-- (active); a blank device id. Certification warnings go in the packet (scheduling's words), never
-- refused. Work order 1 out = the job is out (checked_out), as today. Returns the packet (also
-- kept on the check-out): the job's packet, plus the work order (work_order_id, work_order_number,
-- work_order_title, work_order_notes), its crew (user_id, name, role: names only), and
-- time_per_person (the shop's setting: false = one total for the work order).
create or replace function public.jobs_check_out_work_order(work_order_id uuid, device_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  boss     constant text := 'Only the supervisor of this work order can take it out.';
  w        public.work_orders;
  v        record;
  j        public.jobs;
  sup      record;
  dev      text := btrim(coalesce(jobs_check_out_work_order.device_id, ''));
  new_id   uuid := gen_random_uuid();
  packet   jsonb;
  out_who  text;
begin
  if me is null then
    raise exception '%', boss using errcode = '42501';
  end if;
  select * into w from public.work_orders x where x.id = jobs_check_out_work_order.work_order_id and x.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = w.job_id for update;
  select * into w from public.work_orders x where x.id = w.id for update;

  select u.full_name into out_who
  from public.job_checkouts c left join public.foundation_user_v1 u on u.id = c.user_id
  where c.work_order_id = w.id and c.state = 'out';
  if found then
    raise exception 'This work order is already out on %''s tablet.', coalesce(out_who, 'someone') using errcode = '23514';
  end if;
  if w.status <> 'scheduled' or (w.number = 1 and j.status <> 'scheduled') then
    raise exception 'Only a scheduled work order can be taken out.' using errcode = '23514';
  end if;

  select p.user_id, p.person_name into sup
  from public.scheduling_work_order_people_v1 p where p.work_order_id = w.id and p.role = 'supervisor';
  if sup.user_id is null or sup.user_id is distinct from auth.uid()
     or not exists (select 1 from public.foundation_user_v1 u where u.id = auth.uid() and u.status = 'active') then
    raise exception '%', boss using errcode = '42501';
  end if;
  if dev = '' then
    raise exception 'This device has no id. Reload the app and try again.' using errcode = '22023';
  end if;

  select x.work_on, x.start_time, x.expected_minutes, x.required_kind_ids into v
  from public.work_order_v1 x where x.id = w.id;

  select jsonb_build_object(
           'checkout_id', new_id,
           'job_id', j.id,
           'client_id', j.client_id,
           'user_id', sup.user_id,
           'person_name', sup.person_name,
           'device_id', dev,
           'work_on', v.work_on,
           'start_time', v.start_time,
           'expected_minutes', v.expected_minutes,
           'job_number', j.number,
           'description', j.description,
           'due_on', j.due_on,
           'job_type', t.name,
           'certifications', coalesce((select jsonb_agg(k.name order by k.name)
                                       from public.people_certification_kind_v1 k
                                       where k.id = any (coalesce(v.required_kind_ids, '{}'))), '[]'::jsonb),
           'warnings', to_jsonb(coalesce(public.scheduling_work_order_warnings(w.id), '{}'::text[])),
           'customer', c.name,
           'customer_contact', c.contact_name,
           'customer_phone', c.phone,
           'site', jsonb_build_object('name', s.name, 'street', s.street, 'city', s.city,
                                      'province', s.province, 'postal_code', s.postal_code),
           'machine', case when e.id is null then null
                           else jsonb_build_object('name', e.name, 'make', e.make, 'model', e.model, 'serial', e.serial) end,
           'checked_out_at', now(),
           'work_order_id', w.id,
           'work_order_number', w.number,
           'work_order_title', w.title,
           'work_order_notes', w.notes,
           'crew', coalesce((select jsonb_agg(jsonb_build_object('user_id', p.user_id, 'name', p.person_name, 'role', p.role)
                                              order by p.person_name)
                             from public.scheduling_work_order_people_v1 p
                             where p.work_order_id = w.id and p.role = 'crew'), '[]'::jsonb),
           'time_per_person', coalesce((select x.time_per_person_on from public.jobs_settings x where x.client_id = me), true))
    into packet
  from public.job_types t
  left join public.customers_customer_v1 c on c.id = j.customer_id
  left join public.customers_site_v1 s on s.id = j.site_id
  left join public.customers_equipment_v1 e on e.id = j.equipment_id
  where t.id = j.job_type_id;

  -- Parts, only with the add-on on: inventory's per-work-order list once it exists; until then,
  -- work order 1 gets today's job list and the others none.
  if public.foundation_module_is_on('inventory') then
    if to_regprocedure('public.inventory_packet_work_order_parts(uuid)') is not null then
      packet := packet || jsonb_build_object('parts', public.inventory_packet_work_order_parts(w.id));
    elsif w.number = 1 then
      packet := packet || jsonb_build_object('parts', public.inventory_packet_parts(j.id));
    end if;
  end if;

  -- Slice 5.4: documents and the planning warnings.
  packet := public.jobs_packet_with_planning(packet, w.id);

  insert into public.job_checkouts (id, client_id, job_id, work_order_id, user_id, device_id, work_on, packet)
  values (new_id, me, j.id, w.id, sup.user_id, dev, v.work_on, packet);
  if w.number = 1 then
    update public.jobs x set status = 'checked_out' where x.id = j.id;
  end if;
  return packet;
end
$$;
revoke execute on function public.jobs_check_out_work_order(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_check_out_work_order(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 8. The version
-- ---------------------------------------------------------------------------------------------

insert into public.module_versions (module, version) values ('jobs', '0.9.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
