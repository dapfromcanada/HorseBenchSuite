-- A scan station may add scans for its own business (slice 6.2; stations SPEC, Constraints: "Each
-- device has its own key that can only add scan records, through one database function"; overseer
-- 2026-12-31).
--
-- Why: a station sends its device key and isn't signed in, so foundation_client_id_guard refused its
-- scan row ("This record belongs to another business."), even though stations_scan had checked the
-- key. Found by stations' simulator.
--
-- What: stations_scan checks the key (hash, not revoked, station not archived, business active,
-- add-on on) and the rate limit, and only then names the key's business with
-- foundation_write_for_device(). The guard takes one row for it, only if all of these hold:
--   nobody is signed in; the row is for exactly the business named; it is a new row in public.scans;
--   one of our own functions writes it (current_user postgres), not the caller; it is the same call
--   that named it, and the first such row.
-- Everything else the guard refused, it still refuses. No other table, change or move is opened.
--
-- Also: foundation 0.17.0.

-- Names the business a station writes for: for this one call (statement_timestamp() is the same all
-- through one call from the API, and different in the next), and in this transaction only. No API
-- role may run it; only a security definer function of ours can.
create function public.foundation_write_for_device(client_id uuid)
returns void
language sql
volatile
set search_path = ''
as $$
  select pg_catalog.set_config('foundation.device_write',
           foundation_write_for_device.client_id::text || ' ' || extract(epoch from pg_catalog.statement_timestamp())::text,
           true)
$$;
comment on function public.foundation_write_for_device(uuid) is
  'Only for stations_scan, after it has checked the device key and the rate limit: the client id guard then takes one new scans row for this business, in this call, when nobody is signed in.';
revoke execute on function public.foundation_write_for_device(uuid) from public, anon, authenticated, service_role;

-- As in 20261223050000, plus the device's one row.
create or replace function public.foundation_client_id_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  mine uuid := public.foundation_current_client_id();
  -- foundation_audit's own row (from inside a trigger) is the one exception: an admin who turns
  -- themself off has no business by the time it writes, and their change must still be logged.
  app  boolean := public.foundation_request_is_app()
                  and not (tg_table_schema = 'public' and tg_table_name = 'audit_log'
                           and pg_catalog.pg_trigger_depth() > 1);
begin
  if tg_op = 'INSERT' then
    if new.client_id is null then
      -- Empty when nobody is signed in: the NOT NULL rule then refuses the row.
      new.client_id := mine;
    elsif (app and mine is null) or (mine is not null and new.client_id <> mine) then
      -- A scan station whose key was checked (foundation_write_for_device). Every line must hold.
      if mine is null and auth.uid() is null
         and tg_table_schema = 'public' and tg_table_name = 'scans'
         and current_user = 'postgres'
         and coalesce(pg_catalog.current_setting('foundation.device_write', true)
                      = new.client_id::text || ' ' || extract(epoch from pg_catalog.statement_timestamp())::text, false)
      then
        -- One row only: the naming is used up.
        perform pg_catalog.set_config('foundation.device_write', '', true);
        return new;
      end if;
      raise warning 'SECURITY: refused a row for another business: user %, role %, table %.%, own client %, sent client %',
        coalesce(auth.uid()::text, 'none'), current_user, tg_table_schema, tg_table_name,
        coalesce(mine::text, 'none'), new.client_id;
      raise exception 'This record belongs to another business.'
        using errcode = '42501';
    end if;
  elsif tg_op = 'UPDATE' then
    if new.client_id is distinct from old.client_id then
      raise warning 'SECURITY: refused moving a row to another business: user %, role %, table %.%, from client % to %',
        coalesce(auth.uid()::text, 'none'), current_user, tg_table_schema, tg_table_name,
        old.client_id, coalesce(new.client_id::text, 'none');
      raise exception 'A record can''t be moved to another business.'
        using errcode = '42501';
    end if;
  end if;
  return new;
end
$$;

update public.module_versions set version = '0.17.0', updated_at = now() where module = 'foundation';
