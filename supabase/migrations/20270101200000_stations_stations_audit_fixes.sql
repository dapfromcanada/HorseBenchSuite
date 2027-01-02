-- stations 0.1.2: the Phase 6 outside audit fixes (overseer's note 2027-01-01; docs/DECISIONS.md 2027-01-01).
--   E2  the board and the scan lists go by the office's clock (received_at); a device clock more than
--       5 minutes off gets a warning the office sees ("This station's clock is off by 23 hours.").
--       Accepted, never blocked.
--   E6  with Stations off, its stations, keys, badges and scans can't be read (tables and views).
--   E11 badges keep who set (created_by) and who changed (updated_by) them; stations and badges get
--       foundation's audit trail (station_keys waits on foundation, below). Scans stay add-only (E13 accepted: revoke the key).
-- Test: db/tests/audit_fixes.sql.

-- ---------------------------------------------------------------------------------------------
-- E11: who set a badge, who changed it; the audit trail
-- ---------------------------------------------------------------------------------------------

alter table public.badges add column created_by uuid references public.users (id) default auth.uid();
alter table public.badges add column updated_by uuid references public.users (id);

create or replace function public.stations_set_badge(person_id uuid, code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.stations_check_manager();
  c   text := upper(btrim(coalesce(stations_set_badge.code, '')));
  cur public.badges;
  new_id uuid;
begin
  if c !~ '^[A-Z0-9]{4,40}$' then
    raise exception 'A badge code is 4 to 40 letters and digits.' using errcode = '23514';
  end if;
  if not exists (select 1 from public.users u where u.id = stations_set_badge.person_id and u.client_id = me) then
    raise exception 'There is no such person.' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.badges b where b.client_id = me and b.code = c and b.archived_at is null
               and b.person_id <> stations_set_badge.person_id) then
    raise exception 'That badge code is already someone else''s.' using errcode = '23505';
  end if;
  select * into cur from public.badges b
  where b.client_id = me and b.person_id = stations_set_badge.person_id and b.archived_at is null;
  if found and cur.code = c then
    return cur.id;
  end if;
  if found then
    update public.badges b set archived_at = now(), updated_by = auth.uid() where b.id = cur.id;
  end if;
  insert into public.badges (client_id, person_id, code, created_by)
  values (me, stations_set_badge.person_id, c, auth.uid())
  returning badges.id into new_id;
  return new_id;
end
$$;

create or replace function public.stations_archive_badge(badge_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.stations_check_manager();
begin
  update public.badges b set archived_at = coalesce(b.archived_at, now()), updated_by = auth.uid()
  where b.id = stations_archive_badge.badge_id and b.client_id = me;
  if not found then
    raise exception 'There is no such badge.' using errcode = 'P0002';
  end if;
end
$$;

create trigger foundation_audit after insert or update or delete on public.stations
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.badges
  for each row execute function public.foundation_audit();
-- Not station_keys yet: foundation_audit copies the whole row into audit_log, key_hash included, and
-- nobody signed in may read a key's hash. Keys already keep who made (created_by) and who revoked
-- (revoked_by) them. Asked of foundation: hide key_hash in the log as it hides account numbers.

-- ---------------------------------------------------------------------------------------------
-- E6: Stations off hides its data
-- ---------------------------------------------------------------------------------------------

-- On top of the row rules (business, and who may see what): the add-on must be on for the
-- signed-in person's business. Our own functions run as the owner and aren't limited by these.
create policy stations_add_on_on on public.stations as restrictive for select to authenticated
  using (public.foundation_module_is_on('stations'));
create policy stations_add_on_on on public.station_keys as restrictive for select to authenticated
  using (public.foundation_module_is_on('stations'));
create policy stations_add_on_on on public.badges as restrictive for select to authenticated
  using (public.foundation_module_is_on('stations'));
create policy stations_add_on_on on public.scans as restrictive for select to authenticated
  using (public.foundation_module_is_on('stations'));

-- ---------------------------------------------------------------------------------------------
-- E2 and E6: the reads go by the office's clock and need the add-on on
-- ---------------------------------------------------------------------------------------------

create or replace view public.stations_scans_v1 with (security_barrier = true) as
select s.id as scan_id, s.client_id, s.station_id, st.name as station_name, s.person_id,
       u.full_name as person_name, s.badge_code, s.work_order_id,
       case when w.id is not null then j.number || '-' || w.number end as work_order_code,
       s.action, s.result, s.scanned_at, s.received_at,
       coalesce((select array_agg(case when s.person_id = auth.uid() or public.foundation_caller_can('certifications')
                                       then x->>'text' else coalesce(x->>'hidden', x->>'text') end order by o)
                 from jsonb_array_elements(s.warnings) with ordinality e (x, o)), '{}') as warnings
from public.scans s
join public.stations st on st.id = s.station_id
left join public.users u on u.id = s.person_id
left join public.work_orders w on w.id = s.work_order_id
left join public.jobs j on j.id = w.job_id
where s.client_id = public.foundation_current_client_id()
  and public.foundation_module_is_on('stations')
  and (s.person_id = auth.uid() or public.foundation_caller_can('stations'));

-- jobs' Work order page: one work order's scans, the last one received first.
create or replace view public.stations_work_order_scans_v1 with (security_barrier = true) as
select v.* from public.stations_scans_v1 v
where v.work_order_id is not null
order by v.received_at desc, v.scan_id desc;

-- The live board: who is started on what right now (the last good scan received there is a start).
-- started_at is the device's time of that start; received_at (new, last) is the office's.
create or replace view public.stations_live_v1 with (security_barrier = true) as
select l.client_id, l.person_id, l.person_name, l.work_order_id, l.work_order_code, l.station_id,
       l.station_name, l.scanned_at as started_at, l.warnings, l.received_at
from (
  select distinct on (v.person_id, v.work_order_id) v.*
  from public.stations_scans_v1 v
  where v.result = 'ok'
  order by v.person_id, v.work_order_id, v.received_at desc, v.scan_id desc
) l
where l.action = 'start';

-- ---------------------------------------------------------------------------------------------
-- E2: the clock warning (stations_scan, otherwise as before)
-- ---------------------------------------------------------------------------------------------
create or replace function public.stations_scan(key text, badge text, work_order text, action text, scanned_at timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  bad_key constant jsonb := jsonb_build_object('result', 'bad_key',
                              'message', 'This station''s key isn''t working. Ask the office.');
  k      public.station_keys;
  st     public.stations;
  cl     public.clients;
  mine   uuid := public.foundation_current_client_id();
  got    timestamptz := clock_timestamp();
  when_at timestamptz := stations_scan.scanned_at;
  bc     text := upper(btrim(coalesce(stations_scan.badge, '')));
  m      text[];
  who    public.users;
  fname  text;
  wo     public.work_orders;
  wo_txt text;
  res    text;
  msg    text;
  warns  jsonb := '[]';
  today  date;
  off_s  numeric;
  off_txt text;
begin
  if stations_scan.action is null or stations_scan.action not in ('start', 'stop') then
    raise exception 'Press Start or Stop.' using errcode = '22023';
  end if;

  -- The key: live, its station not archived, its business active and (if a person is signed in on
  -- the tablet) the same business.
  if stations_scan.key is null then
    return bad_key;
  end if;
  select * into k from public.station_keys x where x.key_hash = public.stations_key_hash(stations_scan.key);
  if not found then
    return bad_key;
  end if;
  select * into st from public.stations x where x.id = k.station_id;
  select * into cl from public.clients x where x.id = k.client_id;
  if k.revoked_at is not null or st.archived_at is not null or cl.status <> 'active'
     or (mine is not null and mine <> k.client_id) then
    update public.station_keys x set refused_count = x.refused_count + 1, last_refused_at = got where x.id = k.id;
    return bad_key;
  end if;

  if not exists (select 1 from public.client_modules cm
                 where cm.client_id = k.client_id and cm.module = 'stations' and cm.is_on) then
    return jsonb_build_object('result', 'off', 'message', 'Stations isn''t turned on for your business.');
  end if;

  if (select count(*) from public.scans s where s.key_id = k.id and s.received_at > got - interval '1 minute') >= 30 then
    return jsonb_build_object('result', 'too_many', 'message', 'Too many scans. Wait a minute.');
  end if;

  -- The office's clock decides (audit E2): the lists and the board go by received_at. A device
  -- clock more than a day off is replaced; more than 5 minutes off is kept, with a warning the
  -- office sees. Accepted either way, never blocked.
  if when_at is null or abs(extract(epoch from (when_at - got))) > 24 * 3600 then
    when_at := got;
    warns := warns || jsonb_build_object('kind', 'clock', 'text', 'Device clock wrong; the office''s time was used.');
  elsif abs(extract(epoch from (when_at - got))) > 5 * 60 then
    off_s := abs(extract(epoch from (when_at - got)));
    off_txt := case when round(off_s / 60) >= 60 then round(off_s / 3600)::integer || case when round(off_s / 3600) = 1 then ' hour' else ' hours' end
                    else round(off_s / 60)::integer || ' minutes' end;
    warns := warns || jsonb_build_object('kind', 'clock', 'text', 'This station''s clock is off by ' || off_txt || '.');
  end if;

  -- The badge, in the key's business only.
  select u.* into who from public.badges b join public.users u on u.id = b.person_id
  where b.client_id = k.client_id and b.code = bc and b.archived_at is null;
  if found then
    fname := split_part(btrim(who.full_name), ' ', 1);
  end if;

  -- The work order, in the key's business only: "1352-2", "1352" (work order 1), "WO 1352-2".
  m := regexp_match(coalesce(stations_scan.work_order, ''), '^\s*(?:WO\s*)?([0-9]{1,9})(?:\s*-\s*([0-9]{1,4}))?\s*$', 'i');
  if m is not null then
    select w.* into wo from public.work_orders w join public.jobs j on j.id = w.job_id
    where j.client_id = k.client_id and j.number = m[1]::integer and w.number = coalesce(m[2], '1')::integer;
    if found then
      wo_txt := m[1]::integer || '-' || wo.number;
    end if;
  end if;

  if who.id is null then
    res := 'unknown_badge';  msg := 'We don''t know that badge.';
  elsif wo.id is null then
    res := 'unknown_work_order';  msg := 'We can''t find that work order.';
  elsif stations_scan.action = 'start' and who.status = 'disabled' then
    res := 'not_allowed';  msg := 'This badge belongs to someone who''s turned off.';
  elsif stations_scan.action = 'start' and wo.status in ('done', 'cancelled') then
    res := 'not_allowed';  msg := 'That work order is ' || wo.status || '.';
  else
    res := 'ok';
    if stations_scan.action = 'start' then
      msg := 'Started: ' || fname || ' on Job ' || wo_txt || '.';
      -- Warn, never block: each certification the work order needs that they don't hold today,
      -- then the crew.
      -- The shop's own date, worked out as foundation_client_today does (that one refuses a device:
      -- through the API nobody is signed in).
      today := (now() at time zone cl.time_zone)::date;
      warns := warns || coalesce((
        select jsonb_agg(jsonb_build_object(
                 'kind', 'cert',
                 'text', fname || ' isn''t certified for ' || ck.name || '.',
                 'hidden', fname || ' is missing a certification this work order needs.') order by ck.name)
        from public.work_order_certifications woc
        join public.certification_kinds ck on ck.id = woc.kind_id
        where woc.work_order_id = wo.id
          and not exists (select 1 from public.person_certifications pc
                          where pc.user_id = who.id and pc.kind_id = woc.kind_id and pc.client_id = k.client_id
                            and pc.issued_on <= today and (pc.expires_on is null or pc.expires_on >= today))
      ), '[]');
      if not exists (select 1 from public.work_order_people wp where wp.work_order_id = wo.id and wp.user_id = who.id) then
        warns := warns || jsonb_build_object('kind', 'crew', 'text', fname || ' isn''t on this work order''s crew.');
      end if;
    else
      msg := 'Stopped: ' || fname || ' on Job ' || wo_txt || '.';
    end if;
  end if;
  if res <> 'ok' then
    warns := (select coalesce(jsonb_agg(w), '[]') from jsonb_array_elements(warns) w where w->>'kind' = 'clock');
  end if;

  -- Through the API nobody is signed in, so foundation's client guard needs the business named for
  -- this one new row (foundation 0.17.0). Only here, after the key, station, business, add-on and
  -- rate-limit checks: a bad, revoked or over-limit key names no business (overseer's condition).
  perform public.foundation_write_for_device(k.client_id);
  insert into public.scans (client_id, station_id, key_id, badge_code, person_id, work_order_id, action,
                            scanned_at, received_at, warnings, result)
  values (k.client_id, k.station_id, k.id, left(bc, 60), who.id, wo.id, stations_scan.action,
          when_at, got, warns, res);
  update public.station_keys x set last_used_at = got where x.id = k.id;

  return jsonb_build_object('result', res, 'message', msg, 'first_name', fname,
                            'warnings', (select coalesce(jsonb_agg(w->>'text'), '[]') from jsonb_array_elements(warns) w));
end
$$;

insert into public.module_versions (module, version) values ('stations', '0.1.2')
  on conflict (module) do update set version = excluded.version, updated_at = now();