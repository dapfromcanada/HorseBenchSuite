-- customers: a job out on a tech's tablet (jobs' Phase 2 status checked_out, migration
-- 20261209300000_jobs_phase2.sql) is still open work, so it counts in the Customers list's
-- "Open jobs". Before this, a job dropped out of the count while it was out and came back after a
-- recall. Same view, same columns; only the statuses counted change (jobs' mail, 2026-12-07).
--
-- Open = status open, scheduled or checked_out. Done and cancelled are history only.

create or replace view public.customers_open_jobs_v1 with (security_invoker = true) as
  select j.customer_id, count(*) as open_jobs
  from public.jobs_job_v1 j
  where j.status in ('open', 'scheduled', 'checked_out')
  group by j.customer_id;

revoke all on public.customers_open_jobs_v1 from public, anon;
grant select on public.customers_open_jobs_v1 to authenticated, service_role;

comment on view public.customers_open_jobs_v1 is
  'customers: open jobs (status open, scheduled or checked_out) per customer, from jobs_job_v1; own business only.';