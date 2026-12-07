-- jobs slice (j): the tablet's own check-outs and what became of them (agreed with shell by mail,
-- 2026-12-07). The offline store reads it at each sync to see that the office recalled a job, and
-- shows "Recalled by the office: <reason>". jobs_checkout_v1 shows only jobs that are out now, so
-- it can't say that.
--
-- Rows: only the signed-in person's own check-outs (user_id = auth.uid()), and only in their own
-- business (security_invoker: job_checkouts' row rules apply). recalled_on is the recall's date in
-- the shop's own time zone (foundation_client_v1), never the computer's or UTC's.

create view public.jobs_my_checkout_state_v1 with (security_invoker = true) as
  select c.id as checkout_id, c.job_id, c.state, c.recalled_at, c.recall_reason,
         (select (c.recalled_at at time zone f.time_zone)::date from public.foundation_client_v1 f) as recalled_on
  from public.job_checkouts c
  where c.user_id = (select auth.uid());

revoke all on public.jobs_my_checkout_state_v1 from public, anon, authenticated, service_role;
grant select on public.jobs_my_checkout_state_v1 to authenticated, service_role;
