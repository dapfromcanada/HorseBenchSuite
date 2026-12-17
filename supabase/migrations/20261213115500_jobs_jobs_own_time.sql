-- A tech reads only their own time entries (Derek, 2026-12-12: "Jobs yes, time own only";
-- office and admin still read everyone's). Jobs, notes and photos stay readable to the whole
-- business.
--
-- Foundation's foundation_client_read lets anyone in the business read every row of
-- job_time_entries; row rules that allow are OR'd, so this one is restrictive (AND'd on top), like
-- jobs_own_packets: an app user reads a time entry only if it is theirs or they are office or
-- admin (foundation's one office check). It narrows reads only; writes stay with jobs' security
-- definer functions (jobs_check_in), which run as the owner, and so do their sums (the 24-hour
-- check, the job's time worked).
--
-- Through security_invoker the same rule covers jobs_field_work_v1's time rows. Money reads the
-- job's time worked from jobs.labour_minutes (jobs_job_v1), not this table, so the invoice draft
-- is unchanged.

create policy jobs_own_time on public.job_time_entries
  as restrictive
  for select
  to anon, authenticated
  using (user_id = (select auth.uid()) or (select public.foundation_caller_is_office()));
