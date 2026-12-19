-- Phase 5 slice 5.1 (Derek, 2026-12-19; jobs SPEC "Phase 5, slice 5.1: roles and switches"):
-- jobs asks foundation_caller_can('jobs') to add and change jobs and job types and to mark
-- someone else's job done, and foundation_caller_can('see_others_time') to read other people's
-- time. Each permission both ways: Tom (a tech) with it switched on is allowed; Priya (office)
-- with it switched off is refused at the database with a plain sentence. Scheduling's three
-- calls (mark scheduled, unscheduled, recalled) accept 'schedule' or 'jobs' (overseer
-- 2026-12-19), also both ways. Reviewed stays on the office check. Switches are set as our side, straight into
-- foundation's table (its own tests cover the admin's functions). Everything is rolled back.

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
-- One person's switch, as our side.
create function pg_temp.switch(uid uuid, perm text, is_on boolean) returns void language sql as $$
  insert into public.person_permissions (client_id, user_id, permission, is_on)
  values ('d1000000-0000-4000-8000-000000000000', uid, perm, is_on)
  on conflict (client_id, user_id, permission) do update set is_on = excluded.is_on
$$;

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

create temp table t_jobs (k text primary key, id uuid);
grant select, insert, update on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;

create temp table facts as select
  (select count(*) from public.job_time_entries where client_id = 'd1000000-0000-4000-8000-000000000000') as gr_time,
  (select count(*) from public.job_time_entries where client_id = 'd1000000-0000-4000-8000-000000000000'
     and user_id = 'd1000000-0000-4000-8000-000000000002') as priya_time;
grant select on facts to public;

-- Priya (defaults): open jobs a and b, c, d, e scheduled for Aaron today, f and g for Tom
-- (Inspection: no certifications needed).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Permission check ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  cross join (values ('a'), ('b'), ('c'), ('d'), ('e'), ('f'), ('g')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, 'd1000000-0000-4000-8000-000000000006', pg_temp.shop_today(), null, null)
  from t_jobs where k in ('c', 'd', 'e');
select public.scheduling_assign(id, 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null)
  from t_jobs where k in ('f', 'g');
select pg_temp.sign_out();
select is((select count(*) from public.jobs where id in (select id from t_jobs where k in ('c', 'd', 'e')) and status = 'scheduled'),
          3::bigint, 'three jobs scheduled for Aaron');
-- Tom takes f and g out on his tablet (for the recall checks).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select public.jobs_check_out(id, 'tab-permissions') from t_jobs where k in ('f', 'g');
select pg_temp.sign_out();
select is((select count(*) from public.jobs where id in (select id from t_jobs where k in ('f', 'g')) and status = 'checked_out'),
          2::bigint, 'f and g are out on Tom''s tablet');

-- ---------------------------------------------------------------- defaults: today's answers

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select ok(not public.foundation_caller_can('jobs'), 'Tom (tech) has no jobs permission by default');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'Tom default', pg_temp.j('a')),
                 '42501', 'Only an admin or office staff can change jobs.', 'default: Tom can''t change a job');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('c'), pg_temp.shop_today()),
                 '42501', 'Only the person assigned, an admin or office staff can mark this job done.',
                 'default: Tom can''t mark Aaron''s job done');
select is((select count(*) from public.job_time_entries where user_id <> 'd1000000-0000-4000-8000-000000000005'), 0::bigint,
          'default: Tom reads no one else''s time');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('d')),
                 '42501', 'Only an admin or office staff can change jobs.', 'default: Tom can''t mark a job scheduled');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('a')),
                 '42501', 'Only an admin or office staff can change jobs.', 'default: Tom can''t mark a job unscheduled');
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('f'), 'Wrong job'),
                 '42501', 'Only an admin or office staff can change jobs.', 'default: Tom can''t recall a job');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Tom with 'jobs' on: allowed

select pg_temp.switch('d1000000-0000-4000-8000-000000000005', 'jobs', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select ok(public.foundation_caller_can('jobs'), 'Tom has jobs once it is switched on');
select lives_ok($$insert into public.jobs (customer_id, site_id, job_type_id, description)
                  select c.id, s.id, t.id, 'Added by Tom' from public.customers c
                  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
                  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
                  where c.name = 'Brant Valley Pumps'$$, 'jobs on: Tom adds a job');
select lives_ok(format('update public.jobs set description = %L where id = %L', 'Changed by Tom', pg_temp.j('a')),
                'jobs on: Tom changes a job');
select lives_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.j('b'), 'Not needed'), 'jobs on: Tom cancels a job');
select lives_ok($$select public.jobs_save_job_type(null, 'Tom''s type', 30, '{}')$$, 'jobs on: Tom saves a job type');
select lives_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('c'), pg_temp.shop_today()),
                'jobs on: Tom marks Aaron''s job done');
-- Scheduling's three calls accept 'jobs' too: past the permission, d is still assigned.
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('d')),
                 '23514', 'Take the job off the schedule first.', 'jobs on: Tom gets past the check in mark unscheduled');
select pg_temp.sign_out();
select is((select description from public.jobs where id = pg_temp.j('a')), 'Changed by Tom', 'a: Tom''s change saved');
select is((select status from public.jobs where id = pg_temp.j('b')), 'cancelled', 'b: cancelled by Tom');
select is((select array[status, done_by::text] from public.jobs where id = pg_temp.j('c')),
          array['done', 'd1000000-0000-4000-8000-000000000006'], 'c: done, for Aaron');
select is((select count(*) from public.jobs where description = 'Added by Tom'), 1::bigint, 'Tom''s job added');
select is((select count(*) from public.job_types where name = 'Tom''s type'), 1::bigint, 'Tom''s job type added');

-- ---------------------------------------------------------------- Priya with 'jobs' off: refused

select pg_temp.switch('d1000000-0000-4000-8000-000000000002', 'jobs', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(not public.foundation_caller_can('jobs'), 'Priya has no jobs once it is switched off');
select throws_ok($$insert into public.jobs (customer_id, site_id, job_type_id, description)
                   select c.id, s.id, t.id, 'Added by Priya' from public.customers c
                   join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
                   join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
                   where c.name = 'Brant Valley Pumps'$$,
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t add a job');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'Changed by Priya', pg_temp.j('a')),
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t change a job');
select throws_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.j('a'), 'Not needed'),
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t cancel a job');
select throws_ok($$select public.jobs_save_job_type(null, 'Priya''s type', 30, '{}')$$,
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t save a job type');
select throws_ok($$insert into public.job_types (client_id, name) values ('d1000000-0000-4000-8000-000000000000', 'Priya''s type 2')$$,
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t add a job type directly');
select throws_ok($$update public.job_numbers set next_number = next_number + 10$$,
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t change the next job number');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('d'), pg_temp.shop_today()),
                 '42501', 'You can''t mark other people''s jobs done. Ask an admin to turn it on for you.',
                 'jobs off: Priya can''t mark Aaron''s job done');
-- Scheduling's calls stay on the office check: she still schedules and takes off the schedule.
select lives_ok(format('select public.scheduling_unassign(%L)', pg_temp.j('e')), 'jobs off: Priya still takes a job off the schedule');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('e'),
                       'd1000000-0000-4000-8000-000000000006', pg_temp.shop_today()),
                'jobs off: Priya still schedules a job');
select pg_temp.sign_out();
select is((select description from public.jobs where id = pg_temp.j('a')), 'Changed by Tom', 'a: unchanged by Priya');
select is((select status from public.jobs where id = pg_temp.j('d')), 'scheduled', 'd: not done');
select is((select count(*) from public.jobs where description = 'Added by Priya'), 0::bigint, 'no job added by Priya');
select is((select count(*) from public.job_types where name like 'Priya''s type%'), 0::bigint, 'no job type added by Priya');

-- Priya assigned to her own job, 'jobs' off: her own Mark done still works (the person assigned).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.scheduling_unassign(pg_temp.j('e'));
select public.scheduling_assign(pg_temp.j('e'), 'd1000000-0000-4000-8000-000000000002', pg_temp.shop_today(), null, null);
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format('select public.jobs_mark_done(%L, %L, 30, null)', pg_temp.j('e'), pg_temp.shop_today()),
                'jobs off: Priya still marks her own job done');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- 'schedule', both ways

-- Tom with 'schedule' on and 'jobs' off: scheduling's three calls let him through.
select pg_temp.switch('d1000000-0000-4000-8000-000000000005', 'jobs', false);
select pg_temp.switch('d1000000-0000-4000-8000-000000000005', 'schedule', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select ok(public.foundation_caller_can('schedule') and not public.foundation_caller_can('jobs'), 'Tom: schedule on, jobs off');
select lives_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('d')), 'schedule on: Tom marks a booked job scheduled');
select lives_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('a')), 'schedule on: Tom marks an open job unscheduled');
select lives_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('f'), 'Wrong job'), 'schedule on: Tom recalls f');
-- 'schedule' isn't 'jobs': cancel stays jobs only.
select throws_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.j('a'), 'Not needed'),
                 '42501', 'Only an admin or office staff can change jobs.', 'schedule on: Tom still can''t cancel a job');
select pg_temp.sign_out();
select is((select status from public.jobs where id = pg_temp.j('f')), 'scheduled', 'f: recalled by Tom, back to scheduled');
select is((select status from public.jobs where id = pg_temp.j('a')), 'open', 'a: still open');

-- Priya with 'schedule' and 'jobs' both off: refused, in her words.
select pg_temp.switch('d1000000-0000-4000-8000-000000000002', 'schedule', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('d')),
                 '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'schedule and jobs off: Priya can''t mark a job scheduled');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('a')),
                 '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'schedule and jobs off: Priya can''t mark a job unscheduled');
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('g'), 'Wrong job'),
                 '42501', 'You can''t change the schedule. Ask an admin to turn it on for you.', 'schedule and jobs off: Priya can''t recall a job');
select pg_temp.sign_out();
select is((select status from public.jobs where id = pg_temp.j('g')), 'checked_out', 'g: still out');

-- Priya with 'schedule' off but 'jobs' back on: either one is enough.
select pg_temp.switch('d1000000-0000-4000-8000-000000000002', 'jobs', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('g'), 'Wrong job'), 'schedule off, jobs on: Priya recalls g');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- see_others_time, both ways

select pg_temp.switch('d1000000-0000-4000-8000-000000000005', 'see_others_time', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.job_time_entries where client_id = 'd1000000-0000-4000-8000-000000000000'),
          (select gr_time from facts), 'see_others_time on: Tom reads all the business''s time');
select is((select count(*) from public.jobs_field_work_v1 where kind = 'time'), (select gr_time from facts),
          'and through jobs_field_work_v1');
select is((select count(*) from public.job_time_entries where client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'but never another business''s');
select pg_temp.sign_out();

select pg_temp.switch('d1000000-0000-4000-8000-000000000002', 'see_others_time', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.job_time_entries where user_id <> 'd1000000-0000-4000-8000-000000000002'), 0::bigint,
          'see_others_time off: Priya reads no one else''s time');
select is((select count(*) from public.job_time_entries), (select priya_time from facts),
          'see_others_time off: Priya still reads her own');
select pg_temp.sign_out();

-- Dana (admin) can't be switched off: she always reads all and changes jobs.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select count(*) from public.job_time_entries), (select gr_time from facts), 'Dana reads all the business''s time');
select lives_ok(format('update public.jobs set description = %L where id = %L', 'Changed by Dana', pg_temp.j('a')),
                'Dana changes a job');
select pg_temp.sign_out();

select * from finish();
rollback;
