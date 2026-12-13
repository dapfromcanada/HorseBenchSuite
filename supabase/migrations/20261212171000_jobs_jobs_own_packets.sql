-- A tech reads only their own tablet packets in the database (outside audit C3; Derek,
-- 2026-12-12: "Yes, own only"; office and admin still see everyone).
--
-- job_checkouts holds each check-out and its packet. Foundation's foundation_client_read lets
-- anyone in the business read every row; row rules that allow are OR'd together, so this one
-- is restrictive (AND'd on top): an app user reads a row only if it was checked out to them or
-- they are office or admin (foundation's one office check, no role list here). It narrows reads
-- only; writes stay with jobs' security definer functions, which run as the owner.
--
-- Through security_invoker the same rule covers jobs_checkout_v1 (scheduling's "who has it out")
-- and jobs_my_checkout_state_v1 (already own only).

create policy jobs_own_packets on public.job_checkouts
  as restrictive
  for select
  to anon, authenticated
  using (user_id = (select auth.uid()) or (select public.foundation_caller_is_office()));
