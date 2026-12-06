-- foundation_client_today(): today's date in the business's own time zone (finding #54).
--
-- The database's current_date is UTC; screens show the shop's date (clients.time_zone). From
-- 7 PM to midnight in Toronto they are a day apart. Every rule about "today" (past days, certs
-- valid on the day, done dates) uses this, never current_date, so a cert can't pass or fail a
-- day early in the evening.
--
--   foundation_client_today()            the signed-in person's business. Refused (42501) when
--                                        there is none: anonymous, no users row, disabled, or
--                                        a business that isn't active. Our side (no signed-in
--                                        person) is refused (22023): it must name the business.
--   foundation_client_today(client_id)   the named business. App users: their own only (42501
--                                        for another). Our side (service key, postgres): any
--                                        business. Unknown or null: P0002. Use this one in
--                                        triggers, with new.client_id: it works for both.
--
-- Security invoker: app users read their own clients row through the row rules; our side
-- reads every row.

create function public.foundation_client_today(client_id uuid)
returns date
language plpgsql
stable
set search_path = ''
as $$
declare
  zone text;
begin
  if not public.foundation_is_our_side() then
    if public.foundation_current_client_id() is null then
      raise exception 'Sign in to your business first.' using errcode = '42501';
    end if;
    if client_id is distinct from public.foundation_current_client_id() then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;

  select c.time_zone into zone from public.clients c where c.id = foundation_client_today.client_id;
  if zone is null then
    raise exception 'There is no such business.' using errcode = 'P0002';
  end if;
  return (now() at time zone zone)::date;
end $$;

create function public.foundation_client_today()
returns date
language plpgsql
stable
set search_path = ''
as $$
begin
  if public.foundation_is_our_side() then
    raise exception 'Our side has no business of its own: use foundation_client_today(client_id).'
      using errcode = '22023';
  end if;
  return public.foundation_client_today(public.foundation_current_client_id());
end $$;

-- Supabase's default privileges already grant execute to anon, authenticated and service_role;
-- said here so the intent is on record. anon gets the "Sign in" message, not a bare error.
grant execute on function public.foundation_client_today() to anon, authenticated, service_role;
grant execute on function public.foundation_client_today(uuid) to anon, authenticated, service_role;

-- A new offered function: foundation 0.2.0 (docs/CONTRACTS.md: versions bumped by migrations).
update public.module_versions set version = '0.2.0', updated_at = now() where module = 'foundation';
