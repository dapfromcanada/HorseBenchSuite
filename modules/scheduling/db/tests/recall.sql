-- Recall and "out means frozen" (modules/scheduling/SPEC.md, Phase 2 "Tests").
--
-- The office recalls a job that is out on a tablet: back to scheduled, same person and day. A
-- tech is refused; a job that isn't out is refused; a reason is required. Move, take off and
-- cancel are refused while the job is out and allowed after the recall. A check-in that arrives
-- for the recalled check-out is saved as needs review and changes nothing (jobs' rule).
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.dana()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_jobs (name text primary key, id uuid);
grant all on t_jobs to public;
create function pg_temp.job(n text) returns uuid language sql as $$ select id from t_jobs where name = n $$;

-- A new open job of a type, the Job form's way (signed in as Dana); remembered by name.
create function pg_temp.new_job(n text, type_name text) returns void language plpgsql as $$
begin
  with j as (
    insert into public.jobs (customer_id, site_id, job_type_id, description)
    select c.id, s.id, t.id, 'Recall test: ' || n
    from public.customers c
    join public.customer_sites s on s.customer_id = c.id and s.name = 'Main barn'
    join public.job_types t on t.name = type_name
    where c.name = 'Paris Plains Dairy'
    returning id)
  insert into t_jobs select n, id from j;
end $$;

create function pg_temp.assign(job uuid, who uuid, d date) returns text language sql as $$
  select format('select public.scheduling_assign(job_id => %L, user_id => %L, work_on => %L, start_time => null, expected_minutes => null)',
                job, who, d)
$$;

-- The check-out row that is out for a job (jobs' view), read as postgres.
create function pg_temp.out_checkout(job uuid) returns uuid language sql as $$
  select c.id from public.job_checkouts c where c.job_id = job and c.state = 'out' $$;

-- The smallest check-in a tablet sends (jobs' jobs_check_in): done today, one time entry.
create function pg_temp.check_in(checkout uuid) returns text language sql as $$
  select format('select public.jobs_check_in(%L::jsonb)',
    jsonb_build_object(
      'id', gen_random_uuid(),
      'client_id', 'd1000000-0000-4000-8000-000000000000'::uuid,
      'user_id', pg_temp.tom(),
      'checkout_id', checkout,
      'done_on', pg_temp.today(),
      'time_entries', jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'work_on', pg_temp.today(), 'minutes', 90)),
      'notes', '[]'::jsonb,
      'photos', '[]'::jsonb))
$$;

create temp table t_checkout (id uuid);
grant all on t_checkout to public;

-- ---------------------------------------------------------------- setup: Tom takes a job out

select pg_temp.sign_in(pg_temp.dana());
select pg_temp.new_job('out', 'Hydraulic pump rebuild');
select pg_temp.new_job('sched', 'Inspection');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(pg_temp.assign(pg_temp.job('out'), pg_temp.tom(), pg_temp.today()), 'Tom is scheduled for today');
select lives_ok(pg_temp.assign(pg_temp.job('sched'), pg_temp.marcus(), pg_temp.today() + 1), 'Marcus is scheduled for tomorrow (not out)');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.tom());
select lives_ok(format('select public.jobs_check_out(%L, %L)', pg_temp.job('out'), 'tablet-tom-1'), 'Tom takes the job out on his tablet');
select pg_temp.sign_out();
insert into t_checkout select pg_temp.out_checkout(pg_temp.job('out'));
select isnt((select id from t_checkout), null, 'the check-out is out');
select is((select status from public.jobs where id = pg_temp.job('out')), 'checked_out', 'the job is checked out');

-- ---------------------------------------------------------------- the views: v1 unchanged (jobs reads it), v2 adds "out"

select columns_are('public', 'scheduling_assignment_v1',
  array['job_id', 'user_id', 'person_name', 'work_on', 'start_time', 'expected_minutes', 'problems',
        'job_number', 'job_status', 'job_type_id', 'job_type_name', 'usual_labour_minutes', 'customer_id', 'site_id'],
  'scheduling_assignment_v1 keeps exactly its Phase 1 columns');
select columns_are('public', 'scheduling_assignment_v2',
  array['job_id', 'user_id', 'person_name', 'work_on', 'start_time', 'expected_minutes', 'problems',
        'job_number', 'job_status', 'job_type_id', 'job_type_name', 'usual_labour_minutes', 'customer_id', 'site_id',
        'checked_out', 'checked_out_by', 'checked_out_by_name'],
  'scheduling_assignment_v2 is v1 plus checked_out, checked_out_by, checked_out_by_name');

select pg_temp.sign_in(pg_temp.priya());
select results_eq(
  format('select checked_out, checked_out_by, checked_out_by_name from public.scheduling_assignment_v2 where job_id = %L', pg_temp.job('out')),
  format('values (true, %L::uuid, %L::text)', pg_temp.tom(), 'Tom Kowalczyk'),
  'the view says it is out, on Tom''s tablet');
select results_eq(
  format('select checked_out, checked_out_by from public.scheduling_assignment_v2 where job_id = %L', pg_temp.job('sched')),
  $$values (false, null::uuid)$$, 'a job that isn''t out says so');

-- ---------------------------------------------------------------- out means frozen

select throws_ok(pg_temp.assign(pg_temp.job('out'), pg_temp.tom(), pg_temp.today() + 1), '23514',
  'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'moving it to another day is refused while out');
select throws_ok(pg_temp.assign(pg_temp.job('out'), pg_temp.marcus(), pg_temp.today()), '23514',
  'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'giving it to someone else is refused while out');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.job('out')), '23514',
  'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'taking it off the schedule is refused while out');
select throws_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.job('out'), 'No longer needed'), '23514',
  'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'cancelling it is refused while out');
select results_eq(format('select user_id, work_on from public.assignments where job_id = %L', pg_temp.job('out')),
  format('values (%L::uuid, %L::date)', pg_temp.tom(), pg_temp.today()), 'the assignment is unchanged');
select is((select status from public.jobs where id = pg_temp.job('out')), 'checked_out', 'still out');

-- ---------------------------------------------------------------- recall: who, what, why

select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.job('sched'), 'Customer called'), '23514',
  'This job isn''t out on a tablet.', 'a job that isn''t out can''t be recalled');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.job('out'), '   '), '23514',
  'Say why you''re recalling it.', 'a blank reason is refused');
select throws_ok(format('select public.scheduling_recall(%L, null)', pg_temp.job('out')), '23514',
  'Say why you''re recalling it.', 'no reason is refused');
select throws_ok(format('select public.scheduling_recall(%L, %L)', gen_random_uuid(), 'Why not'), '42501',
  'This record belongs to another business.', 'a job that isn''t ours is refused');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.tom());
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.job('out'), 'I want to'), '42501',
  'Only an admin or office staff can change the schedule.', 'a tech (even the one who has it) can''t recall');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.olive());
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.job('out'), 'Mine now'), '42501',
  'This record belongs to another business.', 'Other Shop''s admin can''t recall Grand River''s job');
select pg_temp.sign_out();
select is((select status from public.jobs where id = pg_temp.job('out')), 'checked_out', 'after every refusal: still out');

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.job('out'), '  Customer moved the visit  '),
  'the office recalls it, with a reason');
select is((select status from public.jobs where id = pg_temp.job('out')), 'scheduled', 'the job is scheduled again');
select results_eq(format('select user_id, work_on from public.assignments where job_id = %L', pg_temp.job('out')),
  format('values (%L::uuid, %L::date)', pg_temp.tom(), pg_temp.today()), 'same person and day');
select results_eq(
  format('select checked_out, checked_out_by from public.scheduling_assignment_v2 where job_id = %L', pg_temp.job('out')),
  $$values (false, null::uuid)$$, 'the view no longer says it is out');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.job('out'), 'Again'), '23514',
  'This job isn''t out on a tablet.', 'recalling it twice is refused');
select pg_temp.sign_out();
select results_eq(format('select state, recall_reason, recalled_by from public.job_checkouts where id = %L', (select id from t_checkout)),
  format('values (%L::text, %L::text, %L::uuid)', 'recalled', 'Customer moved the visit', pg_temp.priya()),
  'the check-out is recalled, with the reason and who');
select ok(exists (select 1 from public.audit_log where table_name = 'job_checkouts' and actor_user_id = pg_temp.priya()),
  'the recall is in the audit log, naming the office person');

-- ---------------------------------------------------------------- the tablet's work arrives after the recall

select pg_temp.sign_in(pg_temp.tom());
select lives_ok(pg_temp.check_in((select id from t_checkout)), 'Tom''s tablet syncs its work for the recalled check-out');
select pg_temp.sign_out();
select results_eq(format('select outcome from public.job_checkins where checkout_id = %L', (select id from t_checkout)),
  $$values ('needs_review'::text)$$, 'it is saved as needs review');
select ok((select bool_or(p like 'This job was recalled on %') from public.job_checkins c, unnest(c.problems) p
           where c.checkout_id = (select id from t_checkout)), 'and says it was recalled');
select is((select status from public.jobs where id = pg_temp.job('out')), 'scheduled', 'the job is not changed (not done)');
select is((select count(*) from public.job_time_entries where job_id = pg_temp.job('out')), 1::bigint, 'the time entry is kept, not lost');

-- ---------------------------------------------------------------- after the recall the schedule can change

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(pg_temp.assign(pg_temp.job('out'), pg_temp.tom(), pg_temp.today() + 1), 'move: allowed after the recall');
select lives_ok(format('select public.scheduling_unassign(%L)', pg_temp.job('out')), 'take off: allowed after the recall');
select is((select status from public.jobs where id = pg_temp.job('out')), 'open', 'the job is open');
select lives_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.job('out'), 'No longer needed'), 'cancel: allowed after the recall');
select is((select status from public.jobs where id = pg_temp.job('out')), 'cancelled', 'the job is cancelled');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- version

select is((select version from public.module_versions where module = 'scheduling'), '0.2.0', 'scheduling is version 0.2.0');

select * from finish();
rollback;
