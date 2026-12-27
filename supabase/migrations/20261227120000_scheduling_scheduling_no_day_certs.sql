-- scheduling, explore pass Phase 5 #4 and #12 (overseer, 2026-12-27).
--
-- #4  A work order with no day yet lost every certification warning as soon as anyone was put on it,
--     whatever they held (job 1347 WO 1 with Jordan). Now, with no day, everyone active on it is
--     checked as of today (the shop's own): "Warning: Nobody on this work order holds
--     Forklift." names what none of them holds, and no one by name. Someone on it who was turned
--     off is named with no day too, to the same people as before.
-- #12 The overlap warning's words: "Sofia Reyes is also on Job 1347 · WO 2 from 9:00 AM to 11:00 AM."
--     (was "WO 1347-2 from 9:00 to 11:00").
--
-- Changes (same names, arguments and rights; with a day, the certification check is as it was):
--   scheduling_work_order_cert_warnings, scheduling_work_order_overlaps
--   module_versions scheduling 0.9.3

create or replace function public.scheduling_work_order_cert_warnings(work_order_id uuid, on_day date, show_all boolean)
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me      uuid := public.foundation_current_client_id();
  viewer  uuid := auth.uid();
  w       public.work_orders;
  kinds   uuid[];
  gone    integer;
  people  integer;
  one_id  uuid;
  one_nm  text;
  s       text;
  out     text[] := '{}';
  nobody  text[];
  check_day date;
begin
  if me is null then
    return '{}';
  end if;
  -- No day yet: a certification counts when it's good today.
  check_day := coalesce(on_day, public.foundation_client_today(me));
  select * into w from public.work_orders x
  where x.id = scheduling_work_order_cert_warnings.work_order_id and x.client_id = me;
  if not found or w.kind <> 'ours' then
    return '{}';
  end if;
  select coalesce(array_agg(c.kind_id order by c.kind_id), '{}') into kinds
  from public.work_order_certifications c where c.work_order_id = w.id;

  select count(*) filter (where u.status <> 'active'), count(*) filter (where u.status = 'active'),
         (min(p.user_id::text) filter (where u.status = 'active'))::uuid
    into gone, people, one_id
  from public.work_order_people p join public.users u on u.id = p.user_id
  where p.work_order_id = w.id;

  -- Anyone on it who isn't active any more is named first.
  if gone > 0
     and (show_all or public.foundation_caller_can('certifications') or public.foundation_caller_can('schedule')) then
    select array_agg(format('Warning: %s isn''t an active member of this business.', u.full_name) order by u.full_name)
      into out
    from public.work_order_people p join public.users u on u.id = p.user_id
    where p.work_order_id = w.id and u.status <> 'active';
  end if;
  if cardinality(kinds) = 0 then
    return out;
  end if;

  -- One person: what they're missing, by name, for those who may know it. Its sentence
  -- says the day, so with no day the unnamed one below is used.
  if people = 1 and on_day is not null then
    select u.full_name into one_nm from public.users u where u.id = one_id;
    s := public.scheduling_cert_sentence(one_nm, one_id, kinds, on_day);
    if s is null then
      return out;
    end if;
    if show_all or one_id = viewer or public.foundation_caller_can('certifications') then
      return out || ('Warning: ' || s);
    end if;
  end if;

  -- Nobody, several, or one whose problem isn't this viewer's to see: the certifications that no
  -- one active on it holds, valid that day (today while it has no day). Names no one.
  select coalesce(array_agg(k.name order by k.name), '{}') into nobody
  from unnest(kinds) as kid
  join public.certification_kinds k on k.id = kid
  where not exists (
    select 1 from public.work_order_people p join public.users u on u.id = p.user_id
    where p.work_order_id = w.id and u.status = 'active'
      and not exists (select 1 from public.scheduling_cert_problems(p.user_id, array[kid], check_day)));
  if cardinality(nobody) > 0 then
    out := out || format('Warning: Nobody on this work order holds %s%s.', public.scheduling_and_list(nobody),
                         coalesce(' on ' || public.scheduling_date_words(on_day), ''));
  end if;
  return out;
end
$$;

create or replace function public.scheduling_work_order_overlaps(work_order_id uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  -- Called once per row of scheduling_work_order_v1, so it starts from this one work order and
  -- reads only the other work orders of the people on it (by key), never the whole business.
  with me as (
    select public.foundation_current_client_id() as client_id
  ), this as (
    select w.id, t.day, t.day + t.starts as from_at, t.day + t.starts + make_interval(mins => t.minutes) as to_at
    from public.work_orders w
    cross join me
    left join public.assignments a on w.number = 1 and a.job_id = w.job_id and a.client_id = w.client_id
    cross join lateral (
      select case when w.number = 1 and a.job_id is not null then a.work_on else w.work_on end as day,
             case when w.number = 1 and a.job_id is not null then a.start_time else w.start_time end as starts,
             case when w.number = 1 and a.job_id is not null then a.expected_minutes else w.expected_minutes end as minutes) t
    where w.id = scheduling_work_order_overlaps.work_order_id
      and w.client_id = me.client_id
      and w.status not in ('done', 'cancelled')
      and t.day is not null and t.starts is not null and t.minutes is not null
  ), other as (
    select p.user_id, w.id, w.number, j.number as job_number, o.day,
           o.day + o.starts as from_at, o.day + o.starts + make_interval(mins => o.minutes) as to_at
    from this
    join public.work_order_people p on p.work_order_id = this.id
    join public.work_order_people q on q.user_id = p.user_id and q.work_order_id <> this.id
    join public.work_orders w on w.id = q.work_order_id
    cross join me
    join public.jobs j on j.id = w.job_id
    left join public.assignments a on w.number = 1 and a.job_id = w.job_id and a.client_id = w.client_id
    cross join lateral (
      select case when w.number = 1 and a.job_id is not null then a.work_on else w.work_on end as day,
             case when w.number = 1 and a.job_id is not null then a.start_time else w.start_time end as starts,
             case when w.number = 1 and a.job_id is not null then a.expected_minutes else w.expected_minutes end as minutes) o
    where w.client_id = me.client_id
      and w.status not in ('done', 'cancelled')
      and o.day is not null and o.starts is not null and o.minutes is not null
  )
  select coalesce(array_agg(format('%s is also on Job %s · WO %s from %s to %s.', u.full_name, o.job_number, o.number,
                                   to_char(o.from_at, 'FMHH12:MI AM'), to_char(o.to_at, 'FMHH12:MI AM'))
                            order by u.full_name, o.job_number, o.number, u.id), '{}')
  from this t
  join other o on o.day = t.day and t.from_at < o.to_at and o.from_at < t.to_at
  join public.users u on u.id = o.user_id
$$;

update public.module_versions set version = '0.9.3', updated_at = now() where module = 'scheduling';
