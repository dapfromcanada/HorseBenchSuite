-- Phase 4, part 2: "Suggest techs" (modules/ai/SPEC.md, approved by Derek 2026-12-17), slice (p):
-- the database part.
--
-- The office presses "Suggest techs". The AI service reads ai_suggest_context(10) AS THE PERSON:
-- each open job and, for each of the next 10 work days, the people scheduling already allows
-- (scheduling_who_can_do) and everyone's booked times. The model picks; the service keeps only
-- picks from that list and saves them with ai_save_suggestions (our side only), which checks
-- everything it can again and drops the rest. Nothing is scheduled until a person approves:
-- ai_approve_suggestion / ai_approve_all re-check each one and call scheduling_assign as that
-- person, which re-runs every scheduling rule (certifications, past days, the C2 person check).
--
-- Work day (SPEC question 4, Derek 2026-12-17): 8:00 am to 5:00 pm, Monday to Friday, in the
-- business's own time zone. "The next 10 work days" start the day after the shop's today.
--
-- Reads of other modules' tables, inside these functions only and always filtered on the
-- business already worked out, as scheduling's and inventory's functions do: jobs' `jobs` and
-- `job_types` (status, type, usual minutes), scheduling's `assignments` (who is booked when),
-- foundation's `users`. As the person (ai_suggest_context): the views jobs_job_v1,
-- jobs_job_type_v1, customers_customer_v1, customers_site_v1, scheduling_assignment_v1 and
-- scheduling_who_can_do. Listed in docs/DEPENDENCIES.md.

-- ---------------------------------------------------------------------------------------------
-- 1. agent_log takes a second kind: one press of "Suggest techs"
-- ---------------------------------------------------------------------------------------------

alter table public.agent_log drop constraint agent_log_kind;
alter table public.agent_log add constraint agent_log_kind check (kind in ('question', 'suggest'));
alter table public.agent_log drop constraint agent_log_status;
alter table public.agent_log add constraint agent_log_status
  check (status in ('answered', 'refused', 'over_allowance', 'no_answer', 'error', 'suggested'));
alter table public.agent_log add constraint agent_log_status_kind
  check (status <> 'suggested' or kind = 'suggest');

-- ---------------------------------------------------------------------------------------------
-- 2. ai_suggestions: one proposed assignment
-- ---------------------------------------------------------------------------------------------

create table public.ai_suggestions (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients (id),
  agent_log_id     uuid not null references public.agent_log (id),
  kind             text not null default 'assign_tech',
  job_id           uuid not null references public.jobs (id),
  user_id          uuid not null references public.users (id),
  work_on          date not null,
  start_time       time not null,
  expected_minutes integer not null,
  reason           text not null,
  status           text not null default 'proposed',
  decided_by       uuid references public.users (id),
  decided_at       timestamptz,
  created_at       timestamptz not null default now(),
  constraint ai_suggestions_kind check (kind in ('assign_tech')),
  constraint ai_suggestions_status check (status in ('proposed', 'approved', 'skipped', 'stale')),
  constraint ai_suggestions_reason check (char_length(reason) between 1 and 200),
  constraint ai_suggestions_minutes check (expected_minutes >= 0),
  constraint ai_suggestions_decided check ((status = 'proposed') = (decided_at is null))
);
create index ai_suggestions_log_idx on public.ai_suggestions (agent_log_id);
create index ai_suggestions_client_idx on public.ai_suggestions (client_id, status);
create index ai_suggestions_job_idx on public.ai_suggestions (job_id);
create index ai_suggestions_user_idx on public.ai_suggestions (user_id);
create index ai_suggestions_decided_by_idx on public.ai_suggestions (decided_by);

select public.foundation_protect_table('public.ai_suggestions');

-- Office and admin only (techs see no suggestions), on top of the wall.
create policy ai_suggestions_office on public.ai_suggestions
  as restrictive
  for select
  using ((select public.foundation_caller_is_office()));

-- Table rights stay as Supabase gives them (like agent_log): the row rules keep each business
-- apart, and the trigger below refuses every direct write by an app user and every delete.

-- Nobody deletes; app users never write directly; our side adds proposals; a decision is made
-- once (proposed -> approved, skipped or stale) and only the decision columns change.
create function public.ai_suggestions_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Decisions come only from ai_approve_suggestion / ai_skip_suggestion / ai_approve_all, which
  -- run as the owner (postgres) after checking the person; our side's API role only adds.
  if tg_op = 'DELETE' or current_user in ('anon', 'authenticated')
     or (tg_op = 'UPDATE' and current_user <> 'postgres') then
    raise exception 'Use Suggest techs to change suggestions.' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    if new.status <> 'proposed' or new.decided_by is not null or new.decided_at is not null then
      raise exception 'ai_suggestions: a new suggestion is proposed.' using errcode = '23514';
    end if;
    if not exists (select 1 from public.agent_log l
                   where l.id = new.agent_log_id and l.client_id = new.client_id and l.kind = 'suggest') then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.jobs j where j.id = new.job_id and j.client_id = new.client_id)
       or not exists (select 1 from public.users u where u.id = new.user_id and u.client_id = new.client_id) then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    return new;
  end if;
  -- UPDATE
  if old.status <> 'proposed' then
    raise exception 'This suggestion was already decided.' using errcode = '23514';
  end if;
  if (new.id, new.client_id, new.agent_log_id, new.kind, new.job_id, new.user_id, new.work_on,
      new.start_time, new.expected_minutes, new.reason, new.created_at)
     is distinct from
     (old.id, old.client_id, old.agent_log_id, old.kind, old.job_id, old.user_id, old.work_on,
      old.start_time, old.expected_minutes, old.reason, old.created_at) then
    raise exception 'ai_suggestions: only the decision changes.' using errcode = '23514';
  end if;
  if new.decided_by is null
     or not exists (select 1 from public.users u where u.id = new.decided_by and u.client_id = new.client_id) then
    raise exception 'ai_suggestions: a decision names the person.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.ai_suggestions_rules() from public, anon, authenticated, service_role;

create trigger ai_rules before insert or update or delete on public.ai_suggestions
  for each row execute function public.ai_suggestions_rules();
revoke truncate on public.ai_suggestions from service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Small private helpers
-- ---------------------------------------------------------------------------------------------

-- The work day (SPEC question 4) until scheduling has working hours.
create function public.ai_work_day_start() returns time language sql immutable set search_path = ''
as $$ select time '08:00' $$;
create function public.ai_work_day_end() returns time language sql immutable set search_path = ''
as $$ select time '17:00' $$;
grant execute on function public.ai_work_day_start(), public.ai_work_day_end() to authenticated, service_role;
revoke execute on function public.ai_work_day_start(), public.ai_work_day_end() from public, anon;

-- Minutes since midnight (no wrapping past midnight, unlike time + interval).
create function public.ai_minute_of(t time)
returns integer
language sql
immutable
set search_path = ''
as $$ select (extract(epoch from ai_minute_of.t) / 60)::integer $$;
revoke execute on function public.ai_minute_of(time) from public, anon;
grant execute on function public.ai_minute_of(time) to authenticated, service_role;
-- The next `n` work days (Monday to Friday) after the business's today.
create function public.ai_work_days(client_id uuid, n integer)
returns setof date
language sql
stable
set search_path = ''
as $$
  select d::date
  from generate_series(public.foundation_client_today(ai_work_days.client_id) + 1,
                       public.foundation_client_today(ai_work_days.client_id) + 1 + (ai_work_days.n * 2 + 7),
                       interval '1 day') d
  where extract(isodow from d) between 1 and 5
  order by d
  limit greatest(ai_work_days.n, 0)
$$;
revoke execute on function public.ai_work_days(uuid, integer) from public, anon;
grant execute on function public.ai_work_days(uuid, integer) to service_role;
-- Called inside ai_suggest_context, as the person (foundation_client_today refuses another business).
grant execute on function public.ai_work_days(uuid, integer) to authenticated;

-- The cost of one model call, rounded up to the next cent (as ai_log_question). No model: 0.
create function public.ai_cost_cents(model text, input_tokens integer, output_tokens integer)
returns integer
language plpgsql
stable
set search_path = ''
as $$
declare
  p public.ai_model_prices;
begin
  if ai_cost_cents.model is null then
    if coalesce(ai_cost_cents.input_tokens, 0) <> 0 or coalesce(ai_cost_cents.output_tokens, 0) <> 0 then
      raise exception 'ai_save_suggestions: tokens need a model.' using errcode = '22023';
    end if;
    return 0;
  end if;
  select * into p from public.ai_model_prices x where x.model = ai_cost_cents.model;
  if not found then
    raise exception 'ai_save_suggestions: there is no price for model %.', ai_cost_cents.model using errcode = '22023';
  end if;
  return ceil((coalesce(ai_cost_cents.input_tokens, 0)::numeric * p.input_cents_per_million
               + coalesce(ai_cost_cents.output_tokens, 0)::numeric * p.output_cents_per_million) / 1000000)::integer;
end
$$;
revoke execute on function public.ai_cost_cents(text, integer, integer) from public, anon, authenticated;
-- ai_save_suggestions runs as our side's API role (service_role) and calls the helpers below.
grant execute on function public.ai_cost_cents(text, integer, integer) to service_role;

-- How long a booked, timed assignment takes, for overlaps: its expected minutes; not given, the
-- job type's usual minutes; neither, the rest of the work day (never a guess that lets a
-- clash through).
create function public.ai_booked_minutes(start_time time, expected_minutes integer, usual_minutes integer)
returns integer
language sql
immutable
set search_path = ''
as $$
  select coalesce(ai_booked_minutes.expected_minutes, ai_booked_minutes.usual_minutes,
                  greatest(public.ai_minute_of(public.ai_work_day_end()) - public.ai_minute_of(ai_booked_minutes.start_time), 0))
$$;
revoke execute on function public.ai_booked_minutes(time, integer, integer) from public, anon, authenticated;
grant execute on function public.ai_booked_minutes(time, integer, integer) to service_role;


-- Why one pick can't be scheduled now, or null when it still can. Used when saving (the pick is
-- dropped) and when approving (it is marked stale). Checks: the job is this business's, open and
-- not on the schedule; the person is an active member; the day is today or later and a work day;
-- the time fits inside the work day; no overlap with the person's other timed jobs (not done or
-- cancelled). Certifications are checked by the service (from scheduling_who_can_do, as the
-- person) and again by scheduling_assign on approval.
create function public.ai_pick_problem(
  client_id uuid, job_id uuid, user_id uuid, work_on date, start_time time, minutes integer)
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  me     uuid := ai_pick_problem.client_id;
  j      public.jobs;
  starts integer;
  ends   integer;
begin
  select * into j from public.jobs x where x.id = ai_pick_problem.job_id and x.client_id = me;
  if not found then
    return 'not a job of this business';
  end if;
  if j.status <> 'open'
     or exists (select 1 from public.assignments a where a.job_id = j.id and a.client_id = me) then
    return 'the job is no longer open';
  end if;
  if not exists (select 1 from public.users u
                 where u.id = ai_pick_problem.user_id and u.client_id = me and u.status = 'active') then
    return 'not an active person of this business';
  end if;
  if ai_pick_problem.work_on is null or ai_pick_problem.work_on < public.foundation_client_today(me)
     or extract(isodow from ai_pick_problem.work_on) > 5 then
    return 'not a work day';
  end if;
  if ai_pick_problem.start_time is null or ai_pick_problem.minutes is null or ai_pick_problem.minutes < 0 then
    return 'no time';
  end if;
  starts := public.ai_minute_of(ai_pick_problem.start_time);
  ends := starts + ai_pick_problem.minutes;
  if starts < public.ai_minute_of(public.ai_work_day_start())
     or ends > public.ai_minute_of(public.ai_work_day_end()) then
    return 'outside the work day';
  end if;
  if exists (
    select 1
    from public.assignments a
    join public.jobs bj on bj.id = a.job_id and bj.client_id = me
    left join public.job_types t on t.id = bj.job_type_id and t.client_id = me
    where a.client_id = me and a.user_id = ai_pick_problem.user_id and a.work_on = ai_pick_problem.work_on
      and a.start_time is not null and bj.status not in ('done', 'cancelled')
      and public.ai_minute_of(a.start_time) < ends
      and public.ai_minute_of(a.start_time)
          + public.ai_booked_minutes(a.start_time, a.expected_minutes, t.usual_labour_minutes) > starts
  ) then
    return 'overlaps a booked job';
  end if;
  return null;
end
$$;
revoke execute on function public.ai_pick_problem(uuid, uuid, uuid, date, time, integer)
  from public, anon, authenticated;
grant execute on function public.ai_pick_problem(uuid, uuid, uuid, date, time, integer) to service_role;

-- The ai checks are used by the person-facing invoker function below.
grant execute on function public.ai_require_person() to authenticated;

-- An app user who may change the schedule: a person (not an agent's token), office or admin.
-- Same words as scheduling.
create function public.ai_require_scheduler()
returns public.users
language plpgsql
stable
set search_path = ''
as $$
declare
  who public.users := public.ai_require_person();
begin
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  if not public.foundation_caller_is_office() then
    raise exception 'Only an admin or office staff can change the schedule.' using errcode = '42501';
  end if;
  return who;
end
$$;
revoke execute on function public.ai_require_scheduler() from public, anon, service_role;
grant execute on function public.ai_require_scheduler() to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. What the AI is shown: as the person (security invoker, the views' own row rules)
-- ---------------------------------------------------------------------------------------------

-- Office/admin, a person, AI on. For each open job of the business (not on the schedule): its
-- facts and, for each of the next `days` work days, the people scheduling allows; and everyone's
-- booked jobs on those days. Customer names and places are data, never instructions.
create function public.ai_suggest_context(days integer)
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
  who   public.users := public.ai_require_scheduler();
  list  date[];
  jobs  jsonb;
  booked jsonb;
begin
  if days is null or days < 1 or days > 10 then
    raise exception 'ai_suggest_context: days is 1 to 10.' using errcode = '22023';
  end if;
  select array_agg(d order by d) into list from public.ai_work_days(who.client_id, days) d;

  select coalesce(jsonb_agg(jsonb_build_object(
           'job_id', j.id,
           'number', j.number,
           'job_type', j.job_type_name,
           'customer', c.name,
           'place', nullif(concat_ws(', ', s.name, s.city), ''),
           'due_on', j.due_on,
           'expected_minutes', t.usual_labour_minutes,
           'days', (select coalesce(jsonb_agg(jsonb_build_object(
                       'day', d,
                       'people', (select coalesce(jsonb_agg(jsonb_build_object('user_id', w.user_id, 'name', w.person_name)
                                                            order by w.person_name), '[]'::jsonb)
                                  from public.scheduling_who_can_do(j.id, d) w))
                     order by d), '[]'::jsonb)
                    from unnest(list) d)
         ) order by j.due_on nulls last, j.number), '[]'::jsonb)
    into jobs
  from public.jobs_job_v1 j
  left join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.customers_customer_v1 c on c.id = j.customer_id
  left join public.customers_site_v1 s on s.id = j.site_id
  where j.status = 'open'
    and not exists (select 1 from public.scheduling_assignment_v1 a where a.job_id = j.id);

  select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', a.user_id, 'name', a.person_name, 'day', a.work_on,
           'start_time', to_char(a.start_time, 'HH24:MI'),
           'minutes', case when a.start_time is null then null
                           else public.ai_booked_minutes(a.start_time, a.expected_minutes, a.usual_labour_minutes) end)
         order by a.work_on, a.person_name, a.start_time), '[]'::jsonb)
    into booked
  from public.scheduling_assignment_v1 a
  where a.work_on = any (list) and a.job_status not in ('done', 'cancelled');

  return jsonb_build_object(
    'work_day', jsonb_build_object('starts', to_char(public.ai_work_day_start(), 'HH24:MI'),
                                   'ends', to_char(public.ai_work_day_end(), 'HH24:MI'),
                                   'days', 'Monday to Friday'),
    'days', to_jsonb(coalesce(list, '{}'::date[])),
    'jobs', jobs,
    'booked', booked);
end
$$;
revoke execute on function public.ai_suggest_context(integer) from public, anon, service_role;
grant execute on function public.ai_suggest_context(integer) to authenticated;
-- ai_booked_minutes is called inside it, as the person.
grant execute on function public.ai_booked_minutes(time, integer, integer) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. Saving a press: our side only
-- ---------------------------------------------------------------------------------------------

-- One press of "Suggest techs": one agent_log row (kind 'suggest', the cost, how many were saved
-- and why the others were dropped) and the kept picks. `picks`: a JSON array of {job_id,
-- user_id, work_on, start_time, reason}. Each is checked again here (ai_pick_problem; the job
-- type's usual minutes as the expected time; one of the next 10 work days; a reason; no clash
-- with an earlier pick of the same press) and dropped if it fails. `status`: 'suggested', or
-- 'over_allowance' / 'no_answer' / 'error' (then no picks). Returns the log row's id and counts.
create function public.ai_save_suggestions(
  client_id uuid, user_id uuid, status text, model text, input_tokens integer, output_tokens integer,
  picks jsonb)
returns table (agent_log_id uuid, saved integer, dropped integer)
language plpgsql
set search_path = ''
as $$
declare
  me       uuid := ai_save_suggestions.client_id;
  log_id   uuid;
  p        jsonb;
  k        jsonb;
  v_job    uuid;
  v_user   uuid;
  v_day    date;
  v_start  time;
  v_why    text;
  v_mins   integer;
  problem  text;
  kept     jsonb := '[]';
  n_drop   integer := 0;
  reasons  text[] := '{}';
  allowed  date[];
begin
  if not public.foundation_is_our_side() then
    raise exception 'Use Suggest techs to change suggestions.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.users u
                 where u.id = ai_save_suggestions.user_id and u.client_id = me) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if ai_save_suggestions.status is null
     or ai_save_suggestions.status not in ('suggested', 'over_allowance', 'no_answer', 'error') then
    raise exception 'ai_save_suggestions: unknown status.' using errcode = '22023';
  end if;
  if ai_save_suggestions.picks is not null and jsonb_typeof(ai_save_suggestions.picks) <> 'array' then
    raise exception 'ai_save_suggestions: picks is a list.' using errcode = '22023';
  end if;
  if ai_save_suggestions.status <> 'suggested'
     and jsonb_array_length(coalesce(ai_save_suggestions.picks, '[]')) > 0 then
    raise exception 'ai_save_suggestions: only a suggested press has picks.' using errcode = '22023';
  end if;

  select array_agg(d) into allowed from public.ai_work_days(me, 10) d;

  for p in select x from jsonb_array_elements(coalesce(ai_save_suggestions.picks, '[]')) x loop
    problem := null;
    v_job := null; v_user := null; v_day := null; v_start := null; v_mins := null;
    begin
      if jsonb_typeof(p) <> 'object' then
        problem := 'not a pick';
      elsif coalesce(p ->> 'start_time', '') !~ '^\d{1,2}:\d{2}(:\d{2})?$' then
        problem := 'not a real time';
      else
        v_job := (p ->> 'job_id')::uuid;
        v_user := (p ->> 'user_id')::uuid;
        v_day := (p ->> 'work_on')::date;
        v_start := (p ->> 'start_time')::time;
      end if;
    exception when others then
      problem := 'not a real job, person, day or time';
    end;
    if problem is null then
      v_why := btrim(regexp_replace(coalesce(p ->> 'reason', ''), '\s+', ' ', 'g'));
      if v_why = '' then
        problem := 'no reason';
      end if;
    end if;
    if problem is null and not (v_day = any (coalesce(allowed, '{}'))) then
      problem := 'not one of the next 10 work days';
    end if;
    if problem is null then
      select t.usual_labour_minutes into v_mins
      from public.jobs j left join public.job_types t on t.id = j.job_type_id and t.client_id = me
      where j.id = v_job and j.client_id = me;
      problem := public.ai_pick_problem(me, v_job, v_user, v_day, v_start, v_mins);
    end if;
    if problem is null then
      for k in select y from jsonb_array_elements(kept) y loop
        if (k ->> 'job_id')::uuid = v_job then
          problem := 'the same job twice';
        elsif (k ->> 'user_id')::uuid = v_user and (k ->> 'work_on')::date = v_day
              and public.ai_minute_of((k ->> 'start_time')::time) < public.ai_minute_of(v_start) + v_mins
              and public.ai_minute_of((k ->> 'start_time')::time) + (k ->> 'minutes')::integer
                  > public.ai_minute_of(v_start) then
          problem := 'clashes with another suggestion';
        end if;
        exit when problem is not null;
      end loop;
    end if;
    if problem is null then
      kept := kept || jsonb_build_array(jsonb_build_object(
        'job_id', v_job, 'user_id', v_user, 'work_on', v_day, 'start_time', v_start,
        'minutes', v_mins, 'reason', left(v_why, 200)));
    else
      n_drop := n_drop + 1;
      if not (problem = any (reasons)) then
        reasons := reasons || problem;
      end if;
    end if;
  end loop;

  insert into public.agent_log (client_id, user_id, kind, question, status, row_count, reason, model,
                                input_tokens, output_tokens, cost_cents)
  values (me, ai_save_suggestions.user_id, 'suggest', 'Suggest techs', ai_save_suggestions.status,
          jsonb_array_length(kept),
          case when n_drop = 0 then null else 'dropped ' || n_drop || ': ' || array_to_string(reasons, '; ') end,
          ai_save_suggestions.model, coalesce(ai_save_suggestions.input_tokens, 0),
          coalesce(ai_save_suggestions.output_tokens, 0),
          public.ai_cost_cents(ai_save_suggestions.model, ai_save_suggestions.input_tokens,
                               ai_save_suggestions.output_tokens))
  returning id into log_id;

  insert into public.ai_suggestions (client_id, agent_log_id, job_id, user_id, work_on, start_time,
                                     expected_minutes, reason)
  select me, log_id, (kk.v ->> 'job_id')::uuid, (kk.v ->> 'user_id')::uuid, (kk.v ->> 'work_on')::date,
         (kk.v ->> 'start_time')::time, (kk.v ->> 'minutes')::integer, kk.v ->> 'reason'
  from jsonb_array_elements(kept) kk(v);

  agent_log_id := log_id;
  saved := jsonb_array_length(kept);
  dropped := n_drop;
  return next;
end
$$;
revoke execute on function public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb)
  from public, anon, authenticated;
grant execute on function public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb)
  to service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Deciding: a person, office or admin
-- ---------------------------------------------------------------------------------------------

-- One suggestion, already found in the caller's business and still proposed: re-check it, then
-- schedule it through scheduling_assign (as the caller: every scheduling rule runs again) or mark
-- it stale. Private: called by the two functions below.
create function public.ai_decide_one(s public.ai_suggestions, who public.users)
returns text
language plpgsql
set search_path = ''
as $$
declare
  problem text := public.ai_pick_problem(s.client_id, s.job_id, s.user_id, s.work_on, s.start_time,
                                         s.expected_minutes);
begin
  if problem is null then
    begin
      perform public.scheduling_assign(s.job_id, s.user_id, s.work_on, s.start_time, s.expected_minutes);
    exception when sqlstate '42501' or sqlstate '23514' or sqlstate '22023' or sqlstate '22004'
                or sqlstate 'P0001' or sqlstate '23505' then
      problem := 'scheduling refused: ' || sqlerrm;
    end;
  end if;
  update public.ai_suggestions x
  set status = case when problem is null then 'approved' else 'stale' end,
      decided_by = who.id,
      decided_at = now()
  where x.id = s.id;
  return case when problem is null then 'approved' else 'stale' end;
end
$$;
revoke execute on function public.ai_decide_one(public.ai_suggestions, public.users)
  from public, anon, authenticated, service_role;

-- Approve one: scheduled, or marked stale with the SPEC's words.
create function public.ai_approve_suggestion(id uuid)
returns table (status text, message text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  who public.users := public.ai_require_scheduler();
  s   public.ai_suggestions;
begin
  select * into s from public.ai_suggestions x
  where x.id = ai_approve_suggestion.id and x.client_id = who.client_id
  for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if s.status <> 'proposed' then
    raise exception 'This suggestion was already decided.' using errcode = '23514';
  end if;
  status := public.ai_decide_one(s, who);
  message := case when status = 'stale'
                  then 'This suggestion is out of date. Press Suggest techs again.' end;
  return next;
end
$$;
revoke execute on function public.ai_approve_suggestion(uuid) from public, anon, service_role;
grant execute on function public.ai_approve_suggestion(uuid) to authenticated;

-- Skip one.
create function public.ai_skip_suggestion(id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  who public.users := public.ai_require_scheduler();
  s   public.ai_suggestions;
begin
  select * into s from public.ai_suggestions x
  where x.id = ai_skip_suggestion.id and x.client_id = who.client_id
  for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if s.status <> 'proposed' then
    raise exception 'This suggestion was already decided.' using errcode = '23514';
  end if;
  update public.ai_suggestions x set status = 'skipped', decided_by = who.id, decided_at = now()
  where x.id = s.id;
end
$$;
revoke execute on function public.ai_skip_suggestion(uuid) from public, anon, service_role;
grant execute on function public.ai_skip_suggestion(uuid) to authenticated;

-- Approve every still-proposed suggestion of one press, one at a time, each re-checked on its
-- own (in day and time order); one that no longer passes is marked stale and the rest go on.
create function public.ai_approve_all(agent_log_id uuid)
returns table (scheduled integer, stale integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  who public.users := public.ai_require_scheduler();
  s   public.ai_suggestions;
  n_ok integer := 0;
  n_stale integer := 0;
begin
  if not exists (select 1 from public.agent_log l
                 where l.id = ai_approve_all.agent_log_id and l.client_id = who.client_id and l.kind = 'suggest') then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  for s in
    select * from public.ai_suggestions x
    where x.agent_log_id = ai_approve_all.agent_log_id and x.client_id = who.client_id and x.status = 'proposed'
    order by x.work_on, x.start_time, x.created_at, x.id
    for update
  loop
    if public.ai_decide_one(s, who) = 'approved' then
      n_ok := n_ok + 1;
    else
      n_stale := n_stale + 1;
    end if;
  end loop;
  scheduled := n_ok;
  stale := n_stale;
  return next;
end
$$;
revoke execute on function public.ai_approve_all(uuid) from public, anon, service_role;
grant execute on function public.ai_approve_all(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 7. Reading suggestions: office and admin (security invoker: the row rules apply)
-- ---------------------------------------------------------------------------------------------

create view public.ai_suggestion_v1 with (security_invoker = true) as
  select s.id, s.agent_log_id, s.job_id, j.number as job_number, j.job_type_name,
         s.user_id, p.full_name as person_name, s.work_on, s.start_time, s.expected_minutes,
         s.reason, s.status, s.decided_by, d.full_name as decided_by_name, s.decided_at, s.created_at
  from public.ai_suggestions s
  left join public.jobs_job_v1 j on j.id = s.job_id
  left join public.foundation_user_v1 p on p.id = s.user_id
  left join public.foundation_user_v1 d on d.id = s.decided_by;

revoke all on public.ai_suggestion_v1 from public, anon, authenticated, service_role;
grant select on public.ai_suggestion_v1 to authenticated, service_role;

-- Usage per person: "questions" counts questions only; the cost is every AI call (presses too).
create or replace function public.ai_usage_by_person()
returns table (user_id uuid, full_name text, questions integer, cost_cents integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  who public.users := public.ai_require_person();
  u   record;
begin
  if not public.foundation_caller_is_admin() then
    return;
  end if;
  select * into u from public.ai_usage_facts(who.client_id);
  return query
    select l.user_id, p.full_name, (count(*) filter (where l.kind = 'question'))::integer,
           sum(l.cost_cents)::integer
    from public.agent_log l
    join public.users p on p.id = l.user_id
    where l.client_id = who.client_id and l.month = u.month
    group by l.user_id, p.full_name
    order by 4 desc, 2, 1;
end
$$;

update public.module_versions set version = '0.3.0', updated_at = now() where module = 'ai';
