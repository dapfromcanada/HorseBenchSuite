-- jobs: audit D1 and D5 (Derek, 2026-12-24: "certifications warn, never block"; other people's
-- certification problems are for "HR and boss"). Builds on scheduling 0.9.0
-- (scheduling_work_order_cert_warnings, 20261224161000_scheduling_cert_privacy.sql).
--
-- D1 The silent cases warn, and the warning stays. Mark done and check-out of a job checked only the
--    job type and the one assigned person; a work order 2+ check-in checked its planned day, and
--    nothing once it wasn't open or scheduled; Mark done on a work order kept nothing. Now Mark done,
--    both check-outs, check-in and Mark done on a work order all check the work order's own
--    certification list against everyone on it (nobody on it included), on the day the work was
--    done (check-out: the work order's day; Mark done on a work order: its day, or today when it has
--    none or it's later). Never a refusal.
-- D5 Saved warnings that name a person's problem ("Tom Kowalczyk can't do this job on Dec 24,
--    2026: Lockout/tagout expired on Dec 23, 2026.") go only to the new job_cert_warnings, read by
--    an admin, the person named, and people with the certifications permission. Everything else
--    keeps the unnamed words: "Nobody on this work order holds Lockout/tagout on Dec 24, 2026." or
--    "Someone on this work order isn't an active member of this business." That is jobs.done_warnings,
--    job_checkins.warnings, the new work_orders.done_warnings, the check-out packet (kept and
--    returned) and the check-in's answer. Names saved before today move to job_cert_warnings
--    (source 'before_d5'); in their place "A certification problem was noted."
--
-- Adds (add-only): job_cert_warnings (client data, audited); work_orders.done_warnings (text[],
-- empty = none; only Mark done and check-in write it); jobs_cert_check, jobs_cert_words,
-- jobs_keep_cert_names (our side only). Replaces (same arguments): jobs_mark_done, jobs_check_out,
-- jobs_check_out_work_order, jobs_check_in, jobs_mark_work_order_done. module_versions jobs 0.10.7.

-- ---------------------------------------------------------------------------------------------
-- 1. Where names are kept
-- ---------------------------------------------------------------------------------------------

create table public.job_cert_warnings (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  job_id        uuid not null references public.jobs (id) on delete cascade,
  work_order_id uuid references public.work_orders (id) on delete cascade,
  checkin_id    uuid references public.job_checkins (id) on delete cascade,
  checkout_id   uuid references public.job_checkouts (id) on delete cascade,
  user_id       uuid references public.users (id),
  source        text not null,
  on_day        date,
  message       text not null,
  created_at    timestamptz not null default now(),
  constraint job_cert_warnings_source
    check (source in ('mark_done', 'work_order_done', 'check_out', 'check_in', 'before_d5'))
);
create index job_cert_warnings_client_id_idx on public.job_cert_warnings (client_id);
create index job_cert_warnings_job_id_idx on public.job_cert_warnings (job_id);
create index job_cert_warnings_user_id_idx on public.job_cert_warnings (user_id);

select public.foundation_protect_table('public.job_cert_warnings');

-- Restrictive: added to the wall, never in place of it. The person named (user_id; null when a name
-- matched no one, or two people), an admin, and the certifications permission.
create policy jobs_cert_warnings_who on public.job_cert_warnings as restrictive for select
  to anon, authenticated
  using (user_id = (select auth.uid())
         or (select public.foundation_caller_is_admin())
         or (select public.foundation_caller_can('certifications')));

-- Written only by jobs' functions (our side). The job is this row's business's.
create function public.jobs_cert_warnings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Certification warnings are kept by the app only.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if not exists (select 1 from public.jobs j where j.id = new.job_id and j.client_id = new.client_id) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_cert_warnings_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules
  before insert or update or delete on public.job_cert_warnings
  for each row execute function public.jobs_cert_warnings_rules();
create trigger jobs_rules_person
  before insert or update or delete on public.job_cert_warnings
  for each row execute function public.jobs_person_rules();
create trigger foundation_audit
  after insert or update or delete on public.job_cert_warnings
  for each row execute function public.foundation_audit();

-- Table rights stay as for every client table (the wall test writes to each one as an app user and
-- expects the rules, not a missing right, to refuse): jobs_rules refuses every app write above.
revoke truncate on public.job_cert_warnings from anon, authenticated;

-- A work order's own trace when it's done (Mark done on it, or its check-in applied).
alter table public.work_orders add column done_warnings text[] not null default '{}';

create function public.jobs_work_order_done_warnings_rule()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated')
     and ((tg_op = 'INSERT' and new.done_warnings <> '{}')
          or (tg_op = 'UPDATE' and new.done_warnings is distinct from old.done_warnings)) then
    raise exception 'Use Mark done or Cancel to change a work order''s status.' using errcode = '42501';
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_work_order_done_warnings_rule() from public, anon, authenticated, service_role;

create trigger jobs_rules_done_warnings
  before insert or update of done_warnings on public.work_orders
  for each row execute function public.jobs_work_order_done_warnings_rule();

-- ---------------------------------------------------------------------------------------------
-- 2. The check, split into names and unnamed words
-- ---------------------------------------------------------------------------------------------

-- scheduling's sentences for a work order on a day, every name shown, each marked named or not, in
-- order. A named one is followed by its unnamed twin: "X can't do this job on <day>: ..." by "Nobody
-- on this work order holds <its certifications> on <day>." (X is the only active person on it, so
-- nobody holds them); "X isn't an active member ..." by "Someone on this work order isn't an active
-- member of this business." (once). user_id: the person named, or null when it can't be told.
create function public.jobs_cert_check(work_order_id uuid, on_day date)
returns table (pos integer, named boolean, user_id uuid, message text)
language plpgsql
stable
set search_path = ''
as $$
declare
  all_w     text[] := coalesce(public.scheduling_work_order_cert_warnings(jobs_cert_check.work_order_id,
                                                                          jobs_cert_check.on_day, true), '{}');
  s         text;
  n         integer := 0;
  one_id    uuid;
  kinds     uuid[];
  lacks     text[];
  gone_said boolean := false;
begin
  foreach s in array all_w loop
    s := regexp_replace(s, '^Warning: ', '');
    if s like 'Nobody on this work order holds %' then
      n := n + 1; pos := n; named := false; user_id := null; message := s;
      return next;
    elsif s like '% isn''t an active member of this business.' then
      n := n + 1; pos := n; named := true; message := s;
      select case when count(*) = 1 then min(u.id::text)::uuid end into user_id
      from public.work_order_people p join public.users u on u.id = p.user_id
      where p.work_order_id = jobs_cert_check.work_order_id and u.status <> 'active'
        and s = u.full_name || ' isn''t an active member of this business.';
      return next;
      if not gone_said then
        gone_said := true;
        n := n + 1; pos := n; named := false; user_id := null;
        message := 'Someone on this work order isn''t an active member of this business.';
        return next;
      end if;
    else
      select (min(p.user_id::text) filter (where u.status = 'active'))::uuid into one_id
      from public.work_order_people p join public.users u on u.id = p.user_id
      where p.work_order_id = jobs_cert_check.work_order_id;
      n := n + 1; pos := n; named := true; user_id := one_id; message := s;
      return next;
      select coalesce(array_agg(c.kind_id order by c.kind_id), '{}') into kinds
      from public.work_order_certifications c where c.work_order_id = jobs_cert_check.work_order_id;
      select coalesce(array_agg(x.k order by x.k), '{}') into lacks
      from (select distinct coalesce(p.kind_name, 'a certification this job needs') k
            from public.scheduling_cert_problems(one_id, kinds, jobs_cert_check.on_day) p
            where p.problem <> 'not_active') x;
      n := n + 1; pos := n; named := false; user_id := null;
      message := format('Nobody on this work order holds %s on %s.', public.scheduling_and_list(lacks),
                        public.scheduling_date_words(jobs_cert_check.on_day));
      return next;
    end if;
  end loop;
end
$$;
revoke execute on function public.jobs_cert_check(uuid, date) from public, anon, authenticated, service_role;

-- The unnamed words, in order ("Warning: " in front when prefixed: the work order screens' style).
create function public.jobs_cert_words(work_order_id uuid, on_day date, prefixed boolean)
returns text[]
language sql
stable
set search_path = ''
as $$
  select coalesce(array_agg(case when jobs_cert_words.prefixed then 'Warning: ' else '' end || c.message
                            order by c.pos) filter (where not c.named), '{}')
  from public.jobs_cert_check(jobs_cert_words.work_order_id, jobs_cert_words.on_day) c
$$;
revoke execute on function public.jobs_cert_words(uuid, date, boolean) from public, anon, authenticated, service_role;

-- The names, kept.
create function public.jobs_keep_cert_names(client_id uuid, job_id uuid, work_order_id uuid, source text,
                                            on_day date, checkin_id uuid, checkout_id uuid)
returns void
language sql
set search_path = ''
as $$
  insert into public.job_cert_warnings (client_id, job_id, work_order_id, checkin_id, checkout_id, user_id,
                                        source, on_day, message)
  select jobs_keep_cert_names.client_id, jobs_keep_cert_names.job_id, jobs_keep_cert_names.work_order_id,
         jobs_keep_cert_names.checkin_id, jobs_keep_cert_names.checkout_id, c.user_id,
         jobs_keep_cert_names.source, jobs_keep_cert_names.on_day, c.message
  from public.jobs_cert_check(jobs_keep_cert_names.work_order_id, jobs_keep_cert_names.on_day) c
  where c.named
  order by c.pos
$$;
revoke execute on function public.jobs_keep_cert_names(uuid, uuid, uuid, text, date, uuid, uuid)
  from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Names saved before today move out (in their place: "A certification problem was noted.")
-- ---------------------------------------------------------------------------------------------

create function pg_temp.unnamed(words text[]) returns text[] language sql immutable as $$
  select coalesce(array_agg(x.w order by x.o), '{}')
  from (select case when m ~ '^(Warning: )?Nobody on this work order holds ' then m
                    else 'A certification problem was noted.' end as w, min(o) as o
        from unnest(words) with ordinality u (m, o) group by 1) x
$$;
create function pg_temp.has_name(m text) returns boolean language sql immutable as $$
  select m !~ '^(Warning: )?Nobody on this work order holds ' $$;

insert into public.job_cert_warnings (client_id, job_id, work_order_id, user_id, source, on_day, message)
select j.client_id, j.id, (select w.id from public.work_orders w where w.job_id = j.id and w.number = 1),
       j.done_by, 'before_d5', j.done_on, m
from public.jobs j cross join unnest(j.done_warnings) m
where pg_temp.has_name(m);
update public.jobs j set done_warnings = pg_temp.unnamed(j.done_warnings)
where exists (select 1 from unnest(j.done_warnings) m where pg_temp.has_name(m));

insert into public.job_cert_warnings (client_id, job_id, work_order_id, checkin_id, user_id, source, on_day, message)
select ci.client_id, co.job_id, co.work_order_id, ci.id, co.user_id, 'before_d5', ci.done_on, m
from public.job_checkins ci join public.job_checkouts co on co.id = ci.checkout_id
cross join unnest(ci.warnings) m
where pg_temp.has_name(m);
update public.job_checkins ci set warnings = pg_temp.unnamed(ci.warnings)
where exists (select 1 from unnest(ci.warnings) m where pg_temp.has_name(m));

-- Packets: only the certification sentences ("... can't do this job on ...", "<name>'s <cert> expired
-- on ...", "... isn't valid until ...", "... is archived", "... missing ..."); the planning warnings
-- in the same list stay. [inference: those are the only shapes jobs and scheduling ever wrote there]
create function pg_temp.cert_named(m text) returns boolean language sql immutable as $$
  select m ~ ' can''t do this job on '
      or m ~ '^(Warning: )?[^.]+''s .*(expired on |isn''t valid until |is archived|missing )' $$;
insert into public.job_cert_warnings (client_id, job_id, work_order_id, checkout_id, user_id, source, on_day, message)
select c.client_id, c.job_id, c.work_order_id, c.id, c.user_id, 'before_d5', c.work_on, e.m
from public.job_checkouts c cross join jsonb_array_elements_text(coalesce(c.packet -> 'warnings', '[]')) e (m)
where pg_temp.cert_named(e.m);
update public.job_checkouts c
set packet = jsonb_set(c.packet, '{warnings}',
                       (select coalesce(jsonb_agg(x.w order by x.o), '[]')
                        from (select case when pg_temp.cert_named(e.m) then 'A certification problem was noted.' else e.m end w,
                                     min(e.o) o
                              from jsonb_array_elements_text(c.packet -> 'warnings') with ordinality e (m, o) group by 1) x))
where exists (select 1 from jsonb_array_elements_text(coalesce(c.packet -> 'warnings', '[]')) e (m) where pg_temp.cert_named(e.m));

-- ---------------------------------------------------------------------------------------------
-- 4. The five functions (only the warnings lines change; marked "Audit D1/D5")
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
  w1       uuid;
  words    text[];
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
  -- Audit D1/D5: work order 1's own certification list against everyone on it, on the done date.
  -- The job keeps the unnamed words; names go only to job_cert_warnings (below).
  select x.id into w1 from public.work_orders x where x.job_id = j.id and x.number = 1;
  words := public.jobs_cert_words(w1, jobs_mark_done.done_on, false);

  update public.jobs x
  set status = 'done', done_on = jobs_mark_done.done_on, labour_minutes = jobs_mark_done.labour_minutes,
      done_note = nullif(btrim(jobs_mark_done.note), ''), done_by = who,
      done_warnings = words
  where x.id = j.id;
  perform public.jobs_keep_cert_names(me, j.id, w1, 'mark_done', jobs_mark_done.done_on, null, null);
end
$$;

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
  words    text[];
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
  -- Audit D1/D5: work order 1's own list against everyone on it, on its day; unnamed words in the
  -- packet (kept and returned), names only in job_cert_warnings.
  words := public.jobs_cert_words(w1.id, a.work_on, false);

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
           'warnings', to_jsonb(words),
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

  -- Slice 5.4: documents and the planning warnings.
  packet := public.jobs_packet_with_planning(packet, w1.id);

  insert into public.job_checkouts (id, client_id, job_id, work_order_id, user_id, device_id, work_on, packet)
  values (new_id, me, j.id, w1.id, a.user_id, dev, a.work_on, packet);
  update public.jobs x set status = 'checked_out' where x.id = j.id;
  perform public.jobs_keep_cert_names(me, j.id, w1.id, 'check_out', a.work_on, null, new_id);
  return packet;
end
$$;

create or replace function public.jobs_check_out_work_order(work_order_id uuid, device_id text)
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
           'warnings', to_jsonb(public.jobs_cert_words(w.id, v.work_on, true)),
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

  -- Slice 5.4: documents and the planning warnings.
  packet := public.jobs_packet_with_planning(packet, w.id);

  insert into public.job_checkouts (id, client_id, job_id, work_order_id, user_id, device_id, work_on, packet)
  values (new_id, me, j.id, w.id, sup.user_id, dev, v.work_on, packet);
  perform public.jobs_keep_cert_names(me, j.id, w.id, 'check_out', v.work_on, null, new_id);
  if w.number = 1 then
    update public.jobs x set status = 'checked_out' where x.id = j.id;
  end if;
  return packet;
end
$$;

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
    -- Audit D1/D5: work order 1's own list against everyone on it, on the done day.
    warnings := public.jobs_cert_words(w.id, done_day, false);
  else
    select u.full_name, u.status <> 'active' into who_name, inactive
    from public.foundation_user_v1 u where u.id = co.user_id;
    if coalesce(inactive, true) then
      problems := problems || format('%s isn''t an active member of this business. This work order can''t be marked done for that day.',
                                     coalesce(who_name, 'This person'));
    end if;
    -- Audit D1/D5: the work order's own list against everyone on it, on the done day (was its
    -- planned day, and nothing once it wasn't open or scheduled).
    warnings := public.jobs_cert_words(w.id, done_day, true);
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
  perform public.jobs_keep_cert_names(me, co.job_id, w.id, 'check_in', done_day, cid, null);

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
    update public.work_orders x set status = 'done', done_warnings = warnings where x.id = w.id and x.status in ('open', 'scheduled');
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

create or replace function public.jobs_mark_work_order_done(work_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  w     public.work_orders;
  day   date;
  words text[];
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
  -- Audit D1/D5: the work order's own list against everyone on it, on its day (today when it has
  -- none or it's later). A trace stays: unnamed words on the work order, names in job_cert_warnings.
  day := least(coalesce(w.work_on, public.foundation_client_today(me)), public.foundation_client_today(me));
  words := public.jobs_cert_words(w.id, day, true);
  update public.work_orders x set status = 'done', done_warnings = words where x.id = w.id;
  perform public.jobs_keep_cert_names(me, w.job_id, w.id, 'work_order_done', day, null, null);
end
$$;

insert into public.module_versions (module, version) values ('jobs', '0.10.7')
  on conflict (module) do update set version = excluded.version, updated_at = now();