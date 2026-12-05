-- Job status (modules/jobs/SPEC.md "Tests": Status), the slice (g) part: status and done details
-- change only through jobs' functions; cancel moves open -> cancelled; done and cancelled jobs
-- never change; our side (the seed loader) can still load jobs with their real statuses.
-- Not here yet (slice h, needs scheduling): jobs_mark_scheduled / _unscheduled ("open ->
-- scheduled only with an assignment"), jobs_mark_done and its checks (certified on the day,
-- "Schedule this job before marking it done.", time worked, done date, who marks done).
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- UNTIL THE SEED HAS THEM: the fake shop's job types (supabase/seed/data/job_types.json, all 10,
-- same values) and a few of its jobs (data/jobs.json, same values: Grand River 1001, 1061, 1341,
-- 1349, 1355, 1360; Other Shop 1001, 1004, 1005), added only when the seed has none. Loading a
-- job with its number moves that business's next number past it (Grand River 1361, Other Shop
-- 1006), as the full seed will. Description: "<job type>: <machine>" (jobs.json has none).
-- Remove this block once shell's seed loads job_types.json and jobs.json.
do $seed$
declare
  gr uuid := 'd1000000-0000-4000-8000-000000000000';
  os uuid := 'd2000000-0000-4000-8000-000000000000';
begin
  if not exists (select 1 from public.job_types) then
    insert into public.job_types (client_id, name, usual_labour_minutes) values
      (gr, 'Hydraulic pump rebuild', 210), (gr, 'CNC turned part', 180), (gr, 'CNC milled part', 180),
      (gr, 'Manual machining', 120), (gr, 'Weld repair', 150), (gr, 'Conveyor belt replacement', 240),
      (gr, 'Bearing replacement', 120), (gr, 'Equipment move', 90), (gr, 'Inspection', 60),
      (os, 'General repair', 120);
    insert into public.job_type_certifications (client_id, job_type_id, kind_id)
    select t.client_id, t.id, k.id
    from (values ('Hydraulic pump rebuild', 'Hydraulics repair'), ('Hydraulic pump rebuild', 'Lockout/tagout'),
                 ('CNC turned part', 'CNC lathe'), ('CNC milled part', 'CNC mill'),
                 ('Manual machining', 'Manual machining'), ('Weld repair', 'Welding'),
                 ('Conveyor belt replacement', 'Lockout/tagout'), ('Bearing replacement', 'Lockout/tagout'),
                 ('Equipment move', 'Forklift')) r (type_name, kind_name)
    join public.job_types t on t.client_id = gr and t.name = r.type_name
    join public.certification_kinds k on k.client_id = gr and k.name = r.kind_name;
  end if;
  if not exists (select 1 from public.jobs) then
    insert into public.jobs (client_id, number, customer_id, site_id, equipment_id, job_type_id, description,
                             status, created_at, done_on, labour_minutes, done_note, cancel_reason, done_by)
    select r.client_id, r.number, c.id, s.id, e.id, t.id, t.name || ': ' || e.name,
           r.status, now() + make_interval(days => r.created_day),
           current_date + r.done_day, case when r.status = 'done' then r.labour_minutes end,
           case when r.status = 'done' then r.note end, case when r.status = 'cancelled' then r.note end,
           case when r.status = 'done' then r.assigned end
    from (values
      (gr, 1001, 'Brant Valley Pumps', 'Pump shop', 'Pump test stand', 'Hydraulic pump rebuild', 'done', -365, -360, 300, 'Work finished and tested.', 'd1000000-0000-4000-8000-000000000005'::uuid),
      (gr, 1061, 'Brant Valley Pumps', 'Pump shop', 'Gear pump GP-7', 'Conveyor belt replacement', 'cancelled', -294, null, 0, 'Cancelled by the customer.', null),
      (gr, 1341, 'Cambridge Conveyor Co.', 'Plant 1', 'Roller conveyor R-12', 'Manual machining', 'open', -22, null, 0, 'Waiting to be scheduled.', null),
      (gr, 1349, 'Fergus Feed & Grain', 'Elevator', 'Bucket elevator', 'Inspection', 'scheduled', -16, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000007'),
      (gr, 1355, 'Paris Plains Dairy', 'Main barn', 'Milk pump #2', 'Equipment move', 'scheduled', -5, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000006'),
      (gr, 1360, 'Fergus Feed & Grain', 'Elevator', 'Bucket elevator', 'Bearing replacement', 'scheduled', -2, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000004'),
      (os, 1001, 'Sample Farms Ltd.', 'Yard', 'Water pump', 'General repair', 'done', -120, -118, 120, 'Work finished and tested.', 'd2000000-0000-4000-8000-000000000002'),
      (os, 1004, 'Sample Farms Ltd.', 'Yard', 'Grain auger', 'General repair', 'scheduled', -3, null, 0, 'Scheduled.', 'd2000000-0000-4000-8000-000000000002'),
      (os, 1005, 'Sample Farms Ltd.', 'Yard', 'Water pump', 'General repair', 'open', -1, null, 0, 'Waiting to be scheduled.', null)
    ) r (client_id, number, customer, site, machine, job_type, status, created_day, done_day, labour_minutes, note, assigned)
    join public.customers c on c.client_id = r.client_id and c.name = r.customer
    join public.customer_sites s on s.customer_id = c.id and s.name = r.site
    join public.customer_equipment e on e.site_id = s.id and e.name = r.machine
    join public.job_types t on t.client_id = r.client_id and t.name = r.job_type
    order by r.client_id, r.number;
  end if;
end
$seed$;

-- Grand River's job ids by number (read as postgres).
create temp table gr_jobs as
  select number, id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000';
grant select on gr_jobs to public;
create function pg_temp.job(n integer) returns uuid language sql as $$ select id from gr_jobs where number = n $$;

-- A new job the Job form's way, plus extra columns, as text for throws_ok.
create function pg_temp.new_job(extra_cols text, extra_vals text) returns text language sql as $$
  select format(
    'insert into public.jobs (customer_id, site_id, job_type_id, description%s)
     select c.id, s.id, t.id, %L%s from public.customers c
     join public.customer_sites s on s.customer_id = c.id join public.job_types t on t.name = %L
     where c.name = %L', extra_cols, 'Status test', extra_vals, 'Inspection', 'Cambridge Conveyor Co.')
$$;

-- ---------------------------------------------------------------- status only through functions

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');  -- Dana, admin
select lives_ok(pg_temp.new_job(', status', ', ''open'''), 'a new job may say status open (the default)');
select throws_ok(pg_temp.new_job(', status', ', ''scheduled'''),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'a new job can''t start scheduled');
select throws_ok(pg_temp.new_job(', status, done_on, labour_minutes', ', ''done'', current_date, 60'),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'a new job can''t start done');
select throws_ok(pg_temp.new_job(', status', ', ''cancelled'''),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'a new job can''t start cancelled');
select throws_ok(pg_temp.new_job(', done_by', ', ''d1000000-0000-4000-8000-000000000003'''),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'a new job can''t name who did it');
select throws_ok(pg_temp.new_job(', cancel_reason', ', ''Because'''),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'a new job can''t carry a cancel reason');

select throws_ok(format('update public.jobs set status = %L where id = %L', 'scheduled', pg_temp.job(1341)),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'open -> scheduled by editing is refused');
select throws_ok(format('update public.jobs set status = %L where id = %L', 'cancelled', pg_temp.job(1341)),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'open -> cancelled by editing is refused');
select throws_ok(format('update public.jobs set status = %L where id = %L', 'open', pg_temp.job(1349)),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'scheduled -> open by editing is refused');
select throws_ok(format('update public.jobs set status = %L, done_on = current_date, labour_minutes = 30 where id = %L', 'done', pg_temp.job(1349)),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'scheduled -> done by editing is refused');
select throws_ok(format('update public.jobs set done_by = %L where id = %L', 'd1000000-0000-4000-8000-000000000003', pg_temp.job(1349)),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'setting done_by by editing is refused');
select throws_ok(format('update public.jobs set labour_minutes = 30 where id = %L', pg_temp.job(1341)),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'setting the time worked by editing is refused');
select is((select status from public.jobs where id = pg_temp.job(1341)), 'open', 'job 1341 is still open');

-- ---------------------------------------------------------------- cancel

select lives_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.job(1341), '  Customer fixed it themselves  '),
                'the admin cancels open job 1341');
select results_eq(format('select status, cancel_reason from public.jobs where id = %L', pg_temp.job(1341)),
                  $$values ('cancelled'::text, 'Customer fixed it themselves'::text)$$,
                  'job 1341 is cancelled, with the reason trimmed');
select throws_ok(format('select public.jobs_cancel(%L, null)', pg_temp.job(1341)),
                 '23514', 'This job is cancelled and can''t be changed.', 'cancelling it again is refused');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'After cancel', pg_temp.job(1341)),
                 '23514', 'This job is cancelled and can''t be changed.', 'a cancelled job can''t be edited');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'Old cancel', pg_temp.job(1061)),
                 '23514', 'This job is cancelled and can''t be changed.', 'nor can the seed''s cancelled job 1061');
select throws_ok(format('select public.jobs_cancel(%L, null)', pg_temp.job(1349)),
                 '23514', 'Take this job off the schedule before cancelling it.', 'a scheduled job isn''t cancelled here (scheduling does it)');
select is((select status from public.jobs where id = pg_temp.job(1349)), 'scheduled', 'job 1349 is still scheduled');
select throws_ok(format('select public.jobs_cancel(%L, null)', gen_random_uuid()),
                 '42501', 'This record belongs to another business.', 'a job id that isn''t ours is refused');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select lives_ok(pg_temp.new_job('', ''), 'Priya adds a job');
select lives_ok($$select public.jobs_cancel((select id from public.jobs where description = 'Status test' and status = 'open' limit 1), null)$$,
                'office staff can cancel too, with no reason');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- done is final

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'After done', pg_temp.job(1001)),
                 '23514', 'This job is done and can''t be changed.', 'a done job can''t be edited');
select throws_ok(format('select public.jobs_cancel(%L, null)', pg_temp.job(1001)),
                 '23514', 'This job is done and can''t be changed.', 'a done job can''t be cancelled');
select pg_temp.sign_out();
select throws_ok(format('update public.jobs set done_note = %L where id = %L', 'Our side', pg_temp.job(1001)),
                 '23514', 'This job is done and can''t be changed.', 'not even by our side');

-- ---------------------------------------------------------------- our side loads real statuses

select lives_ok(
  $$insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description, status,
                             done_on, labour_minutes, done_note, done_by)
    select c.client_id, 9001, c.id, s.id, t.id, 'Loaded done', 'done', current_date - 10, 95, 'Loaded.',
           'd1000000-0000-4000-8000-000000000003'
    from public.customers c join public.customer_sites s on s.customer_id = c.id
    join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
    where c.name = 'Cambridge Conveyor Co.'$$,
  'the seed loader (postgres) loads a done job with its number, done date and time worked');
select is((select next_number from public.job_numbers where client_id = 'd1000000-0000-4000-8000-000000000000'), 9002,
          'loading job 9001 moves the next number past it');
select throws_ok(
  $$insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description, status)
    select c.client_id, 9002, c.id, s.id, t.id, 'Done with no date', 'done'
    from public.customers c join public.customer_sites s on s.customer_id = c.id
    join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
    where c.name = 'Cambridge Conveyor Co.'$$,
  '23514', null, 'a done job with no done date or time worked is refused, even for our side');
select throws_ok(
  $$insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description, status)
    select c.client_id, 9003, c.id, s.id, t.id, 'Odd status', 'checked_out'
    from public.customers c join public.customer_sites s on s.customer_id = c.id
    join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
    where c.name = 'Cambridge Conveyor Co.'$$,
  '23514', null, 'a status that isn''t open, scheduled, done or cancelled is refused');
select ok((select count(*) from public.jobs where status = 'scheduled') > 0
          and (select count(*) from public.jobs where status = 'done') > 0,
          'the fake shop has scheduled and done jobs loaded');

select * from finish();
rollback;
