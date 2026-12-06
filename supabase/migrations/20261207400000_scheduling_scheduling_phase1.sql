-- scheduling, Phase 1, slice (h): assigning a job to a person on a day, and the certification
-- check (modules/scheduling/SPEC.md, approved by Derek 2026-12-05).
--
-- Why: the database must refuse work given to someone not certified for it on the day of the
-- work (root CLAUDE.md, worst bug #2). The check blocks, never warns, names every problem, and
-- counts "today" as the shop's own date (foundation_client_today(), finding #54), never
-- current_date.
--
-- Adds (add-only):
--   assignments  (client data: foundation_protect_table, audited) one job, one person, one day
--   scheduling_assign, scheduling_unassign, scheduling_cancel_job  (the only writers)
--   scheduling_check_assignment, scheduling_who_can_do, scheduling_people_for_job
--   scheduling_setup_status (always done in Phase 1; no setup step registered)
--   view scheduling_assignment_v1
--   module_versions scheduling 0.1.0
--
-- Who is who (as in foundation): "app user" = database role anon or authenticated. "Our side" =
-- service_role or postgres (migrations, the seed). App users never write assignments directly:
-- only through the three functions below, which are security definer, check the caller
-- themselves (auth.uid(): an active admin or office person of their own business), then write as
-- the function owner. Our side may load rows directly (the seed's history), within one business.
--
-- Depends on (plpgsql bodies, so only needed when they run):
--   jobs        jobs_mark_scheduled, jobs_mark_unscheduled, jobs_cancel; views jobs_job_v1,
--               jobs_job_type_v1; the jobs table for the row lock (owner-to-owner: our own
--               function locks the job so two office people can't assign it at once)
--   people      people_missing_certifications, people_certification_v1
--   foundation  foundation_current_client_id, foundation_client_today(client_id), foundation_user_v1,
--               users (the active-member check inside the security definer functions)

-- ---------------------------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------------------------

create table public.assignments (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients (id),
  job_id           uuid not null references public.jobs (id),
  user_id          uuid not null references public.users (id),
  work_on          date not null,
  start_time       time,
  -- Never saved as a guess: null means "not given" (the screens show the job type's usual time).
  expected_minutes integer,
  -- No foreign key, like audit_log.actor_user_id: who assigned it, null for our side.
  assigned_by      uuid,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint assignments_one_per_job unique (job_id),
  constraint assignments_expected_minutes check (expected_minutes is null or expected_minutes >= 0)
);

create index assignments_client_day_idx on public.assignments (client_id, work_on);
create index assignments_user_idx on public.assignments (user_id);

select public.foundation_protect_table('public.assignments');

-- ---------------------------------------------------------------------------------------------
-- 2. Row rules
-- ---------------------------------------------------------------------------------------------

-- May the signed-in person change the schedule? An active admin (code owner) or office person
-- of their own business. Filters on auth.uid(), so it answers for the caller even inside a
-- security definer function.
create function public.scheduling_caller_can_change()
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

-- assignments: app users never write it directly (only through the functions). For everyone,
-- our side included: the job and the person are this row's business. Named after
-- _foundation_client_id, so another business's client_id gets the wall's message first.
create function public.scheduling_assignments_rules()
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

  if not exists (select 1 from public.jobs j where j.id = new.job_id and j.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.users u where u.id = new.user_id and u.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;

  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

create trigger scheduling_rules
  before insert or update or delete on public.assignments
  for each row execute function public.scheduling_assignments_rules();

create trigger foundation_audit
  after insert or update or delete on public.assignments
  for each row execute function public.foundation_audit();

revoke execute on function public.scheduling_assignments_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. The certification check, in plain words
-- ---------------------------------------------------------------------------------------------

-- A date as messages show it (GUI_Standards.md): "Dec 7, 2026". to_char's Mon is English always.
create function public.scheduling_date_words(d date)
returns text
language sql
immutable
set search_path = ''
as $$
  select to_char(d, 'Mon FMDD, YYYY')
$$;

-- "A", "A and B", "A, B and C".
create function public.scheduling_and_list(items text[])
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when coalesce(cardinality(items), 0) = 0 then ''
    when cardinality(items) = 1 then items[1]
    else array_to_string(items[1:cardinality(items) - 1], ', ') || ' and ' || items[cardinality(items)]
  end
$$;

-- people's check for one person, these kinds, that day, each row with a short phrase:
--   missing Hydraulics repair / Lockout/tagout expired on Dec 12, 2026 /
--   Welding isn't valid until Jan 4, 2027 / Forklift is archived /
--   not an active member of this business
-- valid_from is the issue date, for not_yet_valid. Security invoker: the caller's row rules.
create function public.scheduling_cert_problems(user_id uuid, kind_ids uuid[], on_day date)
returns table (problem text, kind_id uuid, kind_name text, expires_on date, valid_from date, message text)
language sql
stable
set search_path = ''
as $$
  select m.problem, m.kind_id, m.kind_name, m.expires_on, pc.issued_on,
         case m.problem
           when 'missing' then 'missing ' || coalesce(m.kind_name, 'a certification this job needs')
           when 'expired' then m.kind_name || ' expired on ' || public.scheduling_date_words(m.expires_on)
           when 'not_yet_valid' then m.kind_name || ' isn''t valid until ' || public.scheduling_date_words(pc.issued_on)
           when 'archived' then m.kind_name || ' is archived'
           when 'not_active' then 'not an active member of this business'
           else m.problem
         end
  from public.people_missing_certifications(scheduling_cert_problems.user_id,
                                            scheduling_cert_problems.kind_ids,
                                            scheduling_cert_problems.on_day) m
  left join public.people_certification_v1 pc
    on m.problem = 'not_yet_valid' and pc.user_id = scheduling_cert_problems.user_id and pc.kind_id = m.kind_id
$$;

-- The refusal sentence for one person, or null when they're fine:
--   "Jordan Price can't do this job on Dec 7, 2026: missing Hydraulics repair and Lockout/tagout."
-- Missing certifications are grouped; every other problem is named on its own, after them.
create function public.scheduling_cert_sentence(person_name text, user_id uuid, kind_ids uuid[], on_day date)
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  missing text[];
  others  text[];
  parts   text[] := '{}';
begin
  select coalesce(array_agg(coalesce(p.kind_name, 'a certification this job needs') order by p.kind_name)
                    filter (where p.problem = 'missing'), '{}'),
         coalesce(array_agg(p.message order by p.kind_name) filter (where p.problem not in ('missing', 'not_active')), '{}')
  into missing, others
  from public.scheduling_cert_problems(scheduling_cert_sentence.user_id, scheduling_cert_sentence.kind_ids,
                                       scheduling_cert_sentence.on_day) p;
  if cardinality(missing) > 0 then
    parts := parts || ('missing ' || public.scheduling_and_list(missing));
  end if;
  parts := parts || others;
  if cardinality(parts) = 0 then
    return null;
  end if;
  return format('%s can''t do this job on %s: %s.', person_name,
                public.scheduling_date_words(on_day), array_to_string(parts, '; '));
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 4. The functions other modules and the screens call
-- ---------------------------------------------------------------------------------------------

-- Is this job's assignment fine on that day? One row per problem; no rows = fine.
--   The first four columns are people_missing_certifications' own, in its order (agreed with
--   jobs); then valid_from (the issue date, for not_yet_valid), who, and a short phrase.
--   problem: people's (missing, expired, not_yet_valid, archived, not_active), or not_assigned
--   (no assignment for this job in the caller's business; every other column empty but message).
-- Checked against on_day (the day of the work, or the done day), never today. Security invoker
-- (works inside jobs' security definer functions too: the caller's JWT still names the business);
-- the assignment is read from this business only, so a job id from elsewhere is not_assigned.
create function public.scheduling_check_assignment(job_id uuid, on_day date)
returns table (kind_id uuid, kind_name text, problem text, expires_on date, valid_from date,
               user_id uuid, person_name text, message text)
language plpgsql
stable
set search_path = ''
as $$
declare
  me   uuid := public.foundation_current_client_id();
  a    public.assignments;
  kinds uuid[];
  who  text;
begin
  if me is null then
    raise exception 'Sign in to check the schedule.' using errcode = '42501';
  end if;
  if on_day is null then
    raise exception 'A day is needed to check the schedule.' using errcode = '22004';
  end if;

  select * into a from public.assignments x
  where x.job_id = scheduling_check_assignment.job_id and x.client_id = me;
  if not found then
    return query select null::uuid, null::text, 'not_assigned'::text, null::date, null::date,
                        null::uuid, null::text, 'This job isn''t on the schedule.'::text;
    return;
  end if;

  select t.required_kind_ids into kinds
  from public.jobs_job_v1 j join public.jobs_job_type_v1 t on t.id = j.job_type_id
  where j.id = a.job_id;
  select u.full_name into who from public.foundation_user_v1 u where u.id = a.user_id;

  return query
    select p.kind_id, p.kind_name, p.problem, p.expires_on, p.valid_from, a.user_id, who,
           case when p.problem = 'not_active' then coalesce(who, 'This person') || ' isn''t an active member of this business.'
                else p.message end
    from public.scheduling_cert_problems(a.user_id, coalesce(kinds, '{}'), on_day) p;
end
$$;

-- Everyone in the business who could be scheduled (active people), with whether they can do
-- this job that day and, if not, why (the phrases, joined with "; "). The Schedule form's
-- "show everyone" list. Security invoker.
create function public.scheduling_people_for_job(job_id uuid, on_day date)
returns table (user_id uuid, person_name text, role text, can_do boolean, reason text)
language plpgsql
stable
set search_path = ''
as $$
declare
  kinds uuid[];
begin
  if public.foundation_current_client_id() is null then
    raise exception 'Sign in to check the schedule.' using errcode = '42501';
  end if;
  if on_day is null then
    raise exception 'Choose a day.' using errcode = '22004';
  end if;
  select t.required_kind_ids into kinds
  from public.jobs_job_v1 j join public.jobs_job_type_v1 t on t.id = j.job_type_id
  where j.id = scheduling_people_for_job.job_id;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;

  return query
    select u.id, u.full_name, u.role, r.reason is null, r.reason
    from public.foundation_user_v1 u
    cross join lateral (
      select string_agg(p.message, '; ' order by p.problem <> 'not_active', p.kind_name) as reason
      from public.scheduling_cert_problems(u.id, kinds, on_day) p) r
    where u.status in ('active', 'invited', 'disabled')
    order by r.reason is not null, u.full_name;
end
$$;

-- Active people of the business with no problem for that job's type that day.
create function public.scheduling_who_can_do(job_id uuid, on_day date)
returns table (user_id uuid, person_name text, role text)
language sql
stable
set search_path = ''
as $$
  select p.user_id, p.person_name, p.role
  from public.scheduling_people_for_job(scheduling_who_can_do.job_id, scheduling_who_can_do.on_day) p
  where p.can_do
$$;

-- The Schedule form's Save: check everything, then save or move the assignment, then
-- jobs_mark_scheduled. One transaction: all or nothing. Every problem is listed in one
-- message. Returns the assignment's id.
create function public.scheduling_assign(job_id uuid, user_id uuid, work_on date,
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
  kinds    uuid[];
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

  if scheduling_assign.work_on is null then
    problems := problems || 'Choose a day.'::text;
  -- The shop's date for this business. Named explicitly: inside this security definer function
  -- foundation counts the caller as our side, which the no-argument form refuses.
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
    elsif scheduling_assign.work_on is not null then
      select t.required_kind_ids into kinds from public.jobs_job_type_v1 t where t.id = j.job_type_id;
      sentence := public.scheduling_cert_sentence(person.full_name, person.id, coalesce(kinds, '{}'),
                                                  scheduling_assign.work_on);
      if sentence is not null then
        problems := problems || sentence;
      end if;
    end if;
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

  -- open -> scheduled; on a move (already scheduled) jobs only re-checks: a backstop.
  perform public.jobs_mark_scheduled(j.id);
  return saved;
end
$$;

-- Take a job off the schedule: remove the assignment, then jobs_mark_unscheduled (scheduled ->
-- open). A done or cancelled job's assignment is history and stays.
create function public.scheduling_unassign(job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  j  public.jobs;
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = scheduling_unassign.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
  end if;
  delete from public.assignments a where a.job_id = j.id and a.client_id = me;
  if not found then
    raise exception 'This job isn''t on the schedule.' using errcode = '23514';
  end if;
  if j.status = 'scheduled' then
    perform public.jobs_mark_unscheduled(j.id);
  end if;
end
$$;

-- Cancel a job from the Job screen, scheduled or not: remove its assignment (and mark it
-- unscheduled), then jobs_cancel. One transaction.
create function public.scheduling_cancel_job(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  j  public.jobs;
begin
  if me is null or not public.scheduling_caller_can_change() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = scheduling_cancel_job.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
  end if;
  delete from public.assignments a where a.job_id = j.id and a.client_id = me;
  if j.status = 'scheduled' then
    perform public.jobs_mark_unscheduled(j.id);
  end if;
  perform public.jobs_cancel(j.id, scheduling_cancel_job.reason);
end
$$;

-- Done in Phase 1, always: nothing to set up yet (no working hours or time off). No setup step
-- is registered (Derek, 2026-12-05). No row when nobody (or nobody with a business) is signed in.
create function public.scheduling_setup_status()
returns table (done boolean, missing text[])
language sql
stable
set search_path = ''
as $$
  select true, '{}'::text[]
  from (select public.foundation_current_client_id() as id) me
  where me.id is not null
$$;

-- ---------------------------------------------------------------------------------------------
-- 5. The view other modules read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- One row per assignment, own business only. problems is live: people's check for work_on, as
-- phrases ("Lockout/tagout expired on Dec 12, 2026"); empty = fine. Only open and scheduled jobs
-- are checked (a done or cancelled job's assignment is history: empty).
create view public.scheduling_assignment_v1 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id
  from public.assignments a
  join public.jobs_job_v1 j on j.id = a.job_id
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_user_v1 u on u.id = a.user_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled')) pr on true
  where a.client_id = (select public.foundation_current_client_id());

-- ---------------------------------------------------------------------------------------------
-- 6. Who may call what
-- ---------------------------------------------------------------------------------------------

revoke all on public.scheduling_assignment_v1 from public, anon, authenticated, service_role;
grant select on public.scheduling_assignment_v1 to authenticated, service_role;

revoke execute on function public.scheduling_caller_can_change() from public, anon;
revoke execute on function public.scheduling_date_words(date) from public, anon;
revoke execute on function public.scheduling_and_list(text[]) from public, anon;
revoke execute on function public.scheduling_cert_problems(uuid, uuid[], date) from public, anon;
revoke execute on function public.scheduling_cert_sentence(text, uuid, uuid[], date) from public, anon;
grant execute on function public.scheduling_caller_can_change() to authenticated, service_role;
grant execute on function public.scheduling_date_words(date) to authenticated, service_role;
grant execute on function public.scheduling_and_list(text[]) to authenticated, service_role;
grant execute on function public.scheduling_cert_problems(uuid, uuid[], date) to authenticated, service_role;
grant execute on function public.scheduling_cert_sentence(text, uuid, uuid[], date) to authenticated, service_role;

revoke execute on function public.scheduling_check_assignment(uuid, date) from public, anon;
revoke execute on function public.scheduling_people_for_job(uuid, date) from public, anon;
revoke execute on function public.scheduling_who_can_do(uuid, date) from public, anon;
revoke execute on function public.scheduling_setup_status() from public, anon;
grant execute on function public.scheduling_check_assignment(uuid, date) to authenticated, service_role;
grant execute on function public.scheduling_people_for_job(uuid, date) to authenticated, service_role;
grant execute on function public.scheduling_who_can_do(uuid, date) to authenticated, service_role;
grant execute on function public.scheduling_setup_status() to authenticated, service_role;

-- The writers: signed-in app users only (they check the caller themselves).
revoke execute on function public.scheduling_assign(uuid, uuid, date, time, integer) from public, anon, service_role;
revoke execute on function public.scheduling_unassign(uuid) from public, anon, service_role;
revoke execute on function public.scheduling_cancel_job(uuid, text) from public, anon, service_role;
grant execute on function public.scheduling_assign(uuid, uuid, date, time, integer) to authenticated;
grant execute on function public.scheduling_unassign(uuid) to authenticated;
grant execute on function public.scheduling_cancel_job(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 7. Version
-- ---------------------------------------------------------------------------------------------

insert into public.module_versions (module, version) values ('scheduling', '0.1.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
