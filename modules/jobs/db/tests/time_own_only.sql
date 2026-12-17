-- A tech reads only their own time entries (Derek, 2026-12-12: "Jobs yes, time own only").
-- Admin and office read the whole business's time; jobs, notes and photos stay readable to the
-- whole business; another business reads none. Checked by table and through jobs_field_work_v1,
-- the one view that shows time. Seed facts (shell's field-work seed): Grand River has time from
-- Marcus (2 entries) and Sofia (1), notes from the business; Other Shop has time of its own.
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- What is there, counted as our side.
create temp table facts as select
  (select count(*) from public.job_time_entries where client_id = 'd1000000-0000-4000-8000-000000000000') as gr_time,
  (select count(*) from public.job_time_entries where user_id = 'd1000000-0000-4000-8000-000000000003') as marcus_time,
  (select count(*) from public.job_time_entries where user_id = 'd1000000-0000-4000-8000-000000000005') as tom_time,
  (select count(*) from public.job_notes where client_id = 'd1000000-0000-4000-8000-000000000000') as gr_notes,
  (select count(*) from public.job_photos where client_id = 'd1000000-0000-4000-8000-000000000000') as gr_photos,
  (select count(*) from public.job_time_entries where client_id = 'd2000000-0000-4000-8000-000000000000') as other_time;
grant select on facts to public;

select ok((select marcus_time from facts) > 0, 'the seed has time for Marcus');
select ok((select gr_time from facts) > (select marcus_time from facts), 'and for someone else in Grand River');
select is((select tom_time from facts), 0::bigint, 'and none for Tom');
select ok((select gr_notes from facts) > 0, 'the seed has Grand River notes');
select ok((select other_time from facts) > 0, 'the seed has Other Shop time');

-- Marcus, a tech: his own time only; every note and photo; every job.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is((select count(*) from public.job_time_entries), (select marcus_time from facts),
          'Marcus reads only his own time entries');
select is((select count(*) from public.job_time_entries where user_id <> 'd1000000-0000-4000-8000-000000000003'), 0::bigint,
          'Marcus reads no one else''s time');
select is((select count(*) from public.jobs_field_work_v1 where kind = 'time'), (select marcus_time from facts),
          'through jobs_field_work_v1: only his own time');
select is((select count(*) from public.jobs_field_work_v1 where kind = 'note'), (select gr_notes from facts),
          'through jobs_field_work_v1: every note in the business');
select is((select count(*) from public.jobs_field_work_v1 where kind = 'photo'), (select gr_photos from facts),
          'through jobs_field_work_v1: every photo in the business');
select is((select count(*) from public.job_notes), (select gr_notes from facts), 'Marcus reads every note');
select ok((select count(*) from public.jobs) > 300, 'Marcus reads every job');
select pg_temp.sign_out();

-- Tom, a tech with no time: none.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.job_time_entries), 0::bigint, 'Tom reads no time entries');
select is((select count(*) from public.jobs_field_work_v1 where kind = 'time'), 0::bigint, 'nor through the view');
select is((select count(*) from public.job_notes), (select gr_notes from facts), 'Tom reads every note');
select pg_temp.sign_out();

-- Priya (office) and Dana (admin): all of the business's time.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.job_time_entries), (select gr_time from facts), 'Priya reads all the business''s time');
select is((select count(*) from public.jobs_field_work_v1 where kind = 'time'), (select gr_time from facts),
          'and through the view');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select count(*) from public.job_time_entries), (select gr_time from facts), 'Dana reads all the business''s time');
select pg_temp.sign_out();

-- Other Shop's owner and tech: none of Grand River's.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from public.job_time_entries where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Other Shop''s owner reads none of Grand River''s time');
select is((select count(*) from public.job_time_entries), (select other_time from facts), 'and all of their own');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select is((select count(*) from public.job_time_entries where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Other Shop''s tech reads none of Grand River''s time');
select pg_temp.sign_out();

select * from finish();
rollback;
