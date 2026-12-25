-- Derek, 2026-12-24 (outside audit D1 and D5; DECISIONS): certifications warn, never block.
--
-- D1 A work order that needs a certification and has nobody on it was silent. Now it warns:
--    "Warning: Nobody on this work order holds X on <day>.", and while it has no day yet,
--    "Warning: Nobody on this work order holds X.". Not outside or client work orders: nobody can
--    stand on one (scheduling_work_order_people_rules), so that warning could never be cleared.
-- D5 A person's certification problem is personal. "Warning: Jordan Price can't do this job on ..."
--    is now only for an admin, the person themself, and people with the certifications permission
--    (foundation_caller_can('certifications'); an admin always has it). Everyone else gets the
--    unnamed sentence in its place, so the warning never disappears.
--    "<name> isn't an active member of this business." is about membership, not a certification:
--    it goes to those same people and to whoever may change the schedule (they have to replace the
--    person), and no longer to every tech.
--
-- Changes (same names, arguments and columns):
--   scheduling_work_order_warnings   as above. Still '{}' for a done or cancelled work order.
--   scheduling_assignment_v1, _v2    problems: office people now also need the certifications
--                                    permission. A tech who has the permission still sees only
--                                    their own here: these views read as the viewer, and people's
--                                    row rule (people_own_only) hides other people's rows from a
--                                    tech, which would come out as a false "missing".
-- Adds (add-only):
--   scheduling_work_order_cert_warnings(work_order_id, on_day, show_all) text[]
--                                    the check itself, for any day and any status, for our side
--                                    only (jobs' Mark done and check-in keep its answer: the day the
--                                    work was done, show_all true = every name). Own business only.
--   module_versions scheduling 0.9.0
-- D3 needed no change here: all eight functions that change the schedule already refuse an agent
-- first (scheduling_caller_can_change, scheduling_caller_can_cancel); cert_privacy.sql now checks
-- that against the database's own list.

create function public.scheduling_work_order_cert_warnings(work_order_id uuid, on_day date, show_all boolean)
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
begin
  if me is null then
    return '{}';
  end if;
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
  if gone > 0 and on_day is not null
     and (show_all or public.foundation_caller_can('certifications') or public.foundation_caller_can('schedule')) then
    select array_agg(format('Warning: %s isn''t an active member of this business.', u.full_name) order by u.full_name)
      into out
    from public.work_order_people p join public.users u on u.id = p.user_id
    where p.work_order_id = w.id and u.status <> 'active';
  end if;
  if cardinality(kinds) = 0 then
    return out;
  end if;

  -- No day yet: only "nobody on it" can be said; a person is checked against a day.
  if on_day is null then
    if people > 0 then
      return out;
    end if;
    select coalesce(array_agg(k.name order by k.name), '{}') into nobody
    from public.certification_kinds k where k.id = any (kinds);
    return out || format('Warning: Nobody on this work order holds %s.', public.scheduling_and_list(nobody));
  end if;

  -- One person: what they're missing, by name, for those who may know it.
  if people = 1 then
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
  -- one active on it holds, valid that day. Names no one.
  select coalesce(array_agg(k.name order by k.name), '{}') into nobody
  from unnest(kinds) as kid
  join public.certification_kinds k on k.id = kid
  where not exists (
    select 1 from public.work_order_people p join public.users u on u.id = p.user_id
    where p.work_order_id = w.id and u.status = 'active'
      and not exists (select 1 from public.scheduling_cert_problems(p.user_id, array[kid], on_day)));
  if cardinality(nobody) > 0 then
    out := out || format('Warning: Nobody on this work order holds %s on %s.',
                         public.scheduling_and_list(nobody), public.scheduling_date_words(on_day));
  end if;
  return out;
end
$$;

revoke execute on function public.scheduling_work_order_cert_warnings(uuid, date, boolean)
  from public, anon, authenticated, service_role;

-- The live warnings, for the screens: an open or scheduled work order, on its own day, showing the
-- viewer only the names they may see.
create or replace function public.scheduling_work_order_warnings(work_order_id uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  w   public.work_orders;
  day date;
begin
  if me is null then
    return '{}';
  end if;
  select * into w from public.work_orders x where x.id = scheduling_work_order_warnings.work_order_id and x.client_id = me;
  if not found or w.status not in ('open', 'scheduled') then
    return '{}';
  end if;
  day := w.work_on;
  if w.number = 1 then
    select a.work_on into day from public.assignments a where a.job_id = w.job_id and a.client_id = me;
    day := coalesce(day, w.work_on);
  end if;
  return public.scheduling_work_order_cert_warnings(w.id, day, false);
end
$$;
create or replace view public.scheduling_assignment_v1 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id
  from public.assignments a
  cross join lateral (
    select j.number, j.status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id
    from public.jobs_job_v1 j
    where j.id = a.job_id
    offset 0) j
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_person_name_v1 u on u.user_id = a.user_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled')
      and ((select current_user) not in ('anon', 'authenticated') or ((select public.foundation_caller_is_office())
               and (select public.foundation_caller_can('certifications')))
           or a.user_id = (select auth.uid()))) pr on true
  where a.client_id = (select public.foundation_current_client_id());

create or replace view public.scheduling_assignment_v2 with (security_invoker = true) as
  select a.job_id, a.user_id, u.full_name as person_name, a.work_on, a.start_time, a.expected_minutes,
         coalesce(pr.problems, '{}'::text[]) as problems,
         j.number as job_number, j.status as job_status, j.job_type_id, j.job_type_name,
         t.usual_labour_minutes, j.customer_id, j.site_id,
         co.job_id is not null as checked_out, co.user_id as checked_out_by, co.person_name as checked_out_by_name
  from public.assignments a
  cross join lateral (
    select j.number, j.status, j.job_type_id, j.job_type_name, j.customer_id, j.site_id
    from public.jobs_job_v1 j
    where j.id = a.job_id
    offset 0) j
  join public.jobs_job_type_v1 t on t.id = j.job_type_id
  left join public.foundation_person_name_v1 u on u.user_id = a.user_id
  left join public.jobs_checkout_v1 co on co.job_id = a.job_id
  left join lateral (
    select array_agg(p.message order by p.problem <> 'not_active', p.kind_name) as problems
    from public.scheduling_cert_problems(a.user_id, t.required_kind_ids, a.work_on) p
    where j.status in ('open', 'scheduled', 'checked_out')
      and ((select current_user) not in ('anon', 'authenticated') or ((select public.foundation_caller_is_office())
               and (select public.foundation_caller_can('certifications')))
           or a.user_id = (select auth.uid()))) pr on true
  where a.client_id = (select public.foundation_current_client_id());

update public.module_versions set version = '0.9.0', updated_at = now() where module = 'scheduling';
