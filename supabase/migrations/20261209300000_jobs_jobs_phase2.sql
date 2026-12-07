-- jobs, Phase 2, slice (i): field work in the database (modules/jobs/SPEC.md "Phase 2").
--
-- Adds (add-only):
--   jobs.status gains 'checked_out' (between scheduled and done)
--   tables job_checkouts, job_checkins, job_time_entries, job_notes, job_photos
--     (client data: foundation_protect_table, audited; app users never write them directly)
--   jobs_check_out(job_id, device_id) -> packet jsonb        the tablet
--   jobs_check_in(checkin jsonb) -> {checkin_id, outcome, problems}   the tablet's sync
--   jobs_review_field_work(checkin_id, note)                  the office (Job page)
--   jobs_mark_recalled(job_id, reason)                        scheduling's recall only
--   views jobs_checkout_v1, jobs_field_work_v1
--   storage bucket job-photos, folder <client_id>/<job_id>/<photo_id>.jpg, own business only
--   "out means frozen": jobs_open_or_scheduled and jobs_cancel replaced; a trigger on jobs
--
-- The seam with scheduling (agreed by mail, 2026-12-07-jobs-recall-seam-agreed.md):
--   jobs_checkout_v1 columns, in order: job_id, checkout_id, user_id, person_name, device_id,
--   work_on, checked_out_at (more only at the end). Out rows only, own business.
--   jobs_mark_recalled(job_id uuid, reason text) returns void.
-- This file's timestamp comes before scheduling's Phase 2 migration, whose view joins
-- jobs_checkout_v1. The calls into scheduling (scheduling_assignment_v1, scheduling_cert_sentence,
-- scheduling_check_assignment) are inside plpgsql bodies, looked up when they run.
--
-- "Today" and every day here is the shop's own date (finding #54): foundation_client_today(me),
-- and timestamps turned into dates in the business's time zone. Never current_date.
--
-- The functions are security definer, like Phase 1's: they check the caller themselves (who, own
-- business), then write as our side, which the field-work rules allow. The audit rows still name
-- the caller (auth.uid()).

-- ---------------------------------------------------------------------------------------------
-- 1. The new status
-- ---------------------------------------------------------------------------------------------

alter table public.jobs
  drop constraint jobs_status,
  add constraint jobs_status check (status in ('open', 'scheduled', 'checked_out', 'done', 'cancelled'));

-- ---------------------------------------------------------------------------------------------
-- 2. The tables
-- ---------------------------------------------------------------------------------------------

create table public.job_checkouts (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null references public.clients (id),
  job_id         uuid not null references public.jobs (id),
  user_id        uuid not null references public.users (id),
  device_id      text not null,
  work_on        date not null,
  packet         jsonb not null,
  state          text not null default 'out',
  checked_out_at timestamptz not null default now(),
  checked_in_at  timestamptz,
  recalled_at    timestamptz,
  recalled_by    uuid references public.users (id),
  recall_reason  text,
  constraint job_checkouts_state check (state in ('out', 'checked_in', 'recalled'))
);
-- At most one out check-out per job.
create unique index job_checkouts_one_out on public.job_checkouts (job_id) where state = 'out';
create index job_checkouts_client_idx on public.job_checkouts (client_id);
create index job_checkouts_user_idx on public.job_checkouts (user_id);

-- id is made on the tablet: the exactly-once key.
create table public.job_checkins (
  id          uuid primary key,
  client_id   uuid not null references public.clients (id),
  checkout_id uuid not null references public.job_checkouts (id),
  received_at timestamptz not null default now(),
  outcome     text not null,
  problems    text[] not null default '{}',
  done_on     date,
  reviewed_by uuid references public.users (id),
  reviewed_at timestamptz,
  review_note text,
  constraint job_checkins_outcome check (outcome in ('applied', 'needs_review'))
);
create index job_checkins_client_idx on public.job_checkins (client_id);
create index job_checkins_checkout_idx on public.job_checkins (checkout_id);

create table public.job_time_entries (
  id         uuid primary key,
  client_id  uuid not null references public.clients (id),
  job_id     uuid not null references public.jobs (id),
  checkin_id uuid not null references public.job_checkins (id),
  user_id    uuid not null references public.users (id),
  work_on    date not null,
  minutes    integer not null,
  constraint job_time_entries_minutes check (minutes > 0)
);

create table public.job_notes (
  id         uuid primary key,
  client_id  uuid not null references public.clients (id),
  job_id     uuid not null references public.jobs (id),
  checkin_id uuid not null references public.job_checkins (id),
  user_id    uuid not null references public.users (id),
  body       text not null,
  written_at timestamptz not null default now(),
  constraint job_notes_body check (btrim(body) <> '')
);

create table public.job_photos (
  id           uuid primary key,
  client_id    uuid not null references public.clients (id),
  job_id       uuid not null references public.jobs (id),
  checkin_id   uuid not null references public.job_checkins (id),
  user_id      uuid not null references public.users (id),
  storage_path text not null,
  taken_at     timestamptz,
  caption      text
);

create index job_time_entries_job_idx on public.job_time_entries (job_id);
create index job_time_entries_checkin_idx on public.job_time_entries (checkin_id);
create index job_time_entries_client_idx on public.job_time_entries (client_id);
create index job_notes_job_idx on public.job_notes (job_id);
create index job_notes_checkin_idx on public.job_notes (checkin_id);
create index job_notes_client_idx on public.job_notes (client_id);
create index job_photos_job_idx on public.job_photos (job_id);
create index job_photos_checkin_idx on public.job_photos (checkin_id);
create index job_photos_client_idx on public.job_photos (client_id);

select public.foundation_protect_table('public.job_checkouts');
select public.foundation_protect_table('public.job_checkins');
select public.foundation_protect_table('public.job_time_entries');
select public.foundation_protect_table('public.job_notes');
select public.foundation_protect_table('public.job_photos');

-- ---------------------------------------------------------------------------------------------
-- 3. Row rules: field work is written only by jobs' functions (our side)
-- ---------------------------------------------------------------------------------------------

-- App users read their own business's field work (the row rules) but never add, change or delete
-- it themselves: check-out, check-in, review and recall are the only ways in.
create function public.jobs_field_work_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Field work is saved only by taking a job out and checking it in.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_field_work_rules() from public, anon, authenticated, service_role;

do $$
declare
  t text;
begin
  foreach t in array array['job_checkouts', 'job_checkins', 'job_time_entries', 'job_notes', 'job_photos'] loop
    execute format('create trigger jobs_rules before insert or update or delete on public.%I '
                   'for each row execute function public.jobs_field_work_rules()', t);
    execute format('create trigger foundation_audit after insert or update or delete on public.%I '
                   'for each row execute function public.foundation_audit()', t);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 4. Out means frozen
-- ---------------------------------------------------------------------------------------------

-- "This job is out on Tom Kowalczyk's tablet. Recall it first." for a job that's out, else null.
-- Security invoker: the caller's own business only (our side: any).
create function public.jobs_out_message(job_id uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select format('This job is out on %s''s tablet. Recall it first.', coalesce(u.full_name, 'someone'))
  from public.job_checkouts c
  left join public.foundation_user_v1 u on u.id = c.user_id
  where c.job_id = jobs_out_message.job_id and c.state = 'out'
$$;
revoke execute on function public.jobs_out_message(uuid) from public, anon, service_role;
grant execute on function public.jobs_out_message(uuid) to authenticated;

-- An app user can't change a job while it's out (edit). jobs_rules (which fires first, by name)
-- still decides who may change jobs at all.
create function public.jobs_jobs_out_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and old.status = 'checked_out' then
    raise exception '%', coalesce(public.jobs_out_message(old.id), 'This job is out on a tablet. Recall it first.')
      using errcode = '23514';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_jobs_out_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules_out
  before update or delete on public.jobs
  for each row execute function public.jobs_jobs_out_rules();

-- Phase 1 (slice h) private helper, now also refusing a job that's out: mark scheduled (a move),
-- mark unscheduled and mark done all go through it.
create or replace function public.jobs_open_or_scheduled(job_id uuid)
returns public.jobs
language plpgsql
set search_path = ''
as $$
declare
  j public.jobs;
begin
  select * into j from public.jobs x
  where x.id = jobs_open_or_scheduled.job_id and x.client_id = public.foundation_current_client_id()
  for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if j.status = 'done' then
    raise exception 'This job is done and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'This job is cancelled and can''t be changed.' using errcode = '23514';
  end if;
  if j.status = 'checked_out' then
    raise exception '%', coalesce(public.jobs_out_message(j.id), 'This job is out on a tablet. Recall it first.')
      using errcode = '23514';
  end if;
  return j;
end
$$;
revoke execute on function public.jobs_open_or_scheduled(uuid) from public, anon, authenticated, service_role;

-- Phase 1's cancel, now also refusing a job that's out.
create or replace function public.jobs_cancel(job_id uuid, reason text)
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
  if j.status = 'checked_out' then
    raise exception '%', coalesce(public.jobs_out_message(j.id), 'This job is out on a tablet. Recall it first.')
      using errcode = '23514';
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

-- ---------------------------------------------------------------------------------------------
-- 5. Check-out
-- ---------------------------------------------------------------------------------------------

-- The tablet's "Take out". Refuses, in this order: another business's job; a job already out; a
-- job that isn't scheduled; anyone but the assigned, active person; a blank device id; a
-- certification problem on the assignment's day (scheduling's sentence). Then saves the
-- check-out, moves the job to checked_out and returns the packet (also kept on the check-out).
create function public.jobs_check_out(job_id uuid, device_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  me       uuid := public.foundation_current_client_id();
  j        public.jobs;
  a        record;
  dev      text := btrim(coalesce(jobs_check_out.device_id, ''));
  kinds    uuid[];
  sentence text;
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

  select u.full_name into out_who
  from public.job_checkouts c left join public.foundation_user_v1 u on u.id = c.user_id
  where c.job_id = j.id and c.state = 'out';
  if found then
    raise exception 'This job is already out on %''s tablet.', coalesce(out_who, 'someone') using errcode = '23514';
  end if;
  if j.status <> 'scheduled' then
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
  sentence := public.scheduling_cert_sentence(a.person_name, a.user_id, coalesce(kinds, '{}'), a.work_on);
  if sentence is not null then
    raise exception '%', sentence using errcode = '23514';
  end if;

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

  insert into public.job_checkouts (id, client_id, job_id, user_id, device_id, work_on, packet)
  values (new_id, me, j.id, a.user_id, dev, a.work_on, packet);
  update public.jobs x set status = 'checked_out' where x.id = j.id;
  return packet;
end
$$;
revoke execute on function public.jobs_check_out(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_check_out(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. Check-in
-- ---------------------------------------------------------------------------------------------

-- The tablet's sync, after its photos are uploaded. One transaction. The body:
--   { id, client_id, user_id, checkout_id, done_on,
--     time_entries: [{id, work_on, minutes}], notes: [{id, body, written_at}],
--     photos: [{id, taken_at, caption}] }            (the three lists are optional)
-- Returns { checkin_id, outcome: applied | needs_review, problems: [...] }.
--   The same id again: the first answer, nothing changed.
--   Refused (nothing saved, the work stays on the tablet): someone else's work (another business,
--   another person, a check-out that isn't theirs); a photo not in storage (P0002, the tablet
--   tries again); a body the app should never send (no id, no done day, an empty note, time of 0).
--   Otherwise saved. Applied (job done, done_on, minutes summed, done_by the tech; the check-out
--   checked_in) only when nothing is wrong; else needs_review with every reason, and neither the
--   job nor the check-out changes (the office reviews, and recalls if it's still out).
create function public.jobs_check_in(checkin jsonb)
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
  outcome := case when cardinality(problems) = 0 then 'applied' else 'needs_review' end;

  -- Save everything. An item id already saved (a tablet retrying under a new check-in) is kept once.
  insert into public.job_checkins (id, client_id, checkout_id, outcome, problems, done_on)
  values (cid, me, co.id, outcome, problems, done_day);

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

-- ---------------------------------------------------------------------------------------------
-- 7. The office's review, and recall
-- ---------------------------------------------------------------------------------------------

-- Marks a needs_review check-in reviewed, with an optional note. Never changes the job: the
-- office finishes it the normal way (recall, Schedule, Mark done), which run their own checks.
create function public.jobs_review_field_work(checkin_id uuid, note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  ci public.job_checkins;
begin
  if me is null or not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  select * into ci from public.job_checkins x where x.id = jobs_review_field_work.checkin_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if ci.outcome <> 'needs_review' then
    raise exception 'This check-in doesn''t need review.' using errcode = '23514';
  end if;
  if ci.reviewed_at is not null then
    raise exception 'This check-in is already reviewed.' using errcode = '23514';
  end if;
  update public.job_checkins x
  set reviewed_by = auth.uid(), reviewed_at = now(), review_note = nullif(btrim(jobs_review_field_work.note), '')
  where x.id = ci.id;
end
$$;
revoke execute on function public.jobs_review_field_work(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_review_field_work(uuid, text) to authenticated;

-- Called only by scheduling_recall: the out check-out becomes recalled (when, by whom, why) and
-- the job goes back to scheduled. The assignment is scheduling's and isn't touched here.
create function public.jobs_mark_recalled(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  j  public.jobs;
  co public.job_checkouts;
begin
  if me is null or not public.jobs_caller_can_change() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  select * into j from public.jobs x where x.id = jobs_mark_recalled.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select * into co from public.job_checkouts c where c.job_id = j.id and c.state = 'out' for update;
  if not found then
    raise exception 'This job isn''t out on a tablet.' using errcode = '23514';
  end if;
  update public.job_checkouts c
  set state = 'recalled', recalled_at = now(), recalled_by = auth.uid(),
      recall_reason = nullif(btrim(jobs_mark_recalled.reason), '')
  where c.id = co.id;
  if j.status = 'checked_out' then
    update public.jobs x set status = 'scheduled' where x.id = j.id;
  end if;
end
$$;
revoke execute on function public.jobs_mark_recalled(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_mark_recalled(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 8. The views (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- Who has which job out, since when, on which device. Out rows only; own business (row rules).
-- Column order agreed with scheduling; new columns only at the end.
create view public.jobs_checkout_v1 with (security_invoker = true) as
  select c.job_id, c.id as checkout_id, c.user_id, u.full_name as person_name, c.device_id, c.work_on,
         c.checked_out_at
  from public.job_checkouts c
  left join public.foundation_user_v1 u on u.id = c.user_id
  where c.state = 'out';

-- Per job, every item of field work: time, notes, photos. needs_review marks items from a
-- check-in that wasn't applied (they don't count on the job), with its reasons and whether the
-- office has reviewed it. kind: time | note | photo; at: written_at (note) or taken_at (photo).
create view public.jobs_field_work_v1 with (security_invoker = true) as
  select t.job_id, 'time'::text as kind, t.id as item_id, t.checkin_id, t.user_id,
         ci.outcome = 'needs_review' as needs_review, ci.problems, ci.reviewed_at is not null as reviewed,
         t.work_on, t.minutes, null::text as body, null::text as storage_path, null::text as caption,
         null::timestamptz as at
  from public.job_time_entries t join public.job_checkins ci on ci.id = t.checkin_id
  union all
  select n.job_id, 'note', n.id, n.checkin_id, n.user_id,
         ci.outcome = 'needs_review', ci.problems, ci.reviewed_at is not null,
         null, null, n.body, null, null, n.written_at
  from public.job_notes n join public.job_checkins ci on ci.id = n.checkin_id
  union all
  select p.job_id, 'photo', p.id, p.checkin_id, p.user_id,
         ci.outcome = 'needs_review', ci.problems, ci.reviewed_at is not null,
         null, null, null, p.storage_path, p.caption, p.taken_at
  from public.job_photos p join public.job_checkins ci on ci.id = p.checkin_id;

revoke all on public.jobs_checkout_v1, public.jobs_field_work_v1 from public, anon, authenticated, service_role;
grant select on public.jobs_checkout_v1, public.jobs_field_work_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 9. Photo storage
-- ---------------------------------------------------------------------------------------------

-- One private bucket. Path: <client_id>/<job_id>/<photo_id>.jpg. A signed-in person reads and
-- adds files only under their own business's folder; no one in the app changes or deletes one
-- (no update or delete rule).
insert into storage.buckets (id, name, public)
values ('job-photos', 'job-photos', false)
on conflict (id) do nothing;

create policy jobs_photos_read on storage.objects for select to authenticated
  using (bucket_id = 'job-photos'
         and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text);
create policy jobs_photos_add on storage.objects for insert to authenticated
  with check (bucket_id = 'job-photos'
              and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text);
