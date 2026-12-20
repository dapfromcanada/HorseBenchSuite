-- jobs, Phase 5 slice 5.2: certifications warn, never block (Derek 2026-12-19, slice 5.2 approved
-- 2026-12-20; overseer's mail 2026-12-20 "cert-warn"). Scheduling found jobs_mark_scheduled,
-- jobs_check_out and jobs_mark_done still refusing when scheduling_check_assignment reports a
-- certification problem.
--
-- Still refused, as before: nobody assigned (not_assigned), a turned-off person (not_active), and
-- everything else that blocks today (who, the job's status, the done date, the time worked, the
-- 24-hour day, the device).
-- A certification problem (missing, expired, not yet valid, archived) is now allowed, and kept:
--   jobs_mark_done   saves it with the job: new column jobs.done_warnings (text[], empty = none),
--                    one sentence per person, e.g. "Tom Kowalczyk's Lockout/tagout expired on
--                    Dec 12, 2026." (today's refusal words without "This job can't be marked done
--                    for that day.")
--   jobs_check_out   puts it in the packet for the tablet: new key "warnings" (an array of those
--                    sentences, [] when none)
--   jobs_mark_scheduled  simply allows it (scheduling shows its own warnings).
-- jobs_check_in is unchanged (not named in the mail; asked).
-- Each function is replaced whole; everything else in it is as in its latest version.

-- ---------------------------------------------------------------------------------------------
-- 1. Where Mark done keeps its warning
-- ---------------------------------------------------------------------------------------------

alter table public.jobs add column done_warnings text[] not null default '{}';

-- App users never set it: only Mark done does (as our side, inside the security definer function).
create function public.jobs_done_warnings_rule()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated')
     and ((tg_op = 'INSERT' and new.done_warnings <> '{}')
          or (tg_op = 'UPDATE' and new.done_warnings is distinct from old.done_warnings)) then
    raise exception 'Use Mark done, Schedule or Cancel to change a job''s status.' using errcode = '42501';
  end if;
  return new;
end
$$;

create trigger jobs_rules_done_warnings
  before insert or update on public.jobs
  for each row execute function public.jobs_done_warnings_rule();

revoke execute on function public.jobs_done_warnings_rule() from public, anon, authenticated, service_role;

-- The warning sentence for a job's assigned person on a day, or null when there's no
-- certification problem: "Tom Kowalczyk's Hydraulics repair expired on Dec 5, 2026 and
-- Lockout/tagout expired on Dec 5, 2026." Not-assigned and turned-off are refusals, not warnings,
-- so they're left out here. Security invoker (scheduling's check runs as the caller).
create function public.jobs_cert_warning(job_id uuid, on_day date, person_name text)
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
  words text[];
begin
  select array_agg(public.jobs_problem_words(p.kind_name, p.problem, p.expires_on, p.valid_from) order by p.kind_name)
           filter (where p.problem not in ('not_active', 'not_assigned'))
    into words
  from public.scheduling_check_assignment(jobs_cert_warning.job_id, jobs_cert_warning.on_day) p;
  if words is null then
    return null;
  end if;
  return format('%s''s %s.', coalesce(jobs_cert_warning.person_name, 'The person assigned'),
                case when cardinality(words) = 1 then words[1]
                     else array_to_string(words[1:cardinality(words) - 1], ', ') || ' and ' || words[cardinality(words)] end);
end
$$;

revoke execute on function public.jobs_cert_warning(uuid, date, text) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Mark scheduled (latest: 20261219213100_jobs_permissions.sql)
-- ---------------------------------------------------------------------------------------------

create or replace function public.jobs_mark_scheduled(job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  j   public.jobs;
  day date;
begin
  if public.foundation_current_client_id() is null or not public.jobs_caller_can_book() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  j := public.jobs_open_or_scheduled(jobs_mark_scheduled.job_id);
  select a.work_on into day from public.scheduling_assignment_v1 a where a.job_id = j.id;
  -- Slice 5.2: only nobody assigned or a turned-off person blocks; certifications warn.
  if day is null or exists (select 1 from public.scheduling_check_assignment(j.id, day) p
                            where p.problem in ('not_assigned', 'not_active')) then
    raise exception 'This job has no valid assignment, so it can''t be scheduled.' using errcode = '23514';
  end if;
  if j.status = 'open' then
    update public.jobs x set status = 'scheduled' where x.id = j.id;
  end if;
end
$$;
revoke execute on function public.jobs_mark_scheduled(uuid) from public, anon, service_role;
grant execute on function public.jobs_mark_scheduled(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. Mark done (latest: 20261219213100_jobs_permissions.sql)
-- ---------------------------------------------------------------------------------------------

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
  inactive boolean;
  warning  text;
begin
  if me is null then
    raise exception 'Only the person assigned, an admin or office staff can mark this job done.' using errcode = '42501';
  end if;
  j := public.jobs_open_or_scheduled(jobs_mark_done.job_id);
  select a.user_id, a.person_name into who, who_name from public.scheduling_assignment_v1 a where a.job_id = j.id;
  if not public.jobs_caller_has_jobs()
     and (who is null or who is distinct from auth.uid()
          or not exists (select 1 from public.users u
                         where u.id = auth.uid() and u.client_id = me and u.status = 'active')) then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t mark other people''s jobs done. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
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

  if exists (select 1 from public.scheduling_check_assignment(j.id, jobs_mark_done.done_on) p
             where p.problem = 'not_assigned') then
    raise exception 'Schedule this job before marking it done.' using errcode = '23514';
  end if;
  select bool_or(p.problem = 'not_active') into inactive
  from public.scheduling_check_assignment(j.id, jobs_mark_done.done_on) p;
  if inactive then
    raise exception '% isn''t an active member of this business. This job can''t be marked done for that day.',
      who_name using errcode = '23514';
  end if;
  -- Slice 5.2: a certification problem on the done date warns and is saved with the job.
  warning := public.jobs_cert_warning(j.id, jobs_mark_done.done_on, who_name);

  update public.jobs x
  set status = 'done', done_on = jobs_mark_done.done_on, labour_minutes = jobs_mark_done.labour_minutes,
      done_note = nullif(btrim(jobs_mark_done.note), ''), done_by = who,
      done_warnings = case when warning is null then '{}'::text[] else array[warning] end
  where x.id = j.id;
end
$$;
revoke execute on function public.jobs_mark_done(uuid, date, integer, text) from public, anon, service_role;
grant execute on function public.jobs_mark_done(uuid, date, integer, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Check-out (latest: 20261211050000_jobs_parts.sql)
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
  -- Slice 5.2: a certification problem on the work day warns; it goes in the packet for the tablet.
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

-- module_versions
insert into public.module_versions (module, version) values ('jobs', '0.7.1')
  on conflict (module) do update set version = excluded.version, updated_at = now();
