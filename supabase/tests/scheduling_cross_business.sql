-- Another business's real rows (outside audit Phase 4, T8): every scheduling writer refuses a job
-- of another business, using the seed's real Other Shop jobs and a real Grand River job, not a
-- made-up id. Each direction: Grand River's office against Other Shop's jobs, and Other Shop's
-- admin against Grand River's. After each refusal nothing changed: status, assignment, reason.
-- (rules.sql, recall.sql and certs.sql keep their unknown-id tests; those prove "not found".)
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

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.otto()   returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000002'::uuid $$;

-- The rows used, looked up once as postgres (the seed's own rows):
--   os_out: Other Shop job 1004 (out on Otto's tablet, with its assignment; the seed's field work);
--   os_open: Other Shop job 1005 (open);
--   gr_sched: Grand River's lowest-numbered scheduled job that isn't out on a tablet.
create temp table t_rows (name text primary key, id uuid);
grant select on t_rows to public;
insert into t_rows
select 'os_out', id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' and number = 1004
union all
select 'os_open', id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' and number = 1005
union all
(select 'gr_sched', id from public.jobs
 where client_id = 'd1000000-0000-4000-8000-000000000000' and status = 'scheduled'
 order by number limit 1);
create function pg_temp.r(n text) returns uuid language sql as $$ select id from t_rows where name = n $$;

-- What each row looks like now; compared after every refusal.
create temp table t_before as
select t.name, j.status, j.cancel_reason, a.user_id, a.work_on, a.start_time, a.expected_minutes
from t_rows t join public.jobs j on j.id = t.id left join public.assignments a on a.job_id = t.id;
grant select on t_before to public;
create function pg_temp.now_rows() returns table (name text, status text, cancel_reason text, user_id uuid,
                                                  work_on date, start_time time, expected_minutes integer)
language sql as $$
  select t.name, j.status::text, j.cancel_reason, a.user_id, a.work_on, a.start_time, a.expected_minutes
  from t_rows t join public.jobs j on j.id = t.id left join public.assignments a on a.job_id = t.id
$$;

-- ---------------------------------------------------------------- the rows are real

select is((select count(*) from t_rows where id is not null), 3::bigint, 'the three seed jobs are there');
select is((select status::text from t_before where name = 'os_out'), 'checked_out', 'Other Shop 1004 is out on a tablet');
select ok((select user_id from t_before where name = 'os_out') is not null, 'Other Shop 1004 has an assignment');
select is((select status::text from t_before where name = 'os_open'), 'open', 'Other Shop 1005 is open');
select ok((select user_id from t_before where name = 'gr_sched') is not null, 'Grand River''s scheduled job has an assignment');

-- ---------------------------------------------------------------- Grand River's office, Other Shop's jobs

select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.r('os_out'), 'Not ours'), '42501',
  'This record belongs to another business.', 'cancel: Other Shop''s job out on a tablet (1004) is refused');
select throws_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.r('os_open'), 'Not ours'), '42501',
  'This record belongs to another business.', 'cancel: Other Shop''s open job (1005) is refused');
select throws_ok(format('select public.scheduling_recall(%L, %L)', pg_temp.r('os_out'), 'Not ours'), '42501',
  'This record belongs to another business.', 'recall: Other Shop''s job out on a tablet (1004) is refused');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.r('os_out')), '42501',
  'This record belongs to another business.', 'take off: Other Shop''s job (1004) is refused');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.r('os_out'), pg_temp.aaron(), pg_temp.today() + 1), '42501',
  'This record belongs to another business.', 'move: Other Shop''s job (1004) to Grand River''s person is refused');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.r('os_open'), pg_temp.otto(), pg_temp.today() + 1), '42501',
  'This record belongs to another business.', 'assign: Other Shop''s job (1005) to its own person is refused');
select is_empty(format('select 1 from public.scheduling_assignment_v2 where job_id in (%L, %L)', pg_temp.r('os_out'), pg_temp.r('os_open')),
  'Grand River''s office doesn''t see Other Shop''s schedule');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Other Shop's admin, Grand River's job

select pg_temp.sign_in(pg_temp.olive());
select throws_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.r('gr_sched'), 'Not ours'), '42501',
  'This record belongs to another business.', 'cancel: Other Shop''s admin can''t cancel Grand River''s scheduled job');
select throws_ok(format('select public.scheduling_unassign(%L)', pg_temp.r('gr_sched')), '42501',
  'This record belongs to another business.', 'take off: Other Shop''s admin can''t take Grand River''s job off');
select throws_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.r('gr_sched'), pg_temp.otto(), pg_temp.today() + 1), '42501',
  'This record belongs to another business.', 'move: Other Shop''s admin can''t move Grand River''s job to Otto');
select is_empty(format('select 1 from public.scheduling_assignment_v2 where job_id = %L', pg_temp.r('gr_sched')),
  'Other Shop''s admin doesn''t see Grand River''s schedule');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- nothing changed

select results_eq('select name, status::text, cancel_reason, user_id, work_on, start_time, expected_minutes from pg_temp.now_rows() order by name',
                  'select name, status::text, cancel_reason, user_id, work_on, start_time, expected_minutes from t_before order by name',
  'after every refusal: status, cancel reason and assignment of all three jobs are as they were');

-- The refused calls still work for the job's own business (so the refusal above is the business, not the job).
select pg_temp.sign_in(pg_temp.olive());
select lives_ok(format('select public.scheduling_cancel_job(%L, %L)', pg_temp.r('os_open'), 'Own job, own shop'),
  'Other Shop''s admin cancels its own open job 1005');
select pg_temp.sign_out();
select is((select status::text from public.jobs where id = pg_temp.r('os_open')), 'cancelled', 'and 1005 is cancelled');

select * from finish();
rollback;
