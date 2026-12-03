-- No side door for the sign-in email (Derek, 2026-12-02; outside audit A1; audit finding #31).
--
-- Why: a signed-in person could ask Supabase Auth to change their own email
-- (auth.updateUser({ email }), PUT /auth/v1/user). Measured on the local stack: HTTP 200, and
-- Auth wrote the new address to auth.users.email_change (with email_change_token_new and
-- _current) and mailed confirmation links. Once confirmed, the sign-in email would no longer
-- match users.email or the directory, and someone who got into an account could move it to
-- their own address.
--
-- How: Auth keeps a person's own request in auth.users.email_change until it is confirmed.
-- Our side's Auth admin change (admin.updateUserById) sets auth.users.email directly and leaves
-- email_change empty. Both run as the same database login (supabase_auth_admin), so the role
-- can't tell them apart; the column can. This trigger refuses any write that puts a new value in
-- email_change. Auth then answers the person with an error and nothing is saved.
--
-- Why not config: supabase/config.jsonc has no setting that turns off a user's own email
-- change; double_confirm_changes only adds a second confirmation [inference: none found in
-- the config or its comments].
--
-- Risk: if a future Supabase Auth stops using email_change for this (e.g. a new table), the
-- trigger would no longer fire. modules/foundation/tests/test_email_side_door.py tests it
-- through the real Auth API, so an upgrade that breaks it fails that test.

create function public.foundation_refuse_own_email_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if coalesce(new.email_change, '') <> ''
     and new.email_change is distinct from old.email_change then
    raise exception 'Only HorseBenchSuite can change this.' using errcode = '42501';
  end if;
  return new;
end
$$;

revoke execute on function public.foundation_refuse_own_email_change()
  from public, anon, authenticated, service_role;

create trigger foundation_refuse_own_email_change
  before update of email_change on auth.users
  for each row execute function public.foundation_refuse_own_email_change();

-- A change asked for before this migration could still be confirmed from its email link:
-- clear any that are pending (none on a fresh database).
update auth.users
set email_change = '', email_change_token_new = '', email_change_token_current = '',
    email_change_confirm_status = 0
where coalesce(email_change, '') <> '';
