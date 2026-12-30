-- Explore #16 (Derek decided 2026-12-30, "Yes, warn"; SPEC "Explore fix #16"): a work order that
-- waits for another warns, never blocks, when it is booked to start before the other is booked to
-- end: an earlier day, or the same day with a start time before the other's end time. The warning
-- names the other work order and its booked end. No day on either, or the same day with no times:
-- no booking warning. The other one done or cancelled clears it. Inside the shop's own business only.
-- Seed job 1347 (Grand River, open, unassigned): work order 2 waits for work order 1; neither has a
-- day. Days are fixed (March 2027) so the words are known. Everything is rolled back.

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

-- Priya (office) books and reads; Olive owns Other Shop.
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_wo as
  select w.number, w.id, w.title
  from public.work_orders w
  join public.jobs j on j.id = w.job_id
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347 and w.number in (1, 2);
grant select on t_wo to public;
create function pg_temp.wo(n int) returns uuid language sql as $$ select id from t_wo where number = n $$;
create function pg_temp.title(n int) returns text language sql as $$ select title from t_wo where number = n $$;

select is((select count(*)::int from t_wo), 2, 'seed: job 1347 has work orders 1 and 2');
select ok(exists (select 1 from public.work_order_waits_for f where f.work_order_id = pg_temp.wo(2) and f.waits_for_id = pg_temp.wo(1)),
          'seed: work order 2 waits for work order 1');

-- Book work order n (as Priya, through the Work order form's save). Title kept; needs left as they are.
create function pg_temp.book(n int, d date, t time, mins int) returns void language sql as $$
  select public.jobs_save_work_order(pg_temp.wo(n), null, pg_temp.title(n), d, t, mins, null, null)
$$;
-- Work order 2's booking warnings (its waits_for lines that speak of a booking).
create function pg_temp.booked() returns text[] language sql as $$
  select coalesce(array_agg(x.message order by x.position), '{}')
  from public.jobs_work_order_warnings_v1 x
  where x.work_order_id = pg_temp.wo(2) and x.kind = 'waits_for' and x.message like '%booked%'
$$;
create function pg_temp.ends_noon() returns text language sql as $$
  select format('Waits for WO 1 %s, which is booked until 12:00 PM on Mar 10, 2027.', pg_temp.title(1)) $$;

select pg_temp.sign_in(pg_temp.priya());

select is(pg_temp.booked(), '{}'::text[], 'no day on either: no booking warning');

-- Work order 1: March 10, 9:00 for 3 hours (ends 12:00 PM).
select lives_ok($$select pg_temp.book(1, '2027-03-10', '09:00', 180)$$, 'work order 1 booked March 10, 9:00 to 12:00');
select is(pg_temp.booked(), '{}'::text[], 'work order 2 with no day: no booking warning');

-- An earlier day warns (and never blocks the save).
select lives_ok($$select pg_temp.book(2, '2027-03-09', null, null)$$, 'work order 2 booked a day earlier: saved, not blocked');
select is(pg_temp.booked(), array[pg_temp.ends_noon()], 'an earlier day warns, naming work order 1 and its booked end');

-- The same day, starting before 12:00 PM, warns.
select lives_ok($$select pg_temp.book(2, '2027-03-10', '10:00', 60)$$, 'work order 2 booked March 10 at 10:00: saved, not blocked');
select is(pg_temp.booked(), array[pg_temp.ends_noon()], 'the same day, starting before the other ends: warns');
select is((select x.kind from public.jobs_work_order_warnings_v1 x where x.work_order_id = pg_temp.wo(2) and x.message = pg_temp.ends_noon()),
          'waits_for', 'the warning is a waits_for one');
-- Explore #16 follow-up (jobs 0.10.11): the packet is made as it goes out, so it carries
-- "isn't done yet" instead (db/tests/booked_waits_for_out.sql).
select ok(not (pg_temp.ends_noon() = any (public.jobs_planning_warnings_for(pg_temp.wo(2), true))), 'the tablet packet''s warnings don''t carry it (it''s going out)');
select ok(array_position((select s.planning_warnings from public.scheduling_work_order_v1 s where s.work_order_id = pg_temp.wo(2)), pg_temp.ends_noon()) is not null,
          'the schedule''s planning warnings carry it');

-- Starting at or after the other's end, or a later day: no warning.
select pg_temp.book(2, '2027-03-10', '12:00', 60);
select is(pg_temp.booked(), '{}'::text[], 'starting right at the other''s end: no warning');
select pg_temp.book(2, '2027-03-10', '13:00', 60);
select is(pg_temp.booked(), '{}'::text[], 'starting after the other''s end: no warning');
select pg_temp.book(2, '2027-03-11', '08:00', 60);
select is(pg_temp.booked(), '{}'::text[], 'a later day: no warning');

-- The same day with no times: no booking warning.
select pg_temp.book(2, '2027-03-10', null, null);
select is(pg_temp.booked(), '{}'::text[], 'the same day, work order 2 has no start time: no warning');
select pg_temp.book(1, '2027-03-10', null, null);
select pg_temp.book(2, '2027-03-10', '10:00', 60);
select is(pg_temp.booked(), '{}'::text[], 'the same day, work order 1 has no times: no warning');

-- Work order 1 with a day but no times, work order 2 a day earlier: warns with the day only.
select pg_temp.book(2, '2027-03-09', '10:00', 60);
select is(pg_temp.booked(), array[format('Waits for WO 1 %s, which is booked on Mar 10, 2027.', pg_temp.title(1))],
          'an earlier day, work order 1 with no times: warns with its day');

-- Back to the overlap: 9:00 to 12:00 and 10:00 the same day.
select pg_temp.book(1, '2027-03-10', '09:00', 180);
select pg_temp.book(2, '2027-03-10', '10:00', 60);
select is(pg_temp.booked(), array[pg_temp.ends_noon()], 'the overlap again: warns');

-- Other Shop sees none of Grand River's warnings.
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*)::int from public.jobs_work_order_warnings_v1 x where x.work_order_id = pg_temp.wo(2)), 0,
          'Other Shop reads none of Grand River''s warnings');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());

-- Work order 1 cancelled clears it (tried, then undone); work order 1 done clears it.
savepoint before_cancel;
select lives_ok($$select public.jobs_cancel_work_order(pg_temp.wo(1))$$, 'work order 1 cancelled');
select is(pg_temp.booked(), '{}'::text[], 'the other cancelled: no warning');
rollback to savepoint before_cancel;
select is(pg_temp.booked(), array[pg_temp.ends_noon()], 'cancel undone: warns again');
select lives_ok($$select public.jobs_mark_work_order_done(pg_temp.wo(1))$$, 'work order 1 marked done');
select is(pg_temp.booked(), '{}'::text[], 'the other done: no warning');

select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'jobs'), '0.10.11', 'version: jobs 0.10.11 (one waits-for warning each, explore #16 follow-up)');

select * from finish();
rollback;
