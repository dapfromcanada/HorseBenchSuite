-- Explore #10 (overseer 2026-12-27): the tablet's packet says how many work orders its job has
-- (`work_orders_on_job`, not counting cancelled ones), so the tablet names the work order ("Finish
-- work order 1 of job 1347?") only on a job with more than one, and keeps "Finish job 1354?" on a
-- job with one. Set by jobs_packet_with_planning, so both check-outs carry it. Everything is rolled
-- back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- Grand River's jobs: one with the most work orders (not cancelled), one with exactly one.
create temp table t_jobs as
  select w.job_id, count(*) filter (where w.status <> 'cancelled') as n, min(w.id::text)::uuid as any_wo
  from public.work_orders w
  where w.client_id = 'd1000000-0000-4000-8000-000000000000'
  group by w.job_id;

select ok((select max(n) from t_jobs) > 1, 'the seed has a job with more than one work order');
select ok(exists (select 1 from t_jobs where n = 1), 'the seed has a job with one work order');

select is(
  (public.jobs_packet_with_planning('{}'::jsonb, (select any_wo from t_jobs order by n desc, job_id limit 1)) ->> 'work_orders_on_job')::int,
  (select max(n) from t_jobs)::int,
  'a work order''s packet counts the work orders on its job');

select is(
  (public.jobs_packet_with_planning('{}'::jsonb, (select any_wo from t_jobs where n = 1 order by job_id limit 1)) ->> 'work_orders_on_job')::int,
  1,
  'a job with one work order: 1');

-- A cancelled work order isn't counted.
create temp table t_cancel as
  select w.id, w.job_id from public.work_orders w
  join t_jobs j on j.job_id = w.job_id and j.n > 1
  where w.number > 1 and w.status in ('open', 'scheduled')
  order by j.n desc, w.job_id, w.number desc
  limit 1;
select ok(exists (select 1 from t_cancel), 'the seed has a later work order that can be cancelled');
update public.work_orders set status = 'cancelled' where id = (select id from t_cancel);
select is(
  (public.jobs_packet_with_planning('{}'::jsonb, (select w.id from public.work_orders w join t_cancel c on c.job_id = w.job_id where w.number = 1)) ->> 'work_orders_on_job')::int,
  (select n - 1 from t_jobs j join t_cancel c on c.job_id = j.job_id)::int,
  'a cancelled work order is left out of the count');

-- Everything the packet had before is kept.
select is(
  public.jobs_packet_with_planning('{"job_number": 1354, "warnings": []}'::jsonb, (select any_wo from t_jobs where n = 1 order by job_id limit 1)) -> 'job_number',
  '1354'::jsonb,
  'the rest of the packet is kept');

-- The screen tests that finish a job on the tablet with "Finish job" use these seed jobs: 1354
-- (jobs-field, jobs-explore, offline, screens) and 1355 (refusals). Each has one work order, so
-- their words stay. (1352 has two, the overlap example; no test finishes it on the tablet.)
select is(
  (select array_agg(j.number order by j.number) from public.jobs j
   where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number in (1354, 1355)
     and (select count(*) from public.work_orders w where w.job_id = j.id and w.status <> 'cancelled') = 1),
  array[1354, 1355],
  'seed jobs 1354 and 1355 have one work order each (the tablet keeps "Finish job" there)');

select is((select version from public.module_versions where module = 'jobs'), '0.10.10', 'version: jobs 0.10.10 (booked before the work order it waits for ends, explore #16)');

select * from finish();
rollback;
