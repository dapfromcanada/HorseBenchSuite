-- jobs, explore #10 (overseer 2026-12-27, approved words): the tablet's packet says how many work
-- orders its job has, so the tablet names the work order only where that helps. On job 1347 (three
-- work orders) Sofia finishing work order 1 was asked "Finish job 1347?" and told "Job 1347 was
-- checked in."; now "Finish work order 1 of job 1347?". A job with one work order keeps "Finish job
-- 1354?". Words only; nothing is refused or allowed that wasn't before.
--
-- Changes (add-only):
--   jobs_packet_with_planning: adds 'work_orders_on_job', the job's work orders that aren't
--     cancelled (work order 1 included). Documents and warnings exactly as before (latest:
--     20261223180000_jobs_overlap_warning.sql). Both check-outs (jobs_check_out,
--     jobs_check_out_work_order) go through it, so every new packet has it; a packet already on a
--     tablet doesn't, and the tablet then keeps its old words.
--   module_versions jobs 0.10.8

create or replace function public.jobs_packet_with_planning(packet jsonb, work_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jobs_packet_with_planning.packet
         || jsonb_build_object(
              'documents',
              coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'file_name', d.file_name,
                                                            'storage_path', d.storage_path, 'work_order_id', d.work_order_id)
                                         order by d.uploaded_at, d.id)
                        from public.work_orders w
                        join public.work_order_documents d
                          on d.job_id = w.job_id and (d.work_order_id is null or d.work_order_id = w.id)
                        where w.id = jobs_packet_with_planning.work_order_id), '[]'::jsonb),
              'warnings',
              coalesce(jobs_packet_with_planning.packet -> 'warnings', '[]'::jsonb)
                || to_jsonb(coalesce(public.scheduling_work_order_overlaps(jobs_packet_with_planning.work_order_id), '{}'::text[]))
                || to_jsonb(public.jobs_planning_warnings_for(jobs_packet_with_planning.work_order_id, true)),
              'work_orders_on_job',
              (select count(*) from public.work_orders o
               join public.work_orders w on w.job_id = o.job_id
               where w.id = jobs_packet_with_planning.work_order_id and o.status <> 'cancelled'))
$$;
revoke execute on function public.jobs_packet_with_planning(jsonb, uuid) from public, anon, authenticated, service_role;

insert into public.module_versions (module, version) values ('jobs', '0.10.8')
  on conflict (module) do update set version = excluded.version, updated_at = now();
