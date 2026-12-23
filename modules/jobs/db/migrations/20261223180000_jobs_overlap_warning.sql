-- jobs, slice 5.9: carry scheduling's overlap warning (Derek approved 2026-12-23, "Approve all
-- three"; SPEC "Slice 5.9", oversight/SPEC_DRAFT_5_9_names_and_overlap.md). Warns, never blocks.
--
-- Changes (add-only):
--   jobs_work_order_warnings_v1: new kind 'overlap', one row per sentence of scheduling's
--     scheduling_work_order_overlaps(work_order_id) ("Sofia Duarte is also on WO 1347-2 from 9:00
--     to 11:00."; no "Warning: " in front), after the certification rows and before the planning
--     ones (position 500 + its place). Every other row exactly as before
--     (latest: 20261223170000_jobs_warnings_speed.sql).
--   jobs_packet_with_planning: the packet's warnings get the overlap sentences after the
--     certification ones and before the planning ones, the same order as the view. Documents and
--     everything else as before (latest: 20261221100000_jobs_planning.sql).
--   module_versions jobs 0.10.4
-- Scheduling's own scheduling_work_order_v1 reads overlaps itself and leaves kind 'overlap' out
-- of planning_warnings, so the schedule shows each one once.

create or replace view public.jobs_work_order_warnings_v1 with (security_invoker = true) as
  select w.id as work_order_id, w.job_id, w.number, x.kind, x.message, x.position
  from public.work_order_v1 w
  cross join lateral (
    select 'certification'::text as kind, regexp_replace(m.message, '^Warning: ', '') as message, m.position::integer
    from unnest(coalesce(public.scheduling_work_order_warnings(w.id), '{}'::text[])) with ordinality as m(message, position)
    union all
    select 'overlap'::text, m.message, 500 + m.position::integer
    from unnest(coalesce(public.scheduling_work_order_overlaps(w.id), '{}'::text[])) with ordinality as m(message, position)
  ) x
  union all
  select l.work_order_id, l.job_id, l.number,
         case l.grp when 1 then 'waits_for' when 2 then 'permit' when 3 then 'vendor' else 'to_buy' end,
         l.message,
         (1000 + row_number() over (partition by l.work_order_id order by l.grp, l.n1, l.n2))::integer
  from public.jobs_work_order_planning_lines_v1 l
  where l.shows;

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
                || to_jsonb(public.jobs_planning_warnings_for(jobs_packet_with_planning.work_order_id, true)))
$$;
revoke execute on function public.jobs_packet_with_planning(jsonb, uuid) from public, anon, authenticated, service_role;

insert into public.module_versions (module, version) values ('jobs', '0.10.4')
  on conflict (module) do update set version = excluded.version, updated_at = now();
