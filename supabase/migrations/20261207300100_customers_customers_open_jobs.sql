-- customers: open jobs per customer, for the Customers list's "open jobs" column
-- (modules/customers/SPEC.md "Screens"). Read from jobs' view jobs_job_v1 (docs/DEPENDENCIES.md),
-- so it runs after jobs' migration (20261207300000_jobs_phase1.sql).
--
-- Open = status open or scheduled: work still to do. Done and cancelled jobs are history only.
-- security_invoker: it reads as the person asking, so jobs' and customers' row rules (the wall)
-- apply. Other businesses' jobs are never counted. A customer with no open jobs has no row; the
-- screen shows 0.

create view public.customers_open_jobs_v1 with (security_invoker = true) as
  select j.customer_id, count(*) as open_jobs
  from public.jobs_job_v1 j
  where j.status in ('open', 'scheduled')
  group by j.customer_id;

revoke all on public.customers_open_jobs_v1 from public, anon;
grant select on public.customers_open_jobs_v1 to authenticated, service_role;

comment on view public.customers_open_jobs_v1 is
  'customers: open jobs (status open or scheduled) per customer, from jobs_job_v1; own business only.';
