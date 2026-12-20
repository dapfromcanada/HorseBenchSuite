-- scheduling, Phase 5 slice 5.2 step 2: crews per work order, and certifications that warn
-- (Derek approved 2026-12-20; modules/scheduling/SPEC.md "Slice 5.2",
-- oversight/SPEC_DRAFT_5_2_work_orders.md). Builds on jobs' step 1 (work_orders, work_order_v1).
--
-- Adds (add-only):
--   work_order_people            (client data: foundation_protect_table, audited) who is on a work
--                                order: one supervisor at most, plus a crew; a person once
--   scheduling_work_order_warnings(work_order_id)   the check across everyone on it: warnings
--   scheduling_set_supervisor, scheduling_add_crew, scheduling_remove_person   (the writers)
--   views scheduling_work_order_v1, scheduling_work_order_people_v1   (jobs, ai, the tablet)
--   module_versions scheduling 0.5.0
-- Changes (same names and arguments):
--   scheduling_assign            a certification problem no longer refuses: it saves, and the work
--                                order shows the warning. Everything else still refuses as today.
--
-- Certifications warn, never block (Derek, 2026-12-19). Still refused, as today: another business,
-- a turned-off person, a past day, an agent, a job out on a tablet, a done or cancelled job, and
-- anyone without 'schedule'.
--
-- Work order 1 is today's assignment. The assignments table stays and scheduling keeps writing it;
-- a trigger keeps work order 1's supervisor the assigned person (the seed's assignments too), and
-- taking the job off the schedule clears work order 1's people. scheduling_assignment_v1/v2 are
-- unchanged and give today's answers.
--
-- The check, per work order on its day, across everyone on it (the supervisor counts as a holder
-- but needs nothing): no warning while someone on it holds each needed certification, valid that
-- day. One person on it: today's words, with "Warning: " in front. Several: one sentence naming
-- the certifications nobody holds. Someone on it who's no longer active is named too.
--
-- New words (for the overseer):
--   "Warning: Jordan Price can't do this job on Dec 22, 2026: missing Manual machining."  (today's
--     sentence with "Warning: " in front)
--   "Warning: Nobody on this work order holds Rigging and Welding on Dec 22, 2026."
--   "Warning: Tom Kowalczyk isn't an active member of this business."
--   "Tom Kowalczyk is already on this work order."
--   "This person isn't on this work order."

-- ---------------------------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------------------------

create table public.work_order_people (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  work_order_id uuid not null references public.work_orders (id) on delete cascade,
  user_id       uuid not null references public.users (id),
  role          text not null,
  -- No foreign key, like assignments.assigned_by: who put them on, null for our side.
  assigned_by   uuid,
  assigned_at   timestamptz not null default now(),
  constraint work_order_people_role check (role in ('supervisor', 'crew')),
  constraint work_order_people_once unique (work_order_id, user_id)
);

create unique index work_order_people_one_supervisor on public.work_order_people (work_order_id)
  where role = 'supervisor';
create index work_order_people_client_idx on public.work_order_people (client_id);
create index work_order_people_user_idx on public.work_order_people (user_id);

select public.foundation_protect_table('public.work_order_people');

-- App users never write it directly (only through the functions below). For everyone, our side
-- included: the work order and the person are this row's business.
create function public.scheduling_work_order_people_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Use Schedule to change the schedule.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if not exists (select 1 from public.work_orders w where w.id = new.work_order_id and w.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.users u where u.id = new.user_id and u.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' then
    new.assigned_at := old.assigned_at;
  end if;
  return new;
end
$$;

create trigger scheduling_rules
  before insert or update or delete on public.work_order_people
  for each row execute function public.scheduling_work_order_people_rules();

create trigger foundation_audit
  after insert or update or delete on public.work_order_people
  for each row execute function public.foundation_audit();

revoke execute on function public.scheduling_work_order_people_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Work order 1 follows the assignment
-- ---------------------------------------------------------------------------------------------

-- The assigned person is work order 1's supervisor (replacing any other, and their crew row if
-- they had one); no assignment, no people on work order 1. Our side (security definer), so it
-- runs for the writers and the seed alike.
create function public.scheduling_assignment_to_work_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  wo uuid;
begin
  select w.id into wo from public.work_orders w
  where w.job_id = coalesce(new.job_id, old.job_id) and w.number = 1;
  if wo is null then
    return null;
  end if;
  if tg_op = 'DELETE' then
    delete from public.work_order_people p where p.work_order_id = wo;
    return null;
  end if;
  if tg_op = 'UPDATE' and new.user_id = old.user_id then
    return null;
  end if;
  delete from public.work_order_people p
  where p.work_order_id = wo and (p.role = 'supervisor' or p.user_id = new.user_id);
  insert into public.work_order_people (client_id, work_order_id, user_id, role, assigned_by)
  values (new.client_id, wo, new.user_id, 'supervisor', new.assigned_by);
  return null;
end
$$;

create trigger scheduling_work_order_one
  after insert or update or delete on public.assignments
  for each row execute function public.scheduling_assignment_to_work_order();

revoke execute on function public.scheduling_assignment_to_work_order() from public, anon, authenticated, service_role;

-- The data move, once: today's assignments become work order 1's supervisors.
insert into public.work_order_people (client_id, work_order_id, user_id, role, assigned_by)
select a.client_id, w.id, a.user_id, 'supervisor', a.assigned_by
from public.assignments a
join public.work_orders w on w.job_id = a.job_id and w.number = 1
on conflict do nothing;

-- ---------------------------------------------------------------------------------------------
-- 3. The check across everyone on a work order: warnings, never a refusal
-- ---------------------------------------------------------------------------------------------

-- Each sentence starts "Warning: "; none = '{}'. Nothing to check (no day, nobody on it, or done
-- or cancelled) = '{}'. Security definer, but only for the caller's own business: the names and
-- certifications of the people on the work order are shown to everyone in it (the work order,
-- the job, the schedule, the tablet).
create function public.scheduling_work_order_warnings(work_order_id uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me      uuid := public.foundation_current_client_id();
  w       public.work_orders;
  day     date;
  kinds   uuid[];
  people  integer;
  one_id  uuid;
  one_nm  text;
  s       text;
  out     text[] := '{}';
  nobody  text[];
begin
  if me is null then
    return '{}';
  end if;
  select * into w from public.work_orders x where x.id = scheduling_work_order_warnings.work_order_id and x.client_id = me;
  if not found or w.status not in ('open', 'scheduled') then
    return '{}';
  end if;
  day := w.work_on;
  if w.number = 1 then
    select a.work_on into day from public.assignments a where a.job_id = w.job_id and a.client_id = me;
    day := coalesce(day, w.work_on);
  end if;
  if day is null then
    return '{}';
  end if;
  select coalesce(array_agg(c.kind_id order by c.kind_id), '{}') into kinds
  from public.work_order_certifications c where c.work_order_id = w.id;

  -- Anyone on it who isn't active any more is named first.
  select coalesce(array_agg(format('Warning: %s isn''t an active member of this business.', u.full_name)
                            order by u.full_name), '{}')
    into out
  from public.work_order_people p join public.users u on u.id = p.user_id
  where p.work_order_id = w.id and u.status <> 'active';

  select count(*), min(p.user_id::text)::uuid into people, one_id
  from public.work_order_people p join public.users u on u.id = p.user_id
  where p.work_order_id = w.id and u.status = 'active';
  if people = 0 or cardinality(kinds) = 0 then
    return out;
  end if;

  if people = 1 then
    select u.full_name into one_nm from public.users u where u.id = one_id;
    s := public.scheduling_cert_sentence(one_nm, one_id, kinds, day);
    if s is not null then
      out := out || ('Warning: ' || s);
    end if;
    return out;
  end if;

  -- Several: the certifications nobody active on it holds, valid that day.
  select coalesce(array_agg(k.name order by k.name), '{}') into nobody
  from unnest(kinds) as kid
  join public.certification_kinds k on k.id = kid
  where not exists (
    select 1 from public.work_order_people p join public.users u on u.id = p.user_id
    where p.work_order_id = w.id and u.status = 'active'
      and not exists (select 1 from public.scheduling_cert_problems(p.user_id, array[kid], day)));
  if cardinality(nobody) > 0 then
    out := out || format('Warning: Nobody on this work order holds %s on %s.',
                         public.scheduling_and_list(nobody), public.scheduling_date_words(day));
  end if;
  return out;
end
$$;

revoke execute on function public.scheduling_work_order_warnings(uuid) from public, anon;
grant execute on function public.scheduling_work_order_warnings(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. Assigning: a certification problem saves, with a warning (body as in 20261209400000)
-- ---------------------------------------------------------------------------------------------

create or replace function public.scheduling_assign(job_id uuid, user_id uuid, work_on date,
                                                    start_time time default null, expected_minutes integer default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  j        public.jobs;
  person   public.users;
  problems text[] := '{}';
  sentence text;
  saved    uuid;
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;

  -- Lock the job: two office people saving at once queue here.
  select * into j from public.jobs x where x.id = scheduling_assign.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be scheduled.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be scheduled.' using errcode = '23514';
  end if;
  sentence := public.scheduling_out_sentence(j.id);
  if sentence is not null then
    raise exception '%', sentence using errcode = '23514';
  end if;

  if scheduling_assign.work_on is null then
    problems := problems || 'Choose a day.'::text;
  elsif scheduling_assign.work_on < public.foundation_client_today(me) then
    problems := problems || 'Choose today or a later day.'::text;
  end if;
  if scheduling_assign.expected_minutes < 0 then
    problems := problems || 'The expected time can''t be less than 0.'::text;
  end if;

  if scheduling_assign.user_id is null then
    problems := problems || 'Choose a person.'::text;
  else
    select * into person from public.users u where u.id = scheduling_assign.user_id and u.client_id = me;
    if not found then
      problems := problems || 'This person can''t be scheduled.'::text;  -- never another business's name
    elsif person.status <> 'active' then
      problems := problems || format('%s can''t be scheduled: not an active member of this business.', person.full_name);
    end if;
    -- A missing, expired, not yet valid or archived certification no longer refuses (slice 5.2):
    -- work order 1 shows it as a warning (scheduling_work_order_warnings).
  end if;

  if cardinality(problems) > 0 then
    raise exception '%', array_to_string(problems, ' ') using errcode = '23514';
  end if;

  update public.assignments a
  set user_id = scheduling_assign.user_id, work_on = scheduling_assign.work_on,
      start_time = scheduling_assign.start_time, expected_minutes = scheduling_assign.expected_minutes,
      assigned_by = auth.uid()
  where a.job_id = j.id
  returning a.id into saved;
  if saved is null then
    insert into public.assignments (client_id, job_id, user_id, work_on, start_time, expected_minutes, assigned_by)
    values (me, j.id, scheduling_assign.user_id, scheduling_assign.work_on, scheduling_assign.start_time,
            scheduling_assign.expected_minutes, auth.uid())
    returning id into saved;
  end if;

  perform public.jobs_mark_scheduled(j.id);
  return saved;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 5. Who is on a work order: the writers ('schedule')
-- ---------------------------------------------------------------------------------------------

-- The caller, the work order (this business's, locked with its job), and what still refuses:
-- done or cancelled, out on a tablet, a past day.
create function public.scheduling_work_order_for_change(work_order_id uuid)
returns public.work_orders
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  w   public.work_orders;
  day date;
  s   text;
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into w from public.work_orders x where x.id = scheduling_work_order_for_change.work_order_id and x.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  perform 1 from public.jobs j where j.id = w.job_id for update;
  select * into w from public.work_orders x where x.id = w.id for update;
  if w.status in ('done', 'cancelled') then
    raise exception 'This work order is % and can''t be changed.', w.status using errcode = '23514';
  end if;
  s := public.scheduling_out_sentence(w.job_id);
  if s is not null then
    raise exception '%', s using errcode = '23514';
  end if;
  day := w.work_on;
  if w.number = 1 then
    select a.work_on into day from public.assignments a where a.job_id = w.job_id and a.client_id = me;
    day := coalesce(day, w.work_on);
  end if;
  if day < public.foundation_client_today(me) then
    raise exception 'Choose today or a later day.' using errcode = '23514';
  end if;
  return w;
end
$$;

-- A person this business may put on a work order: theirs, and active.
create function public.scheduling_person_for_work_order(user_id uuid)
returns public.users
language plpgsql
security definer
set search_path = ''
as $$
declare
  person public.users;
begin
  select * into person from public.users u
  where u.id = scheduling_person_for_work_order.user_id and u.client_id = public.foundation_current_client_id();
  if not found then
    raise exception 'This person can''t be scheduled.' using errcode = '23514';
  end if;
  if person.status <> 'active' then
    raise exception '% can''t be scheduled: not an active member of this business.', person.full_name using errcode = '23514';
  end if;
  return person;
end
$$;

revoke execute on function public.scheduling_work_order_for_change(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.scheduling_person_for_work_order(uuid) from public, anon, authenticated, service_role;

-- The supervisor (null = nobody). Work order 1's supervisor is the job's assignment: it moves the
-- assignment to that person on the same day (scheduling_assign), or takes the job off the
-- schedule (scheduling_unassign). Returns the work order's warnings.
create function public.scheduling_set_supervisor(work_order_id uuid, user_id uuid)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  me     uuid := public.foundation_current_client_id();
  w      public.work_orders := public.scheduling_work_order_for_change(scheduling_set_supervisor.work_order_id);
  a      public.assignments;
  person public.users;
begin
  if w.number = 1 then
    select * into a from public.assignments x where x.job_id = w.job_id and x.client_id = me;
    if scheduling_set_supervisor.user_id is null then
      perform public.scheduling_unassign(w.job_id);
    elsif not found then
      raise exception 'This job isn''t on the schedule.' using errcode = '23514';
    else
      perform public.scheduling_assign(w.job_id, scheduling_set_supervisor.user_id, a.work_on, a.start_time, a.expected_minutes);
    end if;
    return public.scheduling_work_order_warnings(w.id);
  end if;

  if scheduling_set_supervisor.user_id is null then
    delete from public.work_order_people p where p.work_order_id = w.id and p.role = 'supervisor';
    return public.scheduling_work_order_warnings(w.id);
  end if;
  person := public.scheduling_person_for_work_order(scheduling_set_supervisor.user_id);
  delete from public.work_order_people p
  where p.work_order_id = w.id and (p.role = 'supervisor' or p.user_id = person.id);
  insert into public.work_order_people (client_id, work_order_id, user_id, role, assigned_by)
  values (me, w.id, person.id, 'supervisor', auth.uid());
  return public.scheduling_work_order_warnings(w.id);
end
$$;

-- Add one person to the crew. Returns the work order's warnings.
create function public.scheduling_add_crew(work_order_id uuid, user_id uuid)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  me     uuid := public.foundation_current_client_id();
  w      public.work_orders := public.scheduling_work_order_for_change(scheduling_add_crew.work_order_id);
  person public.users := public.scheduling_person_for_work_order(scheduling_add_crew.user_id);
begin
  if exists (select 1 from public.work_order_people p where p.work_order_id = w.id and p.user_id = person.id) then
    raise exception '% is already on this work order.', person.full_name using errcode = '23505';
  end if;
  insert into public.work_order_people (client_id, work_order_id, user_id, role, assigned_by)
  values (me, w.id, person.id, 'crew', auth.uid());
  return public.scheduling_work_order_warnings(w.id);
end
$$;

-- Take one person off (crew or supervisor). Work order 1's supervisor: the job comes off the
-- schedule (scheduling_unassign). Returns the work order's warnings.
create function public.scheduling_remove_person(work_order_id uuid, user_id uuid)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  w    public.work_orders := public.scheduling_work_order_for_change(scheduling_remove_person.work_order_id);
  role text;
begin
  select p.role into role from public.work_order_people p
  where p.work_order_id = w.id and p.user_id = scheduling_remove_person.user_id;
  if not found then
    raise exception 'This person isn''t on this work order.' using errcode = '23514';
  end if;
  if w.number = 1 and role = 'supervisor' then
    perform public.scheduling_unassign(w.job_id);
  else
    delete from public.work_order_people p where p.work_order_id = w.id and p.user_id = scheduling_remove_person.user_id;
  end if;
  return public.scheduling_work_order_warnings(w.id);
end
$$;

revoke execute on function public.scheduling_set_supervisor(uuid, uuid) from public, anon, service_role;
grant execute on function public.scheduling_set_supervisor(uuid, uuid) to authenticated;
revoke execute on function public.scheduling_add_crew(uuid, uuid) from public, anon, service_role;
grant execute on function public.scheduling_add_crew(uuid, uuid) to authenticated;
revoke execute on function public.scheduling_remove_person(uuid, uuid) from public, anon, service_role;
grant execute on function public.scheduling_remove_person(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. The views (jobs, ai, the tablet; docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- Who is on each work order. security_invoker: the caller's own business; names as
-- foundation_user_v1 shows them to the caller.
create view public.scheduling_work_order_people_v1 with (security_invoker = true) as
  select p.work_order_id, p.user_id, u.full_name as person_name, p.role, p.assigned_by, p.assigned_at
  from public.work_order_people p
  left join public.foundation_user_v1 u on u.id = p.user_id
  where p.client_id = (select public.foundation_current_client_id());

-- One row per work order: jobs' work_order_v1, then its job, who is on it and its warnings.
-- Names come from scheduling_work_order_people_v1 (a tech sees only their own); warnings name
-- everyone, for everyone in the business.
create view public.scheduling_work_order_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.job_number, w.number, w.title, w.status,
         w.work_on, w.start_time, w.expected_minutes, w.required_kind_ids,
         j.status as job_status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id,
         sup.user_id as supervisor_id, sup.person_name as supervisor_name,
         coalesce(cr.ids, '{}'::uuid[]) as crew_ids, coalesce(cr.names, '{}'::text[]) as crew_names,
         public.scheduling_work_order_warnings(w.id) as warnings,
         co.job_id is not null as checked_out, co.user_id as checked_out_by, co.person_name as checked_out_by_name
  from public.work_order_v1 w
  join public.jobs_job_v1 j on j.id = w.job_id
  left join public.scheduling_work_order_people_v1 sup on sup.work_order_id = w.id and sup.role = 'supervisor'
  left join lateral (
    select array_agg(c.user_id order by c.person_name, c.user_id) as ids,
           array_agg(coalesce(c.person_name, '') order by c.person_name, c.user_id) as names
    from public.scheduling_work_order_people_v1 c
    where c.work_order_id = w.id and c.role = 'crew') cr on true
  left join public.jobs_checkout_v1 co on co.job_id = w.job_id;

revoke all on public.scheduling_work_order_people_v1 from public, anon, authenticated, service_role;
grant select on public.scheduling_work_order_people_v1 to authenticated, service_role;
revoke all on public.scheduling_work_order_v1 from public, anon, authenticated, service_role;
grant select on public.scheduling_work_order_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.5.0', updated_at = now() where module = 'scheduling';
