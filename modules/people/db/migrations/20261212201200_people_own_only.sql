-- A tech reads only their own certifications, in the database too (Derek, 2026-12-12, outside
-- audit C3: "Yes, own only"). Before this, the screens showed a tech only their own page and row,
-- but Tom could read everyone's person_certifications straight from the table.
--
-- One restrictive read rule on person_certifications, on top of foundation's own-business rule
-- (both must pass): the reader is office or admin (foundation_caller_is_office(), the one list),
-- or the row is their own. For app users only; our side reads past row rules as before.
--
-- What follows from it, on purpose:
--   people_certification_v1 (security invoker) gives a tech their own rows only.
--   people_missing_certifications (security invoker) asked by a tech about someone else finds
--   nothing held, so it answers "missing": never a wrong "certified". Office and admin get the
--   full answer, as before.
--   certification_kinds and people_settings stay readable by everyone in the business (a tech's
--   screen names the kinds; nothing personal in them).
-- Writes: only admin and office write, through people_check_app_writer() in the row triggers.
-- A tech changing or deleting someone else's row now matches no row (the read rule hides it):
-- nothing changes and no message comes back, the same as for another business's rows (the wall's
-- isolation test wants exactly that: 0 rows, no error). Their own row still gets "Only an admin or
-- office staff can change certifications." from the row trigger.

create policy people_own_only on public.person_certifications
  as restrictive
  for select
  to anon, authenticated
  using ((select public.foundation_caller_is_office()) or user_id = (select auth.uid()));

update public.module_versions set version = '0.2.0', updated_at = now() where module = 'people';
