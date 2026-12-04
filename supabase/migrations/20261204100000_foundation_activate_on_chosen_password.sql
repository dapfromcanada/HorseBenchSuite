-- Invited -> active on the person's password CHOICE, not only "empty -> set".
--
-- Why: the invite-user Edge Function now creates each sign-in with Supabase Auth's admin
-- "create user" (atomic: it fails if the email has ANY Auth user, so the function can never
-- re-send, change or delete someone else's sign-in; finding #40). That call stores a random
-- password hash nobody knows (measured: 60 characters, never empty), so the old condition
-- (coalesce(old,'') = '' and new <> '') never fired and invited people stayed `invited`.
--
-- Now: any update that changes encrypted_password to a different, non-empty value. Still not
-- last_sign_in_at or email_confirmed_at: following the invite link alone (or an email scanner
-- following it) changes neither the hash nor the status. Only `invited` rows change (the
-- function is unchanged), so disabled stays disabled and active stays active. People invited
-- the old way (empty hash: the create-client script, the seed) still activate as before.

create or replace trigger foundation_activate_invited_user
  after update of encrypted_password on auth.users
  for each row
  when (coalesce(new.encrypted_password, '') <> ''
        and new.encrypted_password is distinct from old.encrypted_password)
  execute function public.foundation_activate_invited_user();
