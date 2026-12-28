-- scheduling, explore #3 (Derek, 2026-12-28): an office person with "Assign people" off still sees
-- the whole shop schedule, read only. Only the right to change it goes, not the view.
--
-- The rows were hidden by the screen, not here. But one warning went with the switch: "Warning: Jordan
-- Price isn't an active member of this business." was told to people with 'schedule' or
-- 'certifications', so an office person with both off lost it. Now it goes to the office whatever
-- the switches say. It names no certification. Techs get what they got before.
--
-- Changes (same name, arguments and rights; one line differs from 20261227120000):
--   scheduling_work_order_cert_warnings
--   module_versions scheduling 0.9.4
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
     and (show_all or public.foundation_caller_can('certifications') or public.foundation_caller_can('schedule')
          or public.foundation_caller_is_office()) then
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

update public.module_versions set version = '0.9.4', updated_at = now() where module = 'scheduling';
