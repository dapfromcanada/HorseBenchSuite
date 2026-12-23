-- The overage claim (backoffice's request 2026-12-23, overseer approved): two runs of the overage
-- email must never send the same row. Backoffice claims rows with foundation_claim_overages(p_limit)
-- through PostgREST with the service key, emails each one, then sets emailed_at as before.
--
-- 1. foundation_plan_overages.email_claimed_at: when a run claimed the row. Empty when written.
--    The service key may set it (and emailed_at, as before); app users still get nothing.
-- 2. foundation_claim_overages(p_limit): claims up to p_limit unsent rows, oldest first, that are
--    unclaimed or whose claim is older than 10 minutes (a send that failed is tried again), stamps
--    them and returns them. FOR UPDATE SKIP LOCKED: a second claim running at the same moment
--    skips the rows the first one holds instead of waiting and then taking them too.
--    p_limit 1 to 500, else 22023 "Claim between 1 and 500 rows." Service key only. Security
--    invoker: it can do only what the service key can.
--
-- Also: foundation 0.14.1.

alter table public.foundation_plan_overages add column email_claimed_at timestamptz;

comment on column public.foundation_plan_overages.email_claimed_at is
  'When a backoffice run claimed the row to email it (foundation_claim_overages). A claim older than 10 minutes may be taken again.';

grant update (email_claimed_at) on public.foundation_plan_overages to service_role;

create function public.foundation_claim_overages(p_limit integer)
returns setof public.foundation_plan_overages
language plpgsql
volatile
set search_path = ''
as $$
begin
  if p_limit is null or p_limit < 1 or p_limit > 500 then
    raise exception 'Claim between 1 and 500 rows.' using errcode = '22023';
  end if;
  return query
    with claimed as (
      update public.foundation_plan_overages o
         set email_claimed_at = now()
       where o.id in (
         select x.id from public.foundation_plan_overages x
          where x.emailed_at is null
            and (x.email_claimed_at is null or x.email_claimed_at < now() - interval '10 minutes')
          order by x.at, x.id
          limit p_limit
          for update skip locked)
      returning o.*)
    select c.* from claimed c order by c.at, c.id;
end
$$;

revoke execute on function public.foundation_claim_overages(integer) from public, anon, authenticated;
grant execute on function public.foundation_claim_overages(integer) to service_role;

comment on function public.foundation_claim_overages(integer) is
  'Service key only. Claims up to p_limit (1-500) unsent overage rows, oldest first, unclaimed or claimed over 10 minutes ago; stamps email_claimed_at and returns them.';

update public.module_versions set version = '0.14.1', updated_at = now() where module = 'foundation';
