-- stations, Phase 6 slice 6.2 (modules/stations/SPEC.md): scan stations, device keys, badges, scans.
--
-- Why: a shop registers scan points and kiosks; people scan a badge and a work order to say "started"
-- or "stopped", so the office sees who works on what, live. A device key can only add scan records,
-- through stations_scan: a stolen device can read or change nothing.
--
-- Adds (add-only):
--   stations, station_keys, badges, scans          client data, foundation_protect_table
--   stations_add_station, stations_archive_station, stations_make_key, stations_revoke_key,
--   stations_set_badge, stations_archive_badge      managers only (admin, or the `stations` switch)
--   stations_scan(key, badge, work_order, action, scanned_at)   the device's only call (anon)
--   stations_scans_v1, stations_work_order_scans_v1, stations_live_v1   the reads
--   stations_setup_status(), the setup step, stations_key_hash(text) (migrations and seed only)
--
-- A work order's code on paper and on a scanner: "<job number>-<work order number>" ("1352-2"); a
-- bare job number means work order 1; "WO " in front is allowed.
--
-- Certification warnings: the device shows the certification by name (SPEC). In the reads, a named
-- certification problem is shown only to an admin, the person themself, or someone with the
-- `certifications` switch (scheduling's privacy rule); others see that one is missing, not which.
--
-- Reads other modules' tables inside security-definer functions and owner-run views, always pinned
-- to one business: foundation (users, clients, client_modules), jobs (jobs, work_orders,
-- work_order_certifications), scheduling (work_order_people), people (person_certifications,
-- certification_kinds). Listed in docs/DEPENDENCIES.md.

select public.foundation_register_module('stations', 'Stations', false, '{}');

-- ---------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------

create table public.stations (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  name        text not null check (char_length(name) between 1 and 60 and name = btrim(name)),
  place       text check (place is null or char_length(place) <= 60),
  kind        text not null check (kind in ('scan_point', 'kiosk')),
  archived_at timestamptz,
  created_by  uuid references public.users (id) default auth.uid(),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index stations_name_key on public.stations (client_id, lower(name));
select public.foundation_protect_table('public.stations');

create table public.station_keys (
  id              uuid primary key default gen_random_uuid(),
  client_id       uuid not null references public.clients (id),
  station_id      uuid not null references public.stations (id),
  key_hash        text not null check (key_hash ~ '^[0-9a-f]{64}$'),
  label           text check (label is null or char_length(label) <= 60),
  last_used_at    timestamptz,
  revoked_at      timestamptz,
  revoked_by      uuid references public.users (id),
  -- Refused scans with this key (revoked, or its station archived), for the office.
  refused_count   integer not null default 0,
  last_refused_at timestamptz,
  created_by      uuid references public.users (id) default auth.uid(),
  created_at      timestamptz not null default now()
);
create unique index station_keys_hash_key on public.station_keys (key_hash);
create index station_keys_station_idx on public.station_keys (station_id);
select public.foundation_protect_table('public.station_keys');

create table public.badges (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  person_id   uuid not null references public.users (id),
  code        text not null check (code ~ '^[A-Z0-9]{4,40}$'),
  archived_at timestamptz,
  created_at  timestamptz not null default now()
);
create unique index badges_code_key on public.badges (client_id, code) where archived_at is null;
create unique index badges_person_key on public.badges (client_id, person_id) where archived_at is null;
select public.foundation_protect_table('public.badges');

create table public.scans (
  id            uuid primary key default gen_random_uuid(),
  client_id     uuid not null references public.clients (id),
  station_id    uuid not null references public.stations (id),
  key_id        uuid not null references public.station_keys (id),
  badge_code    text not null,
  person_id     uuid references public.users (id),
  work_order_id uuid references public.work_orders (id),
  action        text not null check (action in ('start', 'stop')),
  scanned_at    timestamptz not null,
  -- The clock, not the transaction's start: scans within one call stay in order.
  received_at   timestamptz not null default clock_timestamp(),
  -- [{kind: cert | crew | clock, text, hidden?}]; hidden is the words without the certification name.
  warnings      jsonb not null default '[]' check (jsonb_typeof(warnings) = 'array'),
  result        text not null check (result in ('ok', 'unknown_badge', 'unknown_work_order', 'not_allowed'))
);
create index scans_key_time_idx on public.scans (key_id, received_at);
create index scans_work_order_idx on public.scans (client_id, work_order_id, scanned_at);
create index scans_person_idx on public.scans (client_id, person_id, work_order_id, scanned_at);
select public.foundation_protect_table('public.scans');

-- Scans are add-only, for everyone (our side too).
create function public.stations_scans_add_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Scans can''t be changed or removed.' using errcode = '42501';
end
$$;
-- Row by row, so it meets only rows the caller can see (the wall sweep's update of another
-- business's rows changes nothing and raises nothing); truncate is refused outright.
create trigger stations_scans_add_only before update or delete on public.scans
  for each row execute function public.stations_scans_add_only();
create trigger stations_scans_no_truncate before truncate on public.scans
  for each statement execute function public.stations_scans_add_only();
revoke execute on function public.stations_scans_add_only() from public, anon, authenticated, service_role;

-- Writes: only through the functions below (they run as the owner). Any other writer is refused,
-- row by row, so the row rules still decide first: another business's rows just aren't there.
create function public.stations_writes_through_functions()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'postgres' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;
  raise exception 'Stations, keys, badges and scans change only through the Stations screens.'
    using errcode = '42501';
end
$$;
revoke execute on function public.stations_writes_through_functions() from public, anon, authenticated, service_role;
create trigger stations_writes_through_functions before insert or update or delete on public.stations
  for each row execute function public.stations_writes_through_functions();
create trigger stations_writes_through_functions before insert or update or delete on public.station_keys
  for each row execute function public.stations_writes_through_functions();
create trigger stations_writes_through_functions before insert or update or delete on public.badges
  for each row execute function public.stations_writes_through_functions();
create trigger stations_writes_through_functions before insert on public.scans
  for each row execute function public.stations_writes_through_functions();

-- Reads, like every client table (the row rules keep each business to its own rows):
--   stations: everyone in the business. Badges: managers, and a person's own badge.
--   Keys: managers, never the hash (no app user can select key_hash).
--   Scans: a person's own, or all with the stations switch; never the warnings column (it can
--   name a certification), which only the views give, by who may see it.
-- Column rights: a column added to station_keys or scans later must be granted here too.
revoke all on public.stations, public.station_keys, public.badges, public.scans from anon, authenticated, service_role;
grant select, insert, update, delete on public.stations, public.badges to anon, authenticated;
grant select (id, client_id, station_id, label, last_used_at, revoked_at, revoked_by, refused_count,
              last_refused_at, created_by, created_at) on public.station_keys to anon, authenticated;
grant insert, update, delete on public.station_keys to anon, authenticated;
grant select (id, client_id, station_id, key_id, person_id, badge_code, work_order_id, action, scanned_at,
              received_at, result) on public.scans to anon, authenticated;
grant insert, update, delete on public.scans to anon, authenticated;
grant select on public.stations, public.station_keys, public.badges, public.scans to service_role;

create policy stations_managers_read on public.station_keys as restrictive for select
  using (public.foundation_caller_can('stations') or current_user = 'service_role');
create policy stations_managers_or_own on public.badges as restrictive for select
  using (person_id = auth.uid() or public.foundation_caller_can('stations') or current_user = 'service_role');
create policy stations_own_or_managers on public.scans as restrictive for select
  using (person_id = auth.uid() or public.foundation_caller_can('stations') or current_user = 'service_role');

-- ---------------------------------------------------------------------------------------------
-- 2. Helpers
-- ---------------------------------------------------------------------------------------------

-- The stored form of a device key. Migrations and the seed only.
create function public.stations_key_hash(device_key text)
returns text
language sql
immutable
set search_path = ''
as $$
  select encode(extensions.digest(device_key, 'sha256'), 'hex')
$$;
revoke execute on function public.stations_key_hash(text) from public, anon, authenticated, service_role;

-- Every manager's function starts here: the add-on on, then the person allowed.
create function public.stations_check_manager()
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or not public.foundation_module_is_on('stations') then
    raise exception 'Stations isn''t turned on for your business.' using errcode = '42501';
  end if;
  if not public.foundation_caller_can('stations') then
    raise exception 'You can''t manage stations. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  return me;
end
$$;
revoke execute on function public.stations_check_manager() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. Managing stations, keys and badges
-- ---------------------------------------------------------------------------------------------

create function public.stations_add_station(name text, place text, kind text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.stations_check_manager();
  n  text := btrim(coalesce(stations_add_station.name, ''));
  p  text := nullif(btrim(coalesce(stations_add_station.place, '')), '');
  new_id uuid;
begin
  if char_length(n) not between 1 and 60 then
    raise exception 'A station''s name is 1 to 60 characters.' using errcode = '23514';
  end if;
  if char_length(p) > 60 then
    raise exception 'A station''s place is 60 characters at most.' using errcode = '23514';
  end if;
  if stations_add_station.kind is null or stations_add_station.kind not in ('scan_point', 'kiosk') then
    raise exception 'A station is a scan point or a kiosk.' using errcode = '23514';
  end if;
  if exists (select 1 from public.stations s where s.client_id = me and lower(s.name) = lower(n)) then
    raise exception 'There''s already a station called %.', n using errcode = '23505';
  end if;
  insert into public.stations (client_id, name, place, kind)
  values (me, n, p, stations_add_station.kind)
  returning stations.id into new_id;
  return new_id;
end
$$;

create function public.stations_archive_station(station_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.stations_check_manager();
begin
  update public.stations s set archived_at = coalesce(s.archived_at, now()), updated_at = now()
  where s.id = stations_archive_station.station_id and s.client_id = me;
  if not found then
    raise exception 'There is no such station.' using errcode = 'P0002';
  end if;
end
$$;

-- The key is returned here, once, and never stored: only its hash is.
create function public.stations_make_key(station_id uuid, label text)
returns table (key_id uuid, device_key text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.stations_check_manager();
  s  public.stations;
  l  text := nullif(btrim(coalesce(stations_make_key.label, '')), '');
  k  text := 'hbs_st_' || encode(extensions.gen_random_bytes(20), 'hex');
  new_id uuid;
begin
  select * into s from public.stations x where x.id = stations_make_key.station_id and x.client_id = me;
  if not found then
    raise exception 'There is no such station.' using errcode = 'P0002';
  end if;
  if s.archived_at is not null then
    raise exception 'That station is archived.' using errcode = '23514';
  end if;
  if char_length(l) > 60 then
    raise exception 'A key''s label is 60 characters at most.' using errcode = '23514';
  end if;
  insert into public.station_keys (client_id, station_id, key_hash, label)
  values (me, s.id, public.stations_key_hash(k), l)
  returning station_keys.id into new_id;
  return query select new_id, k;
end
$$;

create function public.stations_revoke_key(key_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.stations_check_manager();
  k  public.station_keys;
begin
  select * into k from public.station_keys x where x.id = stations_revoke_key.key_id and x.client_id = me;
  if not found then
    raise exception 'There is no such key.' using errcode = 'P0002';
  end if;
  if k.revoked_at is not null then
    raise exception 'That key is already revoked.' using errcode = '23514';
  end if;
  update public.station_keys x set revoked_at = now(), revoked_by = auth.uid() where x.id = k.id;
end
$$;

-- Gives a person their badge code. A new code for the same person archives the old badge.
create function public.stations_set_badge(person_id uuid, code text)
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
    update public.badges b set archived_at = now() where b.id = cur.id;
  end if;
  insert into public.badges (client_id, person_id, code) values (me, stations_set_badge.person_id, c)
  returning badges.id into new_id;
  return new_id;
end
$$;

create function public.stations_archive_badge(badge_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.stations_check_manager();
begin
  update public.badges b set archived_at = coalesce(b.archived_at, now())
  where b.id = stations_archive_badge.badge_id and b.client_id = me;
  if not found then
    raise exception 'There is no such badge.' using errcode = 'P0002';
  end if;
end
$$;

revoke execute on function public.stations_add_station(text, text, text) from public, anon;
revoke execute on function public.stations_archive_station(uuid) from public, anon;
revoke execute on function public.stations_make_key(uuid, text) from public, anon;
revoke execute on function public.stations_revoke_key(uuid) from public, anon;
revoke execute on function public.stations_set_badge(uuid, text) from public, anon;
revoke execute on function public.stations_archive_badge(uuid) from public, anon;
grant execute on function public.stations_add_station(text, text, text) to authenticated;
grant execute on function public.stations_archive_station(uuid) to authenticated;
grant execute on function public.stations_make_key(uuid, text) to authenticated;
grant execute on function public.stations_revoke_key(uuid) to authenticated;
grant execute on function public.stations_set_badge(uuid, text) to authenticated;
grant execute on function public.stations_archive_badge(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. The scan: a device key's only call
-- ---------------------------------------------------------------------------------------------

-- Answers {result, message, first_name, warnings[]} for a kept row; {result, message} when no row
-- is added (bad_key, off, too_many). Nothing else is ever in the answer.
create function public.stations_scan(key text, badge text, work_order text, action text, scanned_at timestamptz)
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

  if when_at is null or abs(extract(epoch from (when_at - got))) > 24 * 3600 then
    when_at := got;
    warns := warns || jsonb_build_object('kind', 'clock', 'text', 'Device clock wrong; the office''s time was used.');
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

revoke execute on function public.stations_scan(text, text, text, text, timestamptz) from public;
grant execute on function public.stations_scan(text, text, text, text, timestamptz) to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. The reads
-- ---------------------------------------------------------------------------------------------

-- Every scan of the signed-in person's business that they may see: their own, or all of them with
-- the stations switch. A certification's name only for an admin, the person, or the certifications
-- switch. Runs as its owner, pinned to the business.
create view public.stations_scans_v1 with (security_barrier = true) as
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
  and (s.person_id = auth.uid() or public.foundation_caller_can('stations'));

-- jobs' Work order page: one work order's scans, newest first (filter on work_order_id).
create view public.stations_work_order_scans_v1 with (security_barrier = true) as
select v.* from public.stations_scans_v1 v
where v.work_order_id is not null
order by v.scanned_at desc, v.received_at desc;

-- The live board: who is started on what right now (their last good scan there is a start).
create view public.stations_live_v1 with (security_barrier = true) as
select l.client_id, l.person_id, l.person_name, l.work_order_id, l.work_order_code, l.station_id,
       l.station_name, l.scanned_at as started_at, l.warnings
from (
  select distinct on (v.person_id, v.work_order_id) v.*
  from public.stations_scans_v1 v
  where v.result = 'ok'
  order by v.person_id, v.work_order_id, v.scanned_at desc, v.received_at desc
) l
where l.action = 'start';

revoke all on public.stations_scans_v1, public.stations_work_order_scans_v1, public.stations_live_v1
  from public, anon, authenticated, service_role;
grant select on public.stations_scans_v1, public.stations_work_order_scans_v1, public.stations_live_v1
  to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Setup step (docs/CONTRACTS.md §9)
-- ---------------------------------------------------------------------------------------------

create function public.stations_setup_status()
returns table (done boolean, missing text[])
language sql
stable
security definer
set search_path = ''
as $$
  select d, case when d then '{}'::text[] else array['Add a station and give people badges first.'] end
  from (
    select exists (select 1 from public.stations s join public.station_keys k on k.station_id = s.id
                   where s.client_id = me.id and s.archived_at is null and k.revoked_at is null)
           and exists (select 1 from public.badges b where b.client_id = me.id and b.archived_at is null) as d
    from (select public.foundation_current_client_id() as id) me
    where me.id is not null
  ) x
$$;
revoke execute on function public.stations_setup_status() from public, anon;
grant execute on function public.stations_setup_status() to authenticated, service_role;

select public.foundation_register_setup_step('stations', 'Stations', false, array['foundation', 'people'],
                                             '/m/stations', true);

insert into public.module_versions (module, version) values ('stations', '0.1.0')
on conflict (module) do update set version = excluded.version, updated_at = now();
