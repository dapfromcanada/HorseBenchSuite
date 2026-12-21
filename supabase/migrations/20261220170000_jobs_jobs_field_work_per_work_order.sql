-- jobs, Phase 5 slice 5.3 (Derek approved 2026-12-20; oversight/SPEC_DRAFT_5_3_field_work.md and
-- jobs SPEC "Slice 5.3"): field work per work order.
--
-- Adds (add-only):
--   job_checkouts.work_order_id, job_time_entries.work_order_id (existing rows: the job's work
--     order 1; a row saved without one gets work order 1), job_time_entries.entered_by (existing
--     rows: the person themself), jobs_settings.time_per_person_on (default on, admin only)
--   jobs_check_out_work_order(work_order_id, device_id) -> packet   the tablet (any work order)
--   jobs_mark_work_order_recalled(work_order_id, reason)           scheduling's recall, per work order
--   jobs_time_per_person_on(), jobs_set_time_per_person_on(is_on)  the setting
--   jobs_work_order_out_message(work_order_id)                     "This work order is out on ..."
--   view jobs_work_order_checkout_v1 (who has which work order out)
--   work_order_id (and entered_by) at the end of jobs_field_work_v1; view jobs_my_work_order_checkout_state_v1
--   (the tablet's own check-outs with their work order)
-- Changes:
--   one out check-out per work order (was: per job), so two work orders of one job can be out
--   jobs_check_out(job_id, device_id), jobs_mark_recalled(job_id, reason), jobs_out_message(job_id)
--     and jobs_checkout_v1 are about work order 1, with today's answers
--   a work order 2 and up that's out can't be changed ("This work order is out on Aaron Little's
--     tablet. Recall it first."); work order 1 is frozen through its job, as today
--   jobs_check_in: per work order. Each time line may name a person (user_id); none = the one who
--     took it out. A person not on the work order is kept and named ("Jordan Price isn't on this
--     work order."): needs review. entered_by = who took it out. "Applied" marks that work order
--     done; the job is done only when all its work orders are done or cancelled, with
--     labour_minutes = all the applied time on the job. Work order 1 alone: today's answers.
--
-- Inventory (slice 5.3, their side) is adding per-work-order parts. Proposed names (mail
-- 2026-12-20-jobs-5-3-names.md): inventory_packet_work_order_parts(work_order_id) and
-- inventory_apply_work_order_checkin(checkin_id, work_order_id, lines, outcome). They are called
-- only once they exist (to_regprocedure); until then work order 1 uses today's job-wide calls, a
-- work order 2 and up has no parts in its packet, and parts lines sent for it are kept on the
-- check-in as needs review ("Parts for this work order can't be saved yet. The office will enter
-- them."), so nothing is lost and no other work order's parts go back to the shelf.
--
-- New words:
--   "Only the supervisor of this work order can take it out."
--   "Only a scheduled work order can be taken out."
--   "This work order is already out on Aaron Little's tablet."
--   "This work order is out on Aaron Little's tablet. Recall it first."
--   "This work order isn't out on a tablet."
--   "Jordan Price isn't on this work order."
--   "A time line names someone who isn't in this business."
--   "This work order was recalled on Dec 20, 2026 before this work arrived."
--   "This work order was already checked in before this work arrived."
--   "The done day (Dec 20, 2026) is outside the time this work order was out."
--   "Aaron Little isn't an active member of this business. This work order can't be marked done for that day."
--   "Parts for this work order can't be saved yet. The office will enter them."
--   "You can't change the time per person setting. Only an admin can."

-- ---------------------------------------------------------------------------------------------
-- 1. The columns and the fill
-- ---------------------------------------------------------------------------------------------

alter table public.job_checkouts add column work_order_id uuid references public.work_orders (id);
alter table public.job_time_entries add column work_order_id uuid references public.work_orders (id);
alter table public.job_time_entries add column entered_by uuid references public.users (id);
alter table public.jobs_settings add column time_per_person_on boolean not null default true;

update public.job_checkouts c set work_order_id = w.id
from public.work_orders w where w.job_id = c.job_id and w.number = 1 and c.work_order_id is null;
update public.job_time_entries t set work_order_id = w.id, entered_by = coalesce(t.entered_by, t.user_id)
from public.work_orders w where w.job_id = t.job_id and w.number = 1 and t.work_order_id is null;

-- A row saved without a work order is on its job's work order 1 (the seed, today's calls); time
-- entered by nobody named is entered by its own person. A work order of another job is refused.
create function public.jobs_field_work_order_fill()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.work_order_id is null then
    select w.id into new.work_order_id from public.work_orders w where w.job_id = new.job_id and w.number = 1;
  elsif not exists (select 1 from public.work_orders w where w.id = new.work_order_id and w.job_id = new.job_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_field_work_order_fill() from public, anon, authenticated, service_role;

create function public.jobs_time_entered_by_fill()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.entered_by is null then
    new.entered_by := new.user_id;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_time_entered_by_fill() from public, anon, authenticated, service_role;

create trigger jobs_work_order_fill
  before insert or update on public.job_checkouts
  for each row execute function public.jobs_field_work_order_fill();
create trigger jobs_work_order_fill
  before insert or update on public.job_time_entries
  for each row execute function public.jobs_field_work_order_fill();
create trigger jobs_work_order_fill_by
  before insert or update on public.job_time_entries
  for each row execute function public.jobs_time_entered_by_fill();

alter table public.job_checkouts alter column work_order_id set not null;
alter table public.job_time_entries alter column work_order_id set not null;
alter table public.job_time_entries alter column entered_by set not null;

-- One out check-out per work order (was per job).
drop index public.job_checkouts_one_out;
create unique index job_checkouts_one_out_per_work_order on public.job_checkouts (work_order_id) where state = 'out';
create index job_checkouts_work_order_idx on public.job_checkouts (work_order_id);
create index job_time_entries_work_order_idx on public.job_time_entries (work_order_id);

-- ---------------------------------------------------------------------------------------------
-- 2. Out means frozen, per work order
-- ---------------------------------------------------------------------------------------------

-- Work order 1 is the job's: "This job is out on ...", only for work order 1's check-out.
create or replace function public.jobs_out_message(job_id uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select format('This job is out on %s''s tablet. Recall it first.', coalesce(u.full_name, 'someone'))
  from public.job_checkouts c
  join public.work_orders w on w.id = c.work_order_id and w.number = 1
  left join public.foundation_user_v1 u on u.id = c.user_id
  where c.job_id = jobs_out_message.job_id and c.state = 'out'
$$;

-- "This work order is out on Aaron Little's tablet. Recall it first." for a work order that's out,
-- else null. Security invoker: the caller's own business only (our side: any).
create function public.jobs_work_order_out_message(work_order_id uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select format('This work order is out on %s''s tablet. Recall it first.', coalesce(u.full_name, 'someone'))
  from public.job_checkouts c
  left join public.foundation_user_v1 u on u.id = c.user_id
  where c.work_order_id = jobs_work_order_out_message.work_order_id and c.state = 'out'
$$;
revoke execute on function public.jobs_work_order_out_message(uuid) from public, anon, service_role;
grant execute on function public.jobs_work_order_out_message(uuid) to authenticated;

-- A work order 2 and up that's out doesn't change (day, title, status, anything), for anyone: the
-- check-in closes its check-out first. Work order 1 is frozen through its job, as today.
create function public.jobs_work_order_out_rules()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  s text;
begin
  if old.number <> 1 then
    s := public.jobs_work_order_out_message(old.id);
    if s is not null then
      raise exception '%', s using errcode = '23514';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_work_order_out_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules_out
  before update or delete on public.work_orders
  for each row execute function public.jobs_work_order_out_rules();

-- ---------------------------------------------------------------------------------------------
-- 3. The setting
-- ---------------------------------------------------------------------------------------------

create function public.jobs_time_per_person_on()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((select s.time_per_person_on from public.jobs_settings s
                   where s.client_id = public.foundation_current_client_id()), true)
$$;

create function public.jobs_set_time_per_person_on(is_on boolean)
returns void
language plpgsql
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or not public.foundation_caller_is_admin() then
    raise exception 'You can''t change the time per person setting. Only an admin can.' using errcode = '42501';
  end if;
  update public.jobs_settings s set time_per_person_on = coalesce(jobs_set_time_per_person_on.is_on, true)
  where s.client_id = me;
  if not found then
    insert into public.jobs_settings (client_id, time_per_person_on)
    values (me, coalesce(jobs_set_time_per_person_on.is_on, true));
  end if;
end
$$;

revoke execute on function public.jobs_time_per_person_on() from public, anon;
grant execute on function public.jobs_time_per_person_on() to authenticated, service_role;
revoke execute on function public.jobs_set_time_per_person_on(boolean) from public, anon, service_role;
grant execute on function public.jobs_set_time_per_person_on(boolean) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Check-out
-- ---------------------------------------------------------------------------------------------

-- Today's "Take out" (latest: 20261220120000_jobs_cert_warnings.sql): work order 1, with today's
-- answers. Changed only: "already out" and the save are about work order 1, and work order 1
-- must still be scheduled (it can be done while the job waits for others).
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

  insert into public.job_checkouts (id, client_id, job_id, work_order_id, user_id, device_id, work_on, packet)
  values (new_id, me, j.id, w1.id, a.user_id, dev, a.work_on, packet);
  update public.jobs x set status = 'checked_out' where x.id = j.id;
  return packet;
end
$$;
revoke execute on function public.jobs_check_out(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_check_out(uuid, text) to authenticated;

-- The tablet's "Take out" for one work order (any number). Refuses, in this order: another
-- business's work order; one already out; one that isn't scheduled; anyone but its supervisor
-- (active); a blank device id. Certification warnings go in the packet (scheduling's words), never
-- refused. Work order 1 out = the job is out (checked_out), as today. Returns the packet (also
-- kept on the check-out): the job's packet, plus the work order (work_order_id, work_order_number,
-- work_order_title, work_order_notes), its crew (user_id, name, role: names only), and
-- time_per_person (the shop's setting: false = one total for the work order).
create function public.jobs_check_out_work_order(work_order_id uuid, device_id text)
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
-- 5. Recall
-- ---------------------------------------------------------------------------------------------

-- Today's recall (latest: 20261219213100_jobs_permissions.sql), about work order 1's check-out.
create or replace function public.jobs_mark_recalled(job_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  why text := nullif(btrim(coalesce(jobs_mark_recalled.reason, '')), '');
  j   public.jobs;
  co  public.job_checkouts;
begin
  if me is null or not public.jobs_caller_can_book() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  if why is null then
    raise exception 'Say why you''re recalling it.' using errcode = '23514';
  end if;
  select * into j from public.jobs x where x.id = jobs_mark_recalled.job_id and x.client_id = me for update;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  select c.* into co from public.job_checkouts c
  join public.work_orders w on w.id = c.work_order_id and w.number = 1
  where c.job_id = j.id and c.state = 'out' for update of c;
  if not found then
    raise exception 'This job isn''t out on a tablet.' using errcode = '23514';
  end if;
  update public.job_checkouts c
  set state = 'recalled', recalled_at = now(), recalled_by = auth.uid(), recall_reason = why
  where c.id = co.id;
  if j.status = 'checked_out' then
    update public.jobs x set status = 'scheduled' where x.id = j.id;
  end if;
end
$$;
revoke execute on function public.jobs_mark_recalled(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_mark_recalled(uuid, text) to authenticated;

-- Recall one work order: its out check-out becomes recalled (when, by whom, why). Work order 1:
-- the job goes back to scheduled, as today. Scheduling's recall per work order calls it; the
-- office's checks are the same as today's recall.
create function public.jobs_mark_work_order_recalled(work_order_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  why text := nullif(btrim(coalesce(jobs_mark_work_order_recalled.reason, '')), '');
  w   public.work_orders;
  co  public.job_checkouts;
begin
  if me is null or not public.jobs_caller_can_book() then
    raise exception 'Only an admin or office staff can change jobs.' using errcode = '42501';
  end if;
  if why is null then
    raise exception 'Say why you''re recalling it.' using errcode = '23514';
  end if;
  select * into w from public.work_orders x where x.id = jobs_mark_work_order_recalled.work_order_id and x.client_id = me;
  if not found then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  perform 1 from public.jobs x where x.id = w.job_id for update;
  select * into co from public.job_checkouts c where c.work_order_id = w.id and c.state = 'out' for update;
  if not found then
    raise exception 'This work order isn''t out on a tablet.' using errcode = '23514';
  end if;
  update public.job_checkouts c
  set state = 'recalled', recalled_at = now(), recalled_by = auth.uid(), recall_reason = why
  where c.id = co.id;
  if w.number = 1 then
    update public.jobs x set status = 'scheduled' where x.id = w.job_id and x.status = 'checked_out';
  end if;
end
$$;
revoke execute on function public.jobs_mark_work_order_recalled(uuid, text) from public, anon, service_role;
grant execute on function public.jobs_mark_work_order_recalled(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. Check-in, per work order (latest: 20261220123000_jobs_checkin_cert_warning.sql)
-- ---------------------------------------------------------------------------------------------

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
  w         public.work_orders;
  first     boolean;
  thing     text;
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
  on_it     uuid[];
  per_wo    boolean := to_regprocedure('public.inventory_apply_work_order_checkin(uuid, uuid, jsonb, text)') is not null;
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
  select * into w from public.work_orders x where x.id = co.work_order_id;
  first := w.number = 1;
  thing := case when first then 'job' else 'work order' end;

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
    problems := problems || format('This %s was recalled on %s before this work arrived.', thing,
                                   to_char((co.recalled_at at time zone zone)::date, 'Mon FMDD, YYYY'));
  elsif co.state = 'checked_in' then
    problems := problems || format('This %s was already checked in before this work arrived.', thing);
  end if;
  out_day := (co.checked_out_at at time zone zone)::date;
  if done_day < out_day or done_day > today then
    problems := problems || format('The done day (%s) is outside the time this %s was out.',
                                   to_char(done_day, 'Mon FMDD, YYYY'), thing);
  end if;

  if first then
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
  else
    select u.full_name, u.status <> 'active' into who_name, inactive
    from public.foundation_user_v1 u where u.id = co.user_id;
    if coalesce(inactive, true) then
      problems := problems || format('%s isn''t an active member of this business. This work order can''t be marked done for that day.',
                                     coalesce(who_name, 'This person'));
    end if;
    warnings := coalesce(public.scheduling_work_order_warnings(w.id), '{}');
  end if;

  -- Time per person (slice 5.3): a line names a person (user_id); none = the one who took it out.
  -- Someone in this business but not on the work order: kept under them, needs review. Someone
  -- not in this business: kept under the one who took it out, needs review.
  select coalesce(array_agg(p.user_id), '{}') || co.user_id into on_it
  from public.scheduling_work_order_people_v1 p where p.work_order_id = w.id;
  if exists (select 1 from jsonb_array_elements(times) t
             where nullif(t->>'user_id', '') is not null
               and not exists (select 1 from public.foundation_user_v1 u where u.id = (t->>'user_id')::uuid)) then
    problems := problems || 'A time line names someone who isn''t in this business.'::text;
  end if;
  problems := problems || coalesce((
    select array_agg(format('%s isn''t on this work order.', u.full_name) order by u.full_name)
    from public.foundation_user_v1 u
    where u.id in (select distinct (t->>'user_id')::uuid from jsonb_array_elements(times) t
                   where nullif(t->>'user_id', '') is not null)
      and u.id <> all (on_it)), '{}');

  -- At most 24 hours a day for each person (E3): each person and day this check-in has time on,
  -- with the work that already landed. Kept and named, never refused.
  for item in
    select jsonb_build_object('person', p, 'day', d, 'minutes', sum(m)) from (
      select coalesce((select u.id from public.foundation_user_v1 u where u.id = nullif(t->>'user_id', '')::uuid), co.user_id) p,
             coalesce(nullif(t->>'work_on', '')::date, done_day) d, (t->>'minutes')::integer m
      from jsonb_array_elements(times) t) x
    group by p, d order by d, p
  loop
    if public.jobs_day_minutes(me, (item->>'person')::uuid, (item->>'day')::date,
         array(select (t->>'id')::uuid from jsonb_array_elements(times) t)) + (item->>'minutes')::integer > 1440 then
      problems := problems || public.jobs_day_words(
        case when (item->>'person')::uuid = co.user_id then who_name
             else (select u.full_name from public.foundation_user_v1 u where u.id = (item->>'person')::uuid) end,
        (item->>'day')::date);
    end if;
  end loop;

  -- Parts for a work order 2 and up wait for inventory's per-work-order check-in.
  if not first and not per_wo and jsonb_array_length(parts) > 0 then
    problems := problems || 'Parts for this work order can''t be saved yet. The office will enter them.'::text;
  end if;
  outcome := case when cardinality(problems) = 0 then 'applied' else 'needs_review' end;

  -- Save everything. An item id already saved (a tablet retrying under a new check-in) is kept once.
  insert into public.job_checkins (id, client_id, checkout_id, outcome, problems, done_on, parts_used, warnings)
  values (cid, me, co.id, outcome, problems, done_day, parts, warnings);

  insert into public.job_time_entries (id, client_id, job_id, work_order_id, checkin_id, user_id, entered_by, work_on, minutes)
  select (t->>'id')::uuid, me, co.job_id, w.id, cid,
         coalesce((select u.id from public.foundation_user_v1 u where u.id = nullif(t->>'user_id', '')::uuid), co.user_id),
         co.user_id, coalesce(nullif(t->>'work_on', '')::date, done_day), (t->>'minutes')::integer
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

  -- Parts used, through inventory, in this same transaction (see 20261211050000_jobs_parts.sql):
  -- per work order once inventory has it; until then work order 1 as today, and a work order 2
  -- and up not at all (its lines are kept above and it needs review).
  if (public.foundation_module_is_on('inventory') or jsonb_array_length(parts) > 0) and (first or per_wo) then
    begin
      if per_wo then
        perform public.inventory_apply_work_order_checkin(cid, w.id, parts, outcome);
      else
        perform public.inventory_apply_checkin(cid, co.job_id, parts, outcome);
      end if;
    exception when insufficient_privilege then
      problems := problems || 'A part on this check-in isn''t in this business.'::text;
      outcome := 'needs_review';
      flagged := problems;
      update public.job_checkins x set outcome = 'needs_review', problems = flagged where x.id = cid;
    end;
  end if;

  -- Applied: the check-out closes, the work order is done, and the job is done once all its work
  -- orders are done or cancelled (labour_minutes: all the applied time on the job). Work order 1
  -- done with others still to do: the job is no longer out (scheduled).
  if outcome = 'applied' then
    update public.job_checkouts c set state = 'checked_in', checked_in_at = now() where c.id = co.id;
    update public.work_orders x set status = 'done' where x.id = w.id and x.status in ('open', 'scheduled');
    if not exists (select 1 from public.work_orders x where x.job_id = co.job_id and x.status in ('open', 'scheduled')) then
      select coalesce(sum(t.minutes), 0) into total
      from public.job_time_entries t join public.job_checkins ci on ci.id = t.checkin_id
      where t.job_id = co.job_id and ci.outcome = 'applied';
      update public.jobs x
      set status = 'done', done_on = done_day, labour_minutes = total, done_by = co.user_id, done_warnings = warnings
      where x.id = co.job_id;
    elsif first then
      update public.jobs x set status = 'scheduled' where x.id = co.job_id and x.status = 'checked_out';
    end if;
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

-- ---------------------------------------------------------------------------------------------
-- 7. The views (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- Today's "who has the job out": work order 1's check-out, one row per job, as today.
create or replace view public.jobs_checkout_v1 with (security_invoker = true) as
  select c.job_id, c.id as checkout_id, c.user_id, u.full_name as person_name, c.device_id, c.work_on,
         c.checked_out_at
  from public.job_checkouts c
  join public.work_orders w on w.id = c.work_order_id and w.number = 1
  left join public.foundation_user_v1 u on u.id = c.user_id
  where c.state = 'out';

-- Who has which work order out, since when, on which device. Out rows only; own business (row
-- rules: a tech sees only their own, C3).
create view public.jobs_work_order_checkout_v1 with (security_invoker = true) as
  select c.work_order_id, c.job_id, w.number, w.title, c.id as checkout_id, c.user_id, u.full_name as person_name,
         c.device_id, c.work_on, c.checked_out_at
  from public.job_checkouts c
  join public.work_orders w on w.id = c.work_order_id
  left join public.foundation_user_v1 u on u.id = c.user_id
  where c.state = 'out';

-- The tablet's own check-outs and what became of them, with the work order (jobs_my_checkout_state_v1
-- keeps its agreed columns). Only the signed-in person's own.
create view public.jobs_my_work_order_checkout_state_v1 with (security_invoker = true) as
  select c.id as checkout_id, c.job_id, c.work_order_id, w.number, c.state, c.recalled_at, c.recall_reason,
         (select (c.recalled_at at time zone f.time_zone)::date from public.foundation_client_v1 f) as recalled_on
  from public.job_checkouts c
  join public.work_orders w on w.id = c.work_order_id
  where c.user_id = (select auth.uid());

-- A check-in's work order, for the field work view: a tech reads every note and photo in the
-- business (C3 covers check-outs only), so this doesn't go through the check-outs' row rules.
-- Own business only.
create function public.jobs_checkin_work_order(checkin_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select co.work_order_id
  from public.job_checkins ci join public.job_checkouts co on co.id = ci.checkout_id
  where ci.id = jobs_checkin_work_order.checkin_id and ci.client_id = public.foundation_current_client_id()
$$;
revoke execute on function public.jobs_checkin_work_order(uuid) from public, anon;
grant execute on function public.jobs_checkin_work_order(uuid) to authenticated, service_role;

-- Field work, now with its work order (and who entered time) at the end.
create or replace view public.jobs_field_work_v1 with (security_invoker = true) as
  select t.job_id, 'time'::text as kind, t.id as item_id, t.checkin_id, t.user_id,
         ci.outcome = 'needs_review' as needs_review, ci.problems, ci.reviewed_at is not null as reviewed,
         t.work_on, t.minutes, null::text as body, null::text as storage_path, null::text as caption,
         null::timestamptz as at, t.work_order_id, t.entered_by
  from public.job_time_entries t join public.job_checkins ci on ci.id = t.checkin_id
  union all
  select n.job_id, 'note', n.id, n.checkin_id, n.user_id,
         ci.outcome = 'needs_review', ci.problems, ci.reviewed_at is not null,
         null, null, n.body, null, null, n.written_at, public.jobs_checkin_work_order(n.checkin_id), null::uuid
  from public.job_notes n join public.job_checkins ci on ci.id = n.checkin_id
  union all
  select p.job_id, 'photo', p.id, p.checkin_id, p.user_id,
         ci.outcome = 'needs_review', ci.problems, ci.reviewed_at is not null,
         null, null, null, p.storage_path, p.caption, p.taken_at, public.jobs_checkin_work_order(p.checkin_id), null::uuid
  from public.job_photos p join public.job_checkins ci on ci.id = p.checkin_id;

revoke all on public.jobs_work_order_checkout_v1, public.jobs_my_work_order_checkout_state_v1 from public, anon, authenticated, service_role;
grant select on public.jobs_work_order_checkout_v1, public.jobs_my_work_order_checkout_state_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 8. The version
-- ---------------------------------------------------------------------------------------------

insert into public.module_versions (module, version) values ('jobs', '0.8.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
