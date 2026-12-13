-- At most 24 hours per person per day (exploratory pass 2026-12-12, E3: Tom's tablet took 99 h in
-- one day, Make invoice then billed 101.75 h).
--
-- A person's day is the work that landed: time from applied check-ins (on its own work day), and
-- the time worked of jobs the office marked done for them (done day; only jobs with no applied
-- check-in time, so nothing counts twice). Needs-review time never reaches a job, so it doesn't
-- count.
--   jobs_mark_done: over 24 h with this job's time is refused, "<person> would have more than 24
--     hours on <day>."
--   jobs_check_in: each day of its time over 24 h adds that sentence as a problem: the check-in is
--     kept as needs review (work done offline is never thrown away) and the job is unchanged.
-- Both functions are the latest versions (20261207300200 and 20261211050000) with only that added.

-- Minutes that already landed for a person on a day, leaving out time entries with the given ids.
-- Private: called only inside jobs' security definer functions.
create function public.jobs_day_minutes(client uuid, person uuid, day date, skip uuid[])
returns integer
language sql
stable
set search_path = ''
as $$
  select (
    coalesce((select sum(t.minutes)
              from public.job_time_entries t
              join public.job_checkins ci on ci.id = t.checkin_id
              where t.client_id = client and t.user_id = person and t.work_on = day
                and ci.outcome = 'applied' and t.id <> all (coalesce(skip, '{}'))), 0)
    + coalesce((select sum(j.labour_minutes)
                from public.jobs j
                where j.client_id = client and j.done_by = person and j.done_on = day and j.status = 'done'
                  and not exists (select 1 from public.job_time_entries t
                                  join public.job_checkins ci on ci.id = t.checkin_id
                                  where t.job_id = j.id and ci.outcome = 'applied')), 0)
  )::integer
$$;
revoke execute on function public.jobs_day_minutes(uuid, uuid, date, uuid[]) from public, anon, authenticated, service_role;

-- "Tom Kowalczyk would have more than 24 hours on Dec 12, 2026."
create function public.jobs_day_words(person_name text, day date)
returns text
language sql
immutable
set search_path = ''
as $$
  select format('%s would have more than 24 hours on %s.', coalesce(person_name, 'This person'), to_char(day, 'Mon FMDD, YYYY'))
$$;
revoke execute on function public.jobs_day_words(text, date) from public, anon, authenticated, service_role;
create or replace function public.jobs_mark_done(job_id uuid, done_on date, labour_minutes integer, note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  j        public.jobs;
  who      uuid;
  who_name text;
  words    text[];
  inactive boolean;
begin
  if me is null then
    raise exception 'Only the person assigned, an admin or office staff can mark this job done.' using errcode = '42501';
  end if;
  j := public.jobs_open_or_scheduled(jobs_mark_done.job_id);
  select a.user_id, a.person_name into who, who_name from public.scheduling_assignment_v1 a where a.job_id = j.id;
  if not public.jobs_caller_can_change()
     and (who is null or who is distinct from auth.uid()
          or not exists (select 1 from public.users u
                         where u.id = auth.uid() and u.client_id = me and u.status = 'active')) then
    raise exception 'Only the person assigned, an admin or office staff can mark this job done.' using errcode = '42501';
  end if;
  if j.status <> 'scheduled' or who is null then
    raise exception 'Schedule this job before marking it done.' using errcode = '23514';
  end if;
  if jobs_mark_done.done_on is null then
    raise exception 'Choose the done date.' using errcode = '23514';
  end if;
  -- The business named: inside this security definer function current_user is postgres, which
  -- foundation_client_today() treats as our side and refuses (found by scheduling, 2026-12-06).
  if jobs_mark_done.done_on > public.foundation_client_today(me) then
    raise exception 'The done date can''t be in the future.' using errcode = '23514';
  end if;
  if jobs_mark_done.labour_minutes is null or jobs_mark_done.labour_minutes < 0 then
    raise exception 'Add the time worked.' using errcode = '23514';
  end if;
  -- At most 24 hours for the person on the done day, with the work that already landed (E3).
  if public.jobs_day_minutes(me, who, jobs_mark_done.done_on, '{}') + jobs_mark_done.labour_minutes > 1440 then
    raise exception '%', public.jobs_day_words(who_name, jobs_mark_done.done_on) using errcode = '23514';
  end if;

  select array_agg(public.jobs_problem_words(p.kind_name, p.problem, p.expires_on, p.valid_from) order by p.kind_name)
           filter (where p.problem not in ('not_active', 'not_assigned')),
         bool_or(p.problem = 'not_active')
    into words, inactive
  from public.scheduling_check_assignment(j.id, jobs_mark_done.done_on) p;
  if exists (select 1 from public.scheduling_check_assignment(j.id, jobs_mark_done.done_on) p
             where p.problem = 'not_assigned') then
    raise exception 'Schedule this job before marking it done.' using errcode = '23514';
  end if;
  if inactive then
    raise exception '% isn''t an active member of this business. This job can''t be marked done for that day.',
      who_name using errcode = '23514';
  end if;
  if words is not null then
    raise exception '%''s %. This job can''t be marked done for that day.', who_name,
      case when cardinality(words) = 1 then words[1]
           else array_to_string(words[1:cardinality(words) - 1], ', ') || ' and ' || words[cardinality(words)] end
      using errcode = '23514';
  end if;

  update public.jobs x
  set status = 'done', done_on = jobs_mark_done.done_on, labour_minutes = jobs_mark_done.labour_minutes,
      done_note = nullif(btrim(jobs_mark_done.note), ''), done_by = who
  where x.id = j.id;
end
$$;
revoke execute on function public.jobs_mark_done(uuid, date, integer, text) from public, anon, service_role;
grant execute on function public.jobs_mark_done(uuid, date, integer, text) to authenticated;

create or replace function public.jobs_check_in(checkin jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me        uuid := public.foundation_current_client_id();
  someone   constant text := 'This work belongs to someone else. It''s kept on this tablet; ask the office.';
  cid       uuid := nullif(checkin->>'id', '')::uuid;
  co        public.job_checkouts;
  prior     public.job_checkins;
  done_day  date := nullif(checkin->>'done_on', '')::date;
  zone      text;
  today     date;
  out_day   date;
  problems  text[] := '{}';
  words     text[];
  inactive  boolean;
  unplaced  boolean;
  who_name  text;
  outcome   text;
  times     jsonb := coalesce(checkin->'time_entries', '[]');
  notes     jsonb := coalesce(checkin->'notes', '[]');
  photos    jsonb := coalesce(checkin->'photos', '[]');
  parts     jsonb := coalesce(checkin->'parts_used', '[]');
  flagged   text[];
  item      jsonb;
  total     integer;
begin
  if me is null then
    raise exception '%', someone using errcode = '42501';
  end if;
  if cid is null then
    raise exception 'This check-in has no id. Update the app and try again.' using errcode = '22023';
  end if;

  -- This business, this person, the check-out they took. Locked: a resend arriving at the same
  -- moment waits here, then finds the first one below.
  select * into co from public.job_checkouts c
  where c.id = nullif(checkin->>'checkout_id', '')::uuid and c.client_id = me
  for update;
  if not found or co.user_id is distinct from auth.uid()
     or nullif(checkin->>'client_id', '')::uuid is distinct from me
     or nullif(checkin->>'user_id', '')::uuid is distinct from auth.uid() then
    raise exception '%', someone using errcode = '42501';
  end if;

  -- Exactly once.
  select * into prior from public.job_checkins x where x.id = cid;
  if found then
    if prior.checkout_id is distinct from co.id then
      raise exception '%', someone using errcode = '42501';
    end if;
    return jsonb_build_object('checkin_id', prior.id, 'outcome', prior.outcome, 'problems', to_jsonb(prior.problems));
  end if;

  -- What the app should never send.
  if done_day is null then
    raise exception 'Choose the done date.' using errcode = '23514';
  end if;
  if exists (select 1 from jsonb_array_elements(times) t
             where nullif(t->>'id', '') is null or coalesce((t->>'minutes')::integer, 0) <= 0) then
    raise exception 'Each time entry needs more than 0 minutes.' using errcode = '23514';
  end if;
  if exists (select 1 from jsonb_array_elements(notes) n
             where nullif(n->>'id', '') is null or btrim(coalesce(n->>'body', '')) = '') then
    raise exception 'A note can''t be empty.' using errcode = '23514';
  end if;

  -- Every photo is already in storage, in this business's folder for this job.
  for item in select * from jsonb_array_elements(photos) loop
    if nullif(item->>'id', '') is null
       or not exists (select 1 from storage.objects o
                      where o.bucket_id = 'job-photos'
                        and o.name = format('%s/%s/%s.jpg', me, co.job_id, (item->>'id')::uuid)) then
      raise exception 'A photo didn''t upload. It will try again.' using errcode = 'P0002';
    end if;
  end loop;

  -- The checks. Each failure is named; none throws the work away.
  select c.time_zone into zone from public.foundation_client_v1 c;
  today := public.foundation_client_today(me);
  if co.state = 'recalled' then
    problems := problems || format('This job was recalled on %s before this work arrived.',
                                   to_char((co.recalled_at at time zone zone)::date, 'Mon FMDD, YYYY'));
  elsif co.state = 'checked_in' then
    problems := problems || 'This job was already checked in before this work arrived.'::text;
  end if;
  out_day := (co.checked_out_at at time zone zone)::date;
  if done_day < out_day or done_day > today then
    problems := problems || format('The done day (%s) is outside the time this job was out.',
                                   to_char(done_day, 'Mon FMDD, YYYY'));
  end if;
  select array_agg(public.jobs_problem_words(p.kind_name, p.problem, p.expires_on, p.valid_from) order by p.kind_name)
           filter (where p.problem not in ('not_active', 'not_assigned')),
         coalesce(bool_or(p.problem = 'not_active'), false),
         coalesce(bool_or(p.problem = 'not_assigned'), false),
         max(p.person_name)
    into words, inactive, unplaced, who_name
  from public.scheduling_check_assignment(co.job_id, done_day) p;
  who_name := coalesce(who_name, (select u.full_name from public.foundation_user_v1 u where u.id = co.user_id));
  if unplaced then
    problems := problems || 'Schedule this job before marking it done.'::text;
  end if;
  if inactive then
    problems := problems || format('%s isn''t an active member of this business. This job can''t be marked done for that day.', who_name);
  end if;
  if words is not null then
    problems := problems || format('%s''s %s. This job can''t be marked done for that day.', who_name,
      case when cardinality(words) = 1 then words[1]
           else array_to_string(words[1:cardinality(words) - 1], ', ') || ' and ' || words[cardinality(words)] end);
  end if;
  -- At most 24 hours a day for the person (E3): each day this check-in has time on, with the work
  -- that already landed. Kept and named, never refused: it's work done offline. Entries already
  -- saved under these ids (a retry under a new check-in) count once.
  for item in
    select jsonb_build_object('day', d, 'minutes', sum(m)) from (
      select coalesce(nullif(t->>'work_on', '')::date, done_day) d, (t->>'minutes')::integer m
      from jsonb_array_elements(times) t) x
    group by d order by d
  loop
    if public.jobs_day_minutes(me, co.user_id, (item->>'day')::date,
         array(select (t->>'id')::uuid from jsonb_array_elements(times) t)) + (item->>'minutes')::integer > 1440 then
      problems := problems || public.jobs_day_words(who_name, (item->>'day')::date);
    end if;
  end loop;  outcome := case when cardinality(problems) = 0 then 'applied' else 'needs_review' end;

  -- Save everything. An item id already saved (a tablet retrying under a new check-in) is kept once.
  insert into public.job_checkins (id, client_id, checkout_id, outcome, problems, done_on, parts_used)
  values (cid, me, co.id, outcome, problems, done_day, parts);

  insert into public.job_time_entries (id, client_id, job_id, checkin_id, user_id, work_on, minutes)
  select (t->>'id')::uuid, me, co.job_id, cid, co.user_id,
         coalesce(nullif(t->>'work_on', '')::date, done_day), (t->>'minutes')::integer
  from jsonb_array_elements(times) t
  on conflict (id) do nothing;

  insert into public.job_notes (id, client_id, job_id, checkin_id, user_id, body, written_at)
  select (n->>'id')::uuid, me, co.job_id, cid, co.user_id, btrim(n->>'body'),
         coalesce(nullif(n->>'written_at', '')::timestamptz, now())
  from jsonb_array_elements(notes) n
  on conflict (id) do nothing;

  insert into public.job_photos (id, client_id, job_id, checkin_id, user_id, storage_path, taken_at, caption)
  select (p->>'id')::uuid, me, co.job_id, cid, co.user_id,
         format('%s/%s/%s.jpg', me, co.job_id, (p->>'id')::uuid),
         nullif(p->>'taken_at', '')::timestamptz, nullif(btrim(p->>'caption'), '')
  from jsonb_array_elements(photos) p
  on conflict (id) do nothing;

  -- Phase 3: parts used, through inventory, in this same transaction (after the check-in row:
  -- inventory's moves point at it). Called on every check-in when the add-on is on (an applied
  -- one with no lines still returns the job's unused parts to the shelf), and when it's off only
  -- if lines came (inventory then refuses them). A refused line (42501: another business's part,
  -- or inventory off) undoes only inventory's part of the work (the savepoint), and the check-in
  -- is kept as needs review, naming it; the lines stay in job_checkins.parts_used. Anything else
  -- inventory raises refuses the whole check-in: the work stays on the tablet.
  if public.foundation_module_is_on('inventory') or jsonb_array_length(parts) > 0 then
    begin
      perform public.inventory_apply_checkin(cid, co.job_id, parts, outcome);
    exception when insufficient_privilege then
      problems := problems || 'A part on this check-in isn''t in this business.'::text;
      outcome := 'needs_review';
      flagged := problems;
      update public.job_checkins x set outcome = 'needs_review', problems = flagged where x.id = cid;
    end;
  end if;

  if outcome = 'applied' then
    select coalesce(sum(t.minutes), 0) into total from public.job_time_entries t where t.checkin_id = cid;
    update public.jobs x
    set status = 'done', done_on = done_day, labour_minutes = total, done_by = co.user_id
    where x.id = co.job_id;
    update public.job_checkouts c set state = 'checked_in', checked_in_at = now() where c.id = co.id;
  end if;

  return jsonb_build_object('checkin_id', cid, 'outcome', outcome, 'problems', to_jsonb(problems));
end
$$;
revoke execute on function public.jobs_check_in(jsonb) from public, anon, service_role;
grant execute on function public.jobs_check_in(jsonb) to authenticated;
