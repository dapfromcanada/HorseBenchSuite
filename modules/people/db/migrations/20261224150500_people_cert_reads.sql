-- Reading other people's certifications needs the certifications permission (Derek, 2026-12-24,
-- outside audit D5: they are personal, "HR and boss"). An admin always has it; everyone reads
-- their own. Until now any office person read everyone's, with the permission off too, and a tech
-- with it on could record someone's certification but not see it.
--
-- No default changes: with no switches set, office and admin read everyone's and a tech their own,
-- as before.
--
-- 1. people_own_only asks foundation_caller_can('certifications') instead of "is this person office".
--    people_certification_v1 (security invoker) follows it. Changing or removing a row you can't
--    read matches nothing and says nothing, as for a tech since C3; the row triggers are unchanged.
-- 2. people_missing_certifications: same name, arguments and answers, still with the caller's row
--    rules: about someone whose rows you can't read it says "missing", never "certified". A tech
--    with the permission can't read other people's users rows (that stays own or office), so the
--    active check would call everyone "not active"; people_person_is_active answers it for them.
--    For a yes or no without the reason, another module asks from inside its own security definer
--    function, checks who is asking first, and never lets the caller choose the kinds.
-- 3. Version 0.7.0.

alter policy people_own_only on public.person_certifications
  using ((select public.foundation_caller_can('certifications')) or user_id = (select auth.uid()));

-- Only for someone with the permission, and only their own business; anyone else gets false.
create function public.people_person_is_active(user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.foundation_caller_can('certifications')
     and exists (select 1 from public.users u
                 where u.id = people_person_is_active.user_id
                   and u.client_id = public.foundation_current_client_id()
                   and u.status = 'active')
$$;

revoke execute on function public.people_person_is_active(uuid) from public, anon;
grant execute on function public.people_person_is_active(uuid) to authenticated, service_role;

-- As in 20261207100000_people_phase1.sql, with the second half of the active check added.
create or replace function public.people_missing_certifications(user_id uuid, kind_ids uuid[], on_day date)
returns table (kind_id uuid, kind_name text, problem text, expires_on date)
language plpgsql
stable
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
  who uuid := people_missing_certifications.user_id;
  work_day date := people_missing_certifications.on_day;
  wanted uuid[] := people_missing_certifications.kind_ids;
begin
  if me is null then
    raise exception 'Sign in to check certifications.' using errcode = '42501';
  end if;
  if work_day is null then
    raise exception 'A day is needed to check certifications.' using errcode = '22004';
  end if;
  if wanted is null or array_position(wanted, null) is not null then
    raise exception 'The certifications to check are needed (an empty list means none).' using errcode = '22004';
  end if;

  if not exists (select 1 from public.users u
                 where u.id = who and u.client_id = me and u.status = 'active')
     and not public.people_person_is_active(who) then
    return query select null::uuid, null::text, 'not_active'::text, null::date;
    return;
  end if;

  return query
    select w.k, ck.name, p.problem, pc.expires_on
    from (select distinct x as k from unnest(wanted) x) w
    left join public.certification_kinds ck on ck.id = w.k and ck.client_id = me
    left join public.person_certifications pc
      on pc.kind_id = w.k and pc.user_id = who and pc.client_id = me
    cross join lateral (select case
        when ck.id is null then 'missing'
        when ck.archived_at is not null then 'archived'
        when pc.id is null then 'missing'
        when work_day < pc.issued_on then 'not_yet_valid'
        when pc.expires_on is not null and work_day > pc.expires_on then 'expired'
      end as problem) p
    where p.problem is not null
    order by ck.name nulls last, w.k;
end
$$;

update public.module_versions set version = '0.7.0', updated_at = now() where module = 'people';