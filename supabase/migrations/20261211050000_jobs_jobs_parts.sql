-- jobs Phase 3 (slice k): parts on the tablet (modules/jobs/SPEC.md "Phase 3: parts on the tablet").
--   job_checkins.parts_used  the tablet's parts lines as sent, kept on the check-in (a refused line
--                            is never lost; agreed with the overseer 2026-12-09)
--   jobs_check_out           the packet gains parts = inventory_packet_parts(job_id), only when
--                            the inventory add-on is on
--   jobs_check_in            accepts parts_used [{id, item_id, qty}] and passes them to
--                            inventory_apply_checkin(checkin_id, job_id, lines, outcome) inside its
--                            one transaction
-- Seam agreed by mail with inventory (2026-12-09-jobs-parts-seam-proposal, inventory's "agreed").
-- Both functions are replaced whole; everything else in them is as in 20261209300000_jobs_phase2.

alter table public.job_checkins add column parts_used jsonb not null default '[]';
alter table public.job_checkins add constraint job_checkins_parts_used_array check (jsonb_typeof(parts_used) = 'array');

-- ---------------------------------------------------------------------------------------------
-- Check-out
-- ---------------------------------------------------------------------------------------------
create or replace function public.jobs_check_out(job_id uuid, device_id text)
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

  -- Phase 3: the job's parts, only when the inventory add-on is on (key absent when off). After
  -- every refusal above, so a refused take-out never reads stock.
  if public.foundation_module_is_on('inventory') then
    packet := packet || jsonb_build_object('parts', public.inventory_packet_parts(j.id));
  end if;

  insert into public.job_checkouts (id, client_id, job_id, user_id, device_id, work_on, packet)
  values (new_id, me, j.id, a.user_id, dev, a.work_on, packet);
  update public.jobs x set status = 'checked_out' where x.id = j.id;
  return packet;
end
$$;
revoke execute on function public.jobs_check_out(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_check_out(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Check-in
-- ---------------------------------------------------------------------------------------------

-- The body gains parts_used: [{id, item_id, qty}] (optional). See 20261209300000_jobs_phase2 for the rest.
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
  outcome := case when cardinality(problems) = 0 then 'applied' else 'needs_review' end;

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
