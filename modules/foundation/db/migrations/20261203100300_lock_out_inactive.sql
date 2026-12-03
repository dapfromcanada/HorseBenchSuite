-- A business that isn't active is locked out at the client wall (Derek, 2026-12-02; outside
-- audit A4).
--
-- Why: a suspended or closed business kept full use; the directory's status check only covers
-- hosted sign-in, not self-hosted mode or people already signed in.
--
-- How: foundation_current_client_id() also needs the business to be active. Every row rule
-- compares against it, so a suspended or closed business's people get no client: 0 rows from
-- every client table and every write refused, including sessions already open. Nothing is
-- deleted; setting the business active again gives everything back. Our side (service key,
-- postgres) bypasses the row rules and isn't affected.
-- Cost: one more primary-key lookup (clients.id), and the row rules call this once per
-- statement ((select ...) in each policy).

create or replace function public.foundation_current_client_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select u.client_id
  from public.users u
  join public.clients c on c.id = u.client_id
  where u.id = auth.uid()
    and u.status <> 'disabled'
    and c.status = 'active'
$$;
