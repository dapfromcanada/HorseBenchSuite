-- foundation_my_status(): tells the app why a signed-in person sees nothing (audit finding #24).
--
-- Why: the row rules hide everything both from a disabled person and from everyone in a
-- business that isn't active, so the app can't tell which message to show ("This account is
-- turned off. Ask your admin." or "This business's account is not active. Contact
-- HorseBenchSuite."). This says only that, about the caller and their own business.
--
-- Returns, for the signed-in person:
--   'active'             may use the app (person active or invited, business active)
--   'disabled'           the person is turned off (checked first: it's about them)
--   'client_not_active'  their business is suspended or closed
--   null                 not signed in, or no users row
-- Security definer: it must read the caller's own users and clients rows past the row rules.

create function public.foundation_my_status()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
           when u.status = 'disabled' then 'disabled'
           when c.status <> 'active' then 'client_not_active'
           else 'active'
         end
  from public.users u
  join public.clients c on c.id = u.client_id
  where u.id = auth.uid()
$$;

revoke execute on function public.foundation_my_status() from public, anon;
grant execute on function public.foundation_my_status() to authenticated, service_role;
