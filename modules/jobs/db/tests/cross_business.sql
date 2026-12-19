-- Cross-business calls with real rows (Phase 4 audit T8): every jobs function, called on a real
-- job of the other business, is refused with foundation's wall sentence and changes nothing.
-- Older tests used a made-up id (marks.sql, status.sql); this file uses Other Shop's seeded jobs
-- (1005 open, 1004 out on Otto's tablet, its applied check-in) and Grand River's seeded jobs, in
-- both directions. Everything is rolled back.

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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

-- The real rows, found as our side.
create temp table r as select
  (select id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' and number = 1005) as os_open,
  (select id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' and number = 1004) as os_out,
  (select id from public.job_checkins where client_id = 'd2000000-0000-4000-8000-000000000000' order by id limit 1) as os_checkin,
  (select id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and status = 'open' order by number limit 1) as gr_open,
  (select id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' and status = 'scheduled' order by number limit 1) as gr_scheduled,
  (select j.id from public.jobs j where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.status = 'checked_out' order by number limit 1) as gr_out;
grant select on r to public;
create temp table before as select id, status, description, updated_at from public.jobs
  where id in (select unnest(array[os_open, os_out, gr_open, gr_scheduled, gr_out]) from r);
grant select on before to public;

select isnt((select os_open from r), null, 'Other Shop has job 1005 (open)');
select is((select status from public.jobs where id = (select os_out from r)), 'checked_out', 'Other Shop''s job 1004 is out');
select isnt((select os_checkin from r), null, 'Other Shop has a check-in');
select isnt((select gr_open from r), null, 'Grand River has an open job');
select isnt((select gr_scheduled from r), null, 'Grand River has a scheduled job');
select isnt((select gr_out from r), null, 'Grand River has a job out');

-- ---------------------------------------------------------------- Priya (Grand River office) on Other Shop's jobs

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', (select os_open from r)),
                 '42501', 'This record belongs to another business.', 'Priya: mark scheduled on Other Shop''s 1005 is refused');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', (select os_out from r)),
                 '42501', 'This record belongs to another business.', 'Priya: mark unscheduled on Other Shop''s 1004 is refused');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', (select os_open from r)),
                 '42501', 'This record belongs to another business.', 'Priya: mark unscheduled on Other Shop''s 1005 is refused');
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', (select os_out from r), 'Wrong shop'),
                 '42501', 'This record belongs to another business.', 'Priya: recall of Other Shop''s 1004 is refused');
select throws_ok(format('select public.jobs_cancel(%L, %L)', (select os_open from r), 'Wrong shop'),
                 '42501', 'This record belongs to another business.', 'Priya: cancel of Other Shop''s 1005 is refused');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', (select os_open from r), pg_temp.shop_today()),
                 '42501', 'This record belongs to another business.', 'Priya: mark done on Other Shop''s 1005 is refused');
select throws_ok(format('select public.jobs_check_out(%L, %L)', (select os_open from r), 'tab-x'),
                 '42501', 'This record belongs to another business.', 'Priya: check-out of Other Shop''s 1005 is refused');
select throws_ok(format('select public.jobs_review_field_work(%L, %L)', (select os_checkin from r), 'ok'),
                 '42501', 'This record belongs to another business.', 'Priya: reviewing Other Shop''s check-in is refused');
select is((select count(*) from public.jobs where id = (select os_open from r)), 0::bigint, 'Priya doesn''t even see 1005');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Olive (Other Shop admin) on Grand River's jobs

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', (select gr_open from r)),
                 '42501', 'This record belongs to another business.', 'Olive: mark scheduled on Grand River''s open job is refused');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', (select gr_scheduled from r)),
                 '42501', 'This record belongs to another business.', 'Olive: mark unscheduled on Grand River''s scheduled job is refused');
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', (select gr_out from r), 'Wrong shop'),
                 '42501', 'This record belongs to another business.', 'Olive: recall of Grand River''s out job is refused');
select throws_ok(format('select public.jobs_cancel(%L, %L)', (select gr_open from r), 'Wrong shop'),
                 '42501', 'This record belongs to another business.', 'Olive: cancel of Grand River''s open job is refused');
select pg_temp.sign_out();

-- Nothing changed, in either business.
select is((select count(*) from public.jobs j join before b on b.id = j.id
           where j.status is distinct from b.status or j.description is distinct from b.description
              or j.updated_at is distinct from b.updated_at), 0::bigint, 'none of the five jobs changed');
select is((select state from public.job_checkouts where job_id = (select os_out from r) and state <> 'recalled'), 'out',
          'Other Shop''s 1004 is still out');
select is((select reviewed_at from public.job_checkins where id = (select os_checkin from r)), null, 'its check-in is not reviewed');

select * from finish();
rollback;
