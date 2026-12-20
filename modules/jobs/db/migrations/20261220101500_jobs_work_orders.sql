-- jobs, Phase 5 slice 5.2 step 1: work orders (Derek approved 2026-12-20; modules/jobs/SPEC.md
-- "Slice 5.2", oversight/SPEC_DRAFT_5_2_work_orders.md).
--
-- A job holds one or more work orders. Every job gets work order 1, holding today's job, so
-- everything that works today keeps working.
--
-- Adds (add-only):
--   work_orders                 (client data: foundation_protect_table, audited)
--   work_order_certifications   (client data, audited): what each work order needs
--   jobs_settings               (client data, audited): work_orders_on, default on, admin only
--   jobs_mark_work_order_done(id), jobs_cancel_work_order(id)
--   jobs_work_orders_on(), jobs_set_work_orders_on(is_on)
--   jobs_move_to_work_orders()  the data move (our side; this migration runs it once)
--   view work_order_v1          for scheduling and ai (docs/DEPENDENCIES.md)
--   module_versions jobs 0.7.0
--
-- How the work orders follow the job (until scheduling writes work orders itself, step 2):
--   * A new job gets work order 1 at once: titled after its job type, its status from the job's,
--     and the job type's certifications copied onto it. "At least one work order" always holds.
--   * Work order 1 is the job's assignment: work_order_v1 shows the assignment's day, start time
--     and expected minutes for it while the job has one (scheduling keeps writing assignments for
--     the first work order).
--   * The job's status moves its work orders: scheduled -> work order 1 scheduled; back to open
--     -> work order 1 open, its own day cleared; cancelled -> every unfinished work order
--     cancelled; done -> the last unfinished work order done.
--   * The done rule: a job can be marked done only when at most one work order is unfinished
--     (open or scheduled); Mark done finishes that one. A certification warning never stops it.
--
-- Who: adding and changing work orders and what they need asks 'jobs' (jobs_require_changer, slice
-- 5.1). The setting: only an admin. Everyone in the business reads all three tables.
--
-- New words (for the overseer):
--   "Add a title."
--   "The expected time can't be less than 0."
--   "This work order is done and can't be changed."
--   "This work order is cancelled and can't be changed."
--   "Use Mark done or Cancel to change a work order's status."
--   "Work order numbers are given automatically."
--   "Only an open work order can be removed. Cancel it instead."
--   "This is the job's last work order. Cancel the job instead."
--   "This is the job's last open work order. Use Mark done on the job."
--   "This is the job's last open work order. Cancel the job instead."
--   "Take this work order off the schedule before cancelling it."
--   "Work order 3, Rig and move, isn't done yet. Mark it done or cancel it first."
--   "Work orders 3 and 4 aren't done yet. Mark them done or cancel them first."
--   "This work order already needs Rigging."
--   "You can't change the work orders setting. Only an admin can."

-- ---------------------------------------------------------------------------------------------
-- 1. The tables
-- ---------------------------------------------------------------------------------------------

create table public.work_orders (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients (id),
  job_id           uuid not null references public.jobs (id),
  number           integer not null,
  title            text not null,
  status           text not null default 'open',
  work_on          date,
  start_time       time,
  expected_minutes integer,
  notes            text,
  created_by       uuid references public.users (id),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint work_orders_number_key unique (job_id, number),
  constraint work_orders_number_positive check (number >= 1),
  constraint work_orders_status check (status in ('open', 'scheduled', 'done', 'cancelled')),
  constraint work_orders_expected_minutes check (expected_minutes is null or expected_minutes >= 0)
);

create index work_orders_client_idx on public.work_orders (client_id);
create index work_orders_client_day_idx on public.work_orders (client_id, work_on);

create table public.work_order_certifications (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  work_order_id uuid not null references public.work_orders (id) on delete cascade,
  kind_id       uuid not null references public.certification_kinds (id),
  created_at    timestamptz not null default now(),
  constraint work_order_certifications_pair unique (work_order_id, kind_id)
);

create index work_order_certifications_client_idx on public.work_order_certifications (client_id);
create index work_order_certifications_kind_idx on public.work_order_certifications (kind_id);

-- One row per business; no row = the defaults (work orders on).
create table public.jobs_settings (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null references public.clients (id),
  work_orders_on boolean not null default true,
  updated_at     timestamptz not null default now(),
  constraint jobs_settings_one_per_client unique (client_id)
);

select public.foundation_protect_table('public.work_orders');
select public.foundation_protect_table('public.work_order_certifications');
select public.foundation_protect_table('public.jobs_settings');

-- ---------------------------------------------------------------------------------------------
-- 2. Row rules
-- ---------------------------------------------------------------------------------------------

-- work_orders: who ('jobs'); the job is this business's and still open or scheduled; numbers given
-- here; status only through functions; a title; expected time >= 0; done and cancelled work orders
-- never change; only an open work order is removed, never the job's last.
create function public.jobs_work_orders_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app boolean := current_user in ('anon', 'authenticated');
  j   public.jobs;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    if app then
      if old.status <> 'open' then
        raise exception 'Only an open work order can be removed. Cancel it instead.' using errcode = '23514';
      end if;
      if not exists (select 1 from public.work_orders w where w.job_id = old.job_id and w.id <> old.id) then
        raise exception 'This is the job''s last work order. Cancel the job instead.' using errcode = '23514';
      end if;
    end if;
    return old;
  end if;

  -- The job: this row's business's (app users see only their own, so "not found" is another's).
  select * into j from public.jobs x where x.id = new.job_id;
  if not found or j.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;

  if tg_op = 'UPDATE' then
    if new.job_id is distinct from old.job_id then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    if app then
      if old.status = 'done' then
        raise exception 'This work order is done and can''t be changed.' using errcode = '23514';
      end if;
      if old.status = 'cancelled' then
        raise exception 'This work order is cancelled and can''t be changed.' using errcode = '23514';
      end if;
      if new.number is distinct from old.number then
        raise exception 'Work order numbers are given automatically.' using errcode = '42501';
      end if;
      if new.status is distinct from old.status then
        raise exception 'Use Mark done or Cancel to change a work order''s status.' using errcode = '42501';
      end if;
    end if;
    new.created_at := old.created_at;
    new.created_by := old.created_by;
  else
    if app then
      if new.number is not null then
        raise exception 'Work order numbers are given automatically.' using errcode = '42501';
      end if;
      if new.status is distinct from 'open' then
        raise exception 'Use Mark done or Cancel to change a work order''s status.' using errcode = '42501';
      end if;
      new.created_by := auth.uid();
    end if;
  end if;

  if app then
    if j.status = 'done' then
      raise exception 'This job is done and can''t be changed.' using errcode = '23514';
    end if;
    if j.status = 'cancelled' then
      raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
    end if;
  end if;

  new.title := btrim(coalesce(new.title, ''));
  if new.title = '' then
    raise exception 'Add a title.' using errcode = '23514';
  end if;
  new.notes := nullif(btrim(coalesce(new.notes, '')), '');
  if new.expected_minutes is not null and new.expected_minutes < 0 then
    raise exception 'The expected time can''t be less than 0.' using errcode = '23514';
  end if;

  -- The number, last: the next after the job's highest. The job row's lock makes two added at
  -- the same moment wait for each other: never the same number.
  if tg_op = 'INSERT' and new.number is null then
    perform 1 from public.jobs x where x.id = new.job_id for update;
    select coalesce(max(w.number), 0) + 1 into new.number from public.work_orders w where w.job_id = new.job_id;
  end if;

  new.updated_at := now();
  return new;
end
$$;

-- work_order_certifications: who ('jobs'); the work order and the kind are this row's business's;
-- the kind isn't archived (when added); the work order is still open or scheduled; once each.
create function public.jobs_work_order_certifications_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app        boolean := current_user in ('anon', 'authenticated');
  wo         public.work_orders;
  kind_name  text;
  kind_gone  boolean;
  kind_owner uuid;
begin
  perform public.jobs_require_changer();
  if tg_op = 'DELETE' then
    if app then
      select * into wo from public.work_orders w where w.id = old.work_order_id;
      if found and wo.status in ('done', 'cancelled') then
        raise exception 'This work order is % and can''t be changed.', wo.status using errcode = '23514';
      end if;
    end if;
    return old;
  end if;

  select * into wo from public.work_orders w where w.id = new.work_order_id;
  if (found and wo.client_id <> new.client_id) or (not found and new.work_order_id is not null) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if app and wo.status in ('done', 'cancelled') then
    raise exception 'This work order is % and can''t be changed.', wo.status using errcode = '23514';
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

  if app and kind_gone and (tg_op = 'INSERT' or new.kind_id is distinct from old.kind_id) then
    raise exception '% is archived. Bring it back first.', kind_name using errcode = '23514';
  end if;
  if exists (select 1 from public.work_order_certifications c
             where c.work_order_id = new.work_order_id and c.kind_id = new.kind_id and c.id <> new.id) then
    raise exception 'This work order already needs %.', kind_name using errcode = '23505';
  end if;

  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

-- jobs_settings: only an admin changes it (our side may too); never deleted from the app.
create function public.jobs_settings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and not public.foundation_caller_is_admin() then
    raise exception 'You can''t change the work orders setting. Only an admin can.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  new.updated_at := now();
  return new;
end
$$;

create trigger jobs_rules
  before insert or update or delete on public.work_orders
  for each row execute function public.jobs_work_orders_rules();
create trigger jobs_rules
  before insert or update or delete on public.work_order_certifications
  for each row execute function public.jobs_work_order_certifications_rules();
create trigger jobs_rules
  before insert or update or delete on public.jobs_settings
  for each row execute function public.jobs_settings_rules();

create trigger foundation_audit
  after insert or update or delete on public.work_orders
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.work_order_certifications
  for each row execute function public.foundation_audit();
create trigger foundation_audit
  after insert or update or delete on public.jobs_settings
  for each row execute function public.foundation_audit();

revoke execute on function public.jobs_work_orders_rules() from public, anon, authenticated, service_role;
revoke execute on function public.jobs_work_order_certifications_rules() from public, anon, authenticated, service_role;
revoke execute on function public.jobs_settings_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. A new work order needs what its job type needs
-- ---------------------------------------------------------------------------------------------

-- After a work order is added, the job type's certifications are copied onto it (the office can
-- then add or remove items). Our side, so the copy never trips the caller's checks twice.
create function public.jobs_work_order_copy_certifications()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.work_order_certifications (client_id, work_order_id, kind_id)
  select new.client_id, new.id, c.kind_id
  from public.jobs j
  join public.job_type_certifications c on c.job_type_id = j.job_type_id
  where j.id = new.job_id
  on conflict (work_order_id, kind_id) do nothing;
  return null;
end
$$;

create trigger jobs_copy_certifications
  after insert on public.work_orders
  for each row execute function public.jobs_work_order_copy_certifications();

revoke execute on function public.jobs_work_order_copy_certifications() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. Every job has a work order, and its work orders follow its status
-- ---------------------------------------------------------------------------------------------

-- A work order's status for a job's status (checked_out is still scheduled).
create function public.jobs_work_order_status_for(job_status text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case job_status
           when 'checked_out' then 'scheduled'
           when 'scheduled' then 'scheduled'
           when 'done' then 'done'
           when 'cancelled' then 'cancelled'
           else 'open' end
$$;

-- A new job gets work order 1, titled after its job type. Our side (security definer): whoever
-- may add the job may have its first work order.
create function public.jobs_job_first_work_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.work_orders (client_id, job_id, number, title, status, created_by)
  select new.client_id, new.id, 1, t.name, public.jobs_work_order_status_for(new.status), new.created_by
  from public.job_types t where t.id = new.job_type_id;
  return null;
end
$$;

-- The job's status moves its work orders, and the done rule. Our side (security definer).
create function public.jobs_job_work_orders_follow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  others   integer[];
  titles   text[];
begin
  if new.status = 'done' then
    -- Every unfinished work order but the first unfinished one must be done or cancelled.
    select array_agg(w.number order by w.number), array_agg(w.title order by w.number)
      into others, titles
    from public.work_orders w
    where w.job_id = new.id and w.status in ('open', 'scheduled')
      and w.number > (select min(x.number) from public.work_orders x
                      where x.job_id = new.id and x.status in ('open', 'scheduled'));
    if cardinality(others) = 1 then
      raise exception 'Work order %, %, isn''t done yet. Mark it done or cancel it first.', others[1], titles[1]
        using errcode = '23514';
    elsif cardinality(others) > 1 then
      raise exception 'Work orders % and % aren''t done yet. Mark them done or cancel them first.',
        array_to_string(others[1:cardinality(others) - 1], ', '), others[cardinality(others)]
        using errcode = '23514';
    end if;
    update public.work_orders w set status = 'done'
    where w.job_id = new.id and w.status in ('open', 'scheduled');
  elsif new.status = 'cancelled' then
    update public.work_orders w set status = 'cancelled'
    where w.job_id = new.id and w.status in ('open', 'scheduled');
  elsif new.status in ('scheduled', 'checked_out') then
    update public.work_orders w set status = 'scheduled'
    where w.job_id = new.id and w.number = 1 and w.status = 'open';
  elsif new.status = 'open' then
    update public.work_orders w set status = 'open', work_on = null, start_time = null, expected_minutes = null
    where w.job_id = new.id and w.number = 1 and w.status = 'scheduled';
  end if;
  return null;
end
$$;

create trigger jobs_first_work_order
  after insert on public.jobs
  for each row execute function public.jobs_job_first_work_order();
create trigger jobs_work_orders_follow
  after update of status on public.jobs
  for each row when (old.status is distinct from new.status)
  execute function public.jobs_job_work_orders_follow();

revoke execute on function public.jobs_job_first_work_order() from public, anon, authenticated, service_role;
revoke execute on function public.jobs_job_work_orders_follow() from public, anon, authenticated, service_role;

-- A business's first job type makes its jobs settings row (work orders on), so every business
-- using jobs has one. Our side.
create function public.jobs_settings_for_new_type()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.jobs_settings (client_id) values (new.client_id)
  on conflict (client_id) do nothing;
  return null;
end
$$;

create trigger jobs_settings_row
  after insert on public.job_types
  for each row execute function public.jobs_settings_for_new_type();

revoke execute on function public.jobs_settings_for_new_type() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Work order status (functions only)
-- ---------------------------------------------------------------------------------------------

-- Mark one work order done. The job's last unfinished one is finished by the job's own Mark done
-- (which asks how long and when). 'jobs'. Security definer: checks the caller, then changes the
-- row as our side.
create function public.jobs_mark_work_order_done(work_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  w  public.work_orders;
begin
  if me is null or not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  select * into w from public.work_orders x
  where x.id = jobs_mark_work_order_done.work_order_id and x.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  perform 1 from public.jobs j where j.id = w.job_id for update;
  select * into w from public.work_orders x where x.id = w.id for update;
  if w.status in ('done', 'cancelled') then
    raise exception 'This work order is % and can''t be changed.', w.status using errcode = '23514';
  end if;
  if not exists (select 1 from public.work_orders x
                 where x.job_id = w.job_id and x.id <> w.id and x.status in ('open', 'scheduled')) then
    raise exception 'This is the job''s last open work order. Use Mark done on the job.' using errcode = '23514';
  end if;
  update public.work_orders x set status = 'done' where x.id = w.id;
end
$$;

-- Cancel one open work order. A scheduled one comes off the schedule first; the job's last
-- unfinished one goes with the job (Cancel job). 'jobs'.
create function public.jobs_cancel_work_order(work_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  w  public.work_orders;
begin
  if me is null or not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  select * into w from public.work_orders x
  where x.id = jobs_cancel_work_order.work_order_id and x.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  perform 1 from public.jobs j where j.id = w.job_id for update;
  select * into w from public.work_orders x where x.id = w.id for update;
  if w.status in ('done', 'cancelled') then
    raise exception 'This work order is % and can''t be changed.', w.status using errcode = '23514';
  end if;
  if w.status = 'scheduled' then
    raise exception 'Take this work order off the schedule before cancelling it.' using errcode = '23514';
  end if;
  if not exists (select 1 from public.work_orders x
                 where x.job_id = w.job_id and x.id <> w.id and x.status in ('open', 'scheduled')) then
    raise exception 'This is the job''s last open work order. Cancel the job instead.' using errcode = '23514';
  end if;
  update public.work_orders x set status = 'cancelled' where x.id = w.id;
end
$$;

-- The Work order form's "Save": the work order and what it needs, in one transaction (all or
-- nothing). New when work_order_id is null (then job_id says which job). kind_ids is the whole
-- list (empty = nothing needed; null = leave it as it is, so a new one keeps its job type's).
-- Runs as the caller: every row rule above applies. Returns the work order's id.
create function public.jobs_save_work_order(work_order_id uuid, job_id uuid, title text, work_on date,
                                            start_time time, expected_minutes integer, notes text, kind_ids uuid[])
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  saved  uuid := jobs_save_work_order.work_order_id;
  wanted uuid[] := array(select distinct k from unnest(coalesce(jobs_save_work_order.kind_ids, '{}')) k where k is not null);
begin
  perform public.jobs_require_changer();
  if saved is null then
    insert into public.work_orders (job_id, title, work_on, start_time, expected_minutes, notes)
    values (jobs_save_work_order.job_id, jobs_save_work_order.title, jobs_save_work_order.work_on,
            jobs_save_work_order.start_time, jobs_save_work_order.expected_minutes, jobs_save_work_order.notes)
    returning id into saved;
  else
    update public.work_orders w
    set title = jobs_save_work_order.title, work_on = jobs_save_work_order.work_on,
        start_time = jobs_save_work_order.start_time, expected_minutes = jobs_save_work_order.expected_minutes,
        notes = jobs_save_work_order.notes
    where w.id = saved;
    if not found then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;
  if jobs_save_work_order.kind_ids is not null then
    delete from public.work_order_certifications c where c.work_order_id = saved and not (c.kind_id = any (wanted));
    insert into public.work_order_certifications (work_order_id, kind_id)
    select saved, k from unnest(wanted) k
    where not exists (select 1 from public.work_order_certifications c where c.work_order_id = saved and c.kind_id = k);
  end if;
  return saved;
end
$$;

revoke execute on function public.jobs_save_work_order(uuid, uuid, text, date, time, integer, text, uuid[]) from public, anon;
grant execute on function public.jobs_save_work_order(uuid, uuid, text, date, time, integer, text, uuid[]) to authenticated, service_role;

revoke execute on function public.jobs_mark_work_order_done(uuid) from public, anon, service_role;
grant execute on function public.jobs_mark_work_order_done(uuid) to authenticated;
revoke execute on function public.jobs_cancel_work_order(uuid) from public, anon, service_role;
grant execute on function public.jobs_cancel_work_order(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. The setting
-- ---------------------------------------------------------------------------------------------

-- Is "Work orders" on for the signed-in person's business? No row = on (the default).
create function public.jobs_work_orders_on()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((select s.work_orders_on from public.jobs_settings s
                   where s.client_id = public.foundation_current_client_id()), true)
$$;

-- Turn it on or off (Settings; only an admin: the row rule says so). Runs as the caller.
create function public.jobs_set_work_orders_on(is_on boolean)
returns void
language plpgsql
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or not public.foundation_caller_is_admin() then
    raise exception 'You can''t change the work orders setting. Only an admin can.' using errcode = '42501';
  end if;
  update public.jobs_settings s set work_orders_on = coalesce(jobs_set_work_orders_on.is_on, true)
  where s.client_id = me;
  if not found then
    insert into public.jobs_settings (client_id, work_orders_on)
    values (me, coalesce(jobs_set_work_orders_on.is_on, true));
  end if;
end
$$;

revoke execute on function public.jobs_work_orders_on() from public, anon;
grant execute on function public.jobs_work_orders_on() to authenticated, service_role;
revoke execute on function public.jobs_set_work_orders_on(boolean) from public, anon, service_role;
grant execute on function public.jobs_set_work_orders_on(boolean) to authenticated;
revoke execute on function public.jobs_work_order_status_for(text) from public, anon;
grant execute on function public.jobs_work_order_status_for(text) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. The data move (once; our side)
-- ---------------------------------------------------------------------------------------------

-- Every job with no work order gets work order 1 (titled after its job type, its status from the
-- job's, the job type's certifications copied by the trigger above), with the assignment's day,
-- start time and expected minutes copied over. Returns how many it made. Safe to run again.
create function public.jobs_move_to_work_orders()
returns integer
language plpgsql
set search_path = ''
as $$
declare
  made integer;
begin
  insert into public.work_orders (client_id, job_id, number, title, status, work_on, start_time,
                                  expected_minutes, created_by, created_at)
  select j.client_id, j.id, 1, t.name, public.jobs_work_order_status_for(j.status),
         a.work_on, a.start_time, a.expected_minutes, j.created_by, j.created_at
  from public.jobs j
  join public.job_types t on t.id = j.job_type_id
  -- Our side, once: scheduling's views show only the signed-in person's business (nothing here),
  -- so the move reads its table, as the seed checks do (docs/DEPENDENCIES.md).
  left join public.assignments a on a.job_id = j.id
  where not exists (select 1 from public.work_orders w where w.job_id = j.id);
  get diagnostics made = row_count;
  insert into public.jobs_settings (client_id)
  select distinct t.client_id from public.job_types t
  on conflict (client_id) do nothing;
  return made;
end
$$;

revoke execute on function public.jobs_move_to_work_orders() from public, anon, authenticated, service_role;

select public.jobs_move_to_work_orders();

-- ---------------------------------------------------------------------------------------------
-- 8. The view scheduling and ai read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- One row per work order. Work order 1 shows its job's assignment day, start time and expected
-- minutes while the job has one (scheduling writes assignments for the first work order), else its
-- own. required_kind_ids: what it needs. security_invoker: the caller's own business only.
create view public.work_order_v1 with (security_invoker = true) as
  select w.id, w.job_id, j.number as job_number, w.number, w.title, w.status,
         case when w.number = 1 and a.job_id is not null then a.work_on else w.work_on end as work_on,
         case when w.number = 1 and a.job_id is not null then a.start_time else w.start_time end as start_time,
         case when w.number = 1 and a.job_id is not null then a.expected_minutes else w.expected_minutes end
           as expected_minutes,
         w.notes,
         coalesce((select array_agg(c.kind_id order by c.kind_id)
                   from public.work_order_certifications c where c.work_order_id = w.id), '{}'::uuid[])
           as required_kind_ids,
         j.job_type_id, j.customer_id, j.site_id, w.created_at
  from public.work_orders w
  join public.jobs_job_v1 j on j.id = w.job_id
  left join public.scheduling_assignment_v1 a on a.job_id = w.job_id and w.number = 1;

revoke all on public.work_order_v1 from public, anon, authenticated, service_role;
grant select on public.work_order_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 9. The version
-- ---------------------------------------------------------------------------------------------

insert into public.module_versions (module, version) values ('jobs', '0.7.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
