-- jobs, Phase 5 slice 5.2: check-in follows the same rule, certifications warn, never block
-- (overseer's mail 2026-12-20 "checkin": "a certification problem never stops a check-in or sends
-- it to review on its own; if it is found, keep it as a warning with the check-in").
--
-- Before: a certification problem on the done day was a needs-review reason ("Tom Kowalczyk's
-- Lockout/tagout expired on Dec 19, 2026. This job can't be marked done for that day.").
-- Now: it's a warning, not a problem. It's kept on the check-in (new column
-- job_checkins.warnings, text[], '{}' when none; app users can't write job_checkins at all,
-- trigger jobs_rules), and when the check-in is applied the job keeps it too (jobs.done_warnings,
-- as Mark done does). The answer to the tablet gets "warnings" only when there is one, so the
-- answer for a check-in with none is unchanged.
-- Still needs review, as before: recalled, already checked in, the done day outside the time out,
-- nobody assigned, a turned-off person, over 24 hours, a part that isn't this business's.
-- Replaces jobs_check_in whole (latest: 20261212201500_jobs_day_limit.sql); everything else in it
-- is as it was.

alter table public.job_checkins add column warnings text[] not null default '{}';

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
  warnings  text[] := '{}';
  warning   text;
  inactive  boolean;
  unplaced  boolean;
  who_name  text;
  outcome   text;
  answer    jsonb;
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
    answer := jsonb_build_object('checkin_id', prior.id, 'outcome', prior.outcome, 'problems', to_jsonb(prior.problems));
    if cardinality(prior.warnings) > 0 then
      answer := answer || jsonb_build_object('warnings', to_jsonb(prior.warnings));
    end if;
    return answer;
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
  select coalesce(bool_or(p.problem = 'not_active'), false),
         coalesce(bool_or(p.problem = 'not_assigned'), false),
         max(p.person_name)
    into inactive, unplaced, who_name
  from public.scheduling_check_assignment(co.job_id, done_day) p;
  who_name := coalesce(who_name, (select u.full_name from public.foundation_user_v1 u where u.id = co.user_id));
  if unplaced then
    problems := problems || 'Schedule this job before marking it done.'::text;
  end if;
  if inactive then
    problems := problems || format('%s isn''t an active member of this business. This job can''t be marked done for that day.', who_name);
  end if;
  -- Slice 5.2: a certification problem on the done day is a warning, kept with the check-in.
  warning := public.jobs_cert_warning(co.job_id, done_day, who_name);
  if warning is not null then
    warnings := array[warning];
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
  end loop;
  outcome := case when cardinality(problems) = 0 then 'applied' else 'needs_review' end;

  -- Save everything. An item id already saved (a tablet retrying under a new check-in) is kept once.
  insert into public.job_checkins (id, client_id, checkout_id, outcome, problems, done_on, parts_used, warnings)
  values (cid, me, co.id, outcome, problems, done_day, parts, warnings);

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
    set status = 'done', done_on = done_day, labour_minutes = total, done_by = co.user_id, done_warnings = warnings
    where x.id = co.job_id;
    update public.job_checkouts c set state = 'checked_in', checked_in_at = now() where c.id = co.id;
  end if;

  answer := jsonb_build_object('checkin_id', cid, 'outcome', outcome, 'problems', to_jsonb(problems));
  if cardinality(warnings) > 0 then
    answer := answer || jsonb_build_object('warnings', to_jsonb(warnings));
  end if;
  return answer;
end
$$;
revoke execute on function public.jobs_check_in(jsonb) from public, anon, service_role;
grant execute on function public.jobs_check_in(jsonb) to authenticated;

-- module_versions
insert into public.module_versions (module, version) values ('jobs', '0.7.2')
  on conflict (module) do update set version = excluded.version, updated_at = now();
