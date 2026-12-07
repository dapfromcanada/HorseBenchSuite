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

-- Grand River's job ids by number (read as postgres).
-- The shop's own date (Grand River's time zone), as the seed counts its days; not current_date (UTC).
create temp table shop_day as select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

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
select throws_ok(pg_temp.new_job(', status, done_on, labour_minutes', ', ''done'', pg_temp.shop_today(), 60'),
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
select throws_ok(format('update public.jobs set status = %L, done_on = pg_temp.shop_today(), labour_minutes = 30 where id = %L', 'done', pg_temp.job(1349)),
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
    select c.client_id, 9001, c.id, s.id, t.id, 'Loaded done', 'done', pg_temp.shop_today() - 10, 95, 'Loaded.',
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
    select c.client_id, 9003, c.id, s.id, t.id, 'Odd status', 'paused'
    from public.customers c join public.customer_sites s on s.customer_id = c.id
    join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
    where c.name = 'Cambridge Conveyor Co.'$$,
  '23514', null, 'a status that isn''t open, scheduled, checked_out, done or cancelled is refused');
select ok((select count(*) from public.jobs where status = 'scheduled') > 0
          and (select count(*) from public.jobs where status = 'done') > 0,
          'the fake shop has scheduled and done jobs loaded');

select * from finish();
rollback;
