-- Phase 5 slice 5.2 step 1 (Derek approved 2026-12-20; jobs SPEC "Slice 5.2"): work orders.
-- The data move (one work order per job, from today's job, assignment and job type), the rules
-- (at least one per job; numbers and status given here; done when all are done or cancelled;
-- 'jobs' to add or change), the setting (admin only, default on), the view, and the wall between
-- the two fake shops. Everything is rolled back.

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
create function pg_temp.wo(k text, n integer) returns uuid language sql as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.j(k) and w.number = n $$;

-- Our side: another business's job and certification kind, for the wall.
insert into t_jobs (k, id) select 'other', id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' limit 1;
create temp table other_kind as
  select id from public.certification_kinds where client_id = 'd2000000-0000-4000-8000-000000000000' limit 1;
grant select on other_kind to public;

-- ---------------------------------------------------------------- the seed and the data move

-- Slice 5.4: the seed gives two jobs more work orders for the isolation test (Grand River 1347 and
-- Other Shop 1005: planning rows). The data-move checks below skip those two, named here; every job
-- still has its work order 1 (overseer, 2026-12-21).
create temp table planning_jobs as
  select id from public.jobs
  where (client_id = 'd1000000-0000-4000-8000-000000000000' and number = 1347)
     or (client_id = 'd2000000-0000-4000-8000-000000000000' and number = 1005);
grant select on planning_jobs to public;
select is((select count(*) from planning_jobs), 2::bigint, 'seed: the two planning jobs are there');
select is((select count(*) from public.jobs j
           where not exists (select 1 from public.work_orders w where w.job_id = j.id and w.number = 1)), 0::bigint,
          'move: every job has a work order 1');
-- Slice 5.9 (overseer 2026-12-23): these check only what the move did, so seeded later work orders
-- (shell's overlap WO 2 on job 1352) are allowed.
select is((select count(*) from public.jobs j
           where (select count(*) from public.work_orders w where w.job_id = j.id and w.number = 1) <> 1), 0::bigint,
          'move: every job has exactly one work order 1');
select is((select count(*) from (select job_id from public.work_orders group by job_id having max(number) <> count(*)) x), 0::bigint,
          'numbers: each job''s work orders run 1, 2, 3 with no gap');
select is((select count(*) from public.jobs j join public.work_orders w on w.job_id = j.id
           where w.status <> case j.status when 'checked_out' then 'scheduled' else j.status end), 0::bigint,
          'move: each work order''s status is its job''s (out on a tablet = scheduled)');
select is((select count(*) from public.jobs j join public.work_orders w on w.job_id = j.id
           join public.job_types t on t.id = j.job_type_id
           where w.number = 1 and w.title <> t.name), 0::bigint,
          'move: each is titled after its job type');
select is((select count(*) from (
             -- Second exploratory pass #6 (2026-12-31): certifications are for our own work orders only;
             -- outside and client work orders keep none (explore2_fixes.sql checks that).
             (select w.id, c.kind_id from public.work_orders w join public.jobs j on j.id = w.job_id
              join public.job_type_certifications c on c.job_type_id = j.job_type_id
              where w.kind = 'ours'
              except select work_order_id, kind_id from public.work_order_certifications)
             union all
             (select work_order_id, kind_id from public.work_order_certifications
              except select w.id, c.kind_id from public.work_orders w join public.jobs j on j.id = w.job_id
              join public.job_type_certifications c on c.job_type_id = j.job_type_id
              where w.kind = 'ours')) x), 0::bigint,
          'move: each of our own work orders needs exactly its job type''s certifications');
select ok((select count(*) from public.work_order_certifications
           where client_id = 'd2000000-0000-4000-8000-000000000000') > 0,
          'move: Other Shop''s work orders need Welding too (rows in both shops)');
select is((select array_agg(work_orders_on order by client_id) from public.jobs_settings
           where client_id in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000')),
          array[true, true], 'setting: both fake shops have a row, work orders on');

-- Priya (office): Inspection jobs a, c, d (no certifications needed) and a pump rebuild h.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Work order check ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  cross join (values ('a', 'Inspection'), ('c', 'Inspection'), ('d', 'Inspection'),
                     ('h', 'Hydraulic pump rebuild')) g (k, type_name)
  join public.job_types t on t.client_id = c.client_id and t.name = g.type_name
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(pg_temp.j('a'), 'd1000000-0000-4000-8000-000000000006', pg_temp.shop_today(), '08:30', 90);
select pg_temp.sign_out();

-- The move itself, again on a: take its work order away (our side), run it, get it back from the
-- job and its assignment. A second run makes nothing.
delete from public.work_orders where job_id = pg_temp.j('a');
select is(public.jobs_move_to_work_orders(), 1, 'move: a job with no work order gets one');
select is((select array[w.number::text, w.title, w.status, w.work_on::text, w.start_time::text, w.expected_minutes::text]
           from public.work_orders w where w.job_id = pg_temp.j('a')),
          array['1', 'Inspection', 'scheduled', pg_temp.shop_today()::text, '08:30:00', '90'],
          'move: work order 1 holds the assignment''s day, start time and expected minutes');
select is(public.jobs_move_to_work_orders(), 0, 'move: running it again makes nothing');

-- ---------------------------------------------------------------- a new job gets work order 1

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select array[w.number::text, w.title, w.status, w.created_by::text]
           from public.work_orders w where w.job_id = pg_temp.j('h')),
          array['1', 'Hydraulic pump rebuild', 'open', 'd1000000-0000-4000-8000-000000000002'],
          'new job: work order 1, open, titled after its type, made by Priya');
select is((select array_agg(k.name order by k.name) from public.work_order_certifications c
           join public.people_certification_kind_v1 k on k.id = c.kind_id where c.work_order_id = pg_temp.wo('h', 1)),
          array['Hydraulics repair', 'Lockout/tagout'], 'new job: work order 1 needs the job type''s certifications');

-- ---------------------------------------------------------------- adding and changing (Priya)

select lives_ok(format($$insert into public.work_orders (job_id, title, notes) values (%L, 'Rig and move', '  Crane booked  ')$$,
                       pg_temp.j('a')), 'add: Priya adds a work order to a');
select lives_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Clean up')$$, pg_temp.j('a')),
                'add: Priya adds another');
select is((select array_agg(w.number || ' ' || w.status || ' ' || coalesce(w.notes, '-') order by w.number)
           from public.work_orders w where w.job_id = pg_temp.j('a')),
          array['1 scheduled -', '2 open Crane booked', '3 open -'], 'add: numbered 2 and 3, open, notes trimmed');
select lives_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Second part')$$, pg_temp.j('h')),
                'add: a second work order on the pump rebuild');
select is((select count(*) from public.work_order_certifications where work_order_id = pg_temp.wo('h', 2)), 2::bigint,
          'add: a new work order starts with the job type''s certifications');

select throws_ok(format($$insert into public.work_orders (job_id, title, number) values (%L, 'Mine', 9)$$, pg_temp.j('a')),
                 '42501', 'Work order numbers are given automatically.', 'add: no choosing the number');
select throws_ok(format($$insert into public.work_orders (job_id, title, status) values (%L, 'Mine', 'done')$$, pg_temp.j('a')),
                 '42501', 'Use Mark done or Cancel to change a work order''s status.', 'add: no choosing the status');
select throws_ok(format($$insert into public.work_orders (job_id, title) values (%L, '   ')$$, pg_temp.j('a')),
                 '23514', 'Add a title.', 'add: a title is needed');
select throws_ok(format($$insert into public.work_orders (job_id, title, expected_minutes) values (%L, 'Mine', -5)$$, pg_temp.j('a')),
                 '23514', 'The expected time can''t be less than 0.', 'add: expected time 0 or more');
select throws_ok(format('update public.work_orders set status = %L where id = %L', 'done', pg_temp.wo('a', 2)),
                 '42501', 'Use Mark done or Cancel to change a work order''s status.', 'change: no setting the status');
select throws_ok(format('update public.work_orders set number = 7 where id = %L', pg_temp.wo('a', 2)),
                 '42501', 'Work order numbers are given automatically.', 'change: no changing the number');
select lives_ok(format('update public.work_orders set title = %L, work_on = %L, start_time = %L where id = %L',
                       'Rig and move the lathe', pg_temp.shop_today() + 1, '07:00', pg_temp.wo('a', 2)),
                'change: Priya changes the title, day and time');

-- What it needs: add, no twice, take off.
select lives_ok(format($$insert into public.work_order_certifications (work_order_id, kind_id)
                         select %L, k.id from public.people_certification_kind_v1 k where k.name = 'Forklift'$$, pg_temp.wo('a', 2)),
                'needs: Priya adds Forklift to work order 2');
select throws_ok(format($$insert into public.work_order_certifications (work_order_id, kind_id)
                          select %L, k.id from public.people_certification_kind_v1 k where k.name = 'Forklift'$$, pg_temp.wo('a', 2)),
                 '23505', 'This work order already needs Forklift.', 'needs: not twice');
select lives_ok(format($$delete from public.work_order_certifications where work_order_id = %L$$, pg_temp.wo('h', 2)),
                'needs: Priya takes items off');
select is((select count(*) from public.work_order_certifications where work_order_id = pg_temp.wo('h', 2)), 0::bigint,
          'needs: work order h-2 needs nothing now');

-- The form's save: the work order and what it needs at once.
select lives_ok(format($$select public.jobs_save_work_order(null, %L, 'Test run', %L, '13:00', 45, null,
                         array(select id from public.people_certification_kind_v1 where name in ('Welding', 'Forklift')))$$,
                       pg_temp.j('h'), pg_temp.shop_today() + 2), 'save: a new work order with what it needs');
select is((select array_agg(k.name order by k.name) from public.work_order_certifications c
           join public.people_certification_kind_v1 k on k.id = c.kind_id where c.work_order_id = pg_temp.wo('h', 3)),
          array['Forklift', 'Welding'], 'save: it needs exactly the list given (not the job type''s)');
select lives_ok(format($$select public.jobs_save_work_order(%L, null, 'Test run, longer', null, null, 60, 'Bring gauges', null)$$,
                       pg_temp.wo('h', 3)), 'save: change it, leaving what it needs');
select is((select array[w.title, coalesce(w.work_on::text, '-'), w.expected_minutes::text, w.notes,
                        (select count(*) from public.work_order_certifications c where c.work_order_id = w.id)::text]
           from public.work_orders w where w.id = pg_temp.wo('h', 3)),
          array['Test run, longer', '-', '60', 'Bring gauges', '2'], 'save: changed, still needs two');
select throws_ok(format($$select public.jobs_save_work_order(%L, null, '', null, null, null, null, '{}')$$, pg_temp.wo('h', 3)),
                 '23514', 'Add a title.', 'save: all or nothing (no title, nothing saved)');
select is((select count(*) from public.work_order_certifications where work_order_id = pg_temp.wo('h', 3)), 2::bigint,
          'save: what it needs is unchanged after a refused save');

-- The wall: another business's job and certification kind.
select throws_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Sneaky')$$, pg_temp.j('other')),
                 '42501', 'This record belongs to another business.', 'wall: no work order on another business''s job');
select throws_ok(format($$insert into public.work_order_certifications (work_order_id, kind_id) values (%L, %L)$$,
                        pg_temp.wo('a', 2), (select id from other_kind)),
                 '42501', 'This record belongs to another business.', 'wall: no other business''s certification');
select is((select count(*) from public.work_orders where client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'wall: Priya reads none of Other Shop''s work orders');
select is((select count(*) from public.work_order_v1 where job_id = pg_temp.j('other')), 0::bigint,
          'wall: nor through work_order_v1');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- who: 'jobs', both ways

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select ok((select count(*) from public.work_orders) > 0, 'Tom (tech) reads the work orders');
select throws_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Tom''s')$$, pg_temp.j('d')),
                 '42501', 'Only an admin or office staff can change jobs.', 'default: Tom can''t add a work order');
select throws_ok(format('update public.work_orders set title = %L where id = %L', 'Tom', pg_temp.wo('a', 2)),
                 '42501', 'Only an admin or office staff can change jobs.', 'default: Tom can''t change one');
select throws_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo('a', 2)),
                 '42501', 'Only an admin or office staff can change jobs.', 'default: Tom can''t mark one done');
select pg_temp.sign_out();

select pg_temp.switch('d1000000-0000-4000-8000-000000000005', 'jobs', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select lives_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Tom''s part')$$, pg_temp.j('d')),
                'jobs on: Tom adds a work order');
select pg_temp.sign_out();
select pg_temp.switch('d1000000-0000-4000-8000-000000000005', 'jobs', false);

select pg_temp.switch('d1000000-0000-4000-8000-000000000002', 'jobs', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Priya off')$$, pg_temp.j('d')),
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t add a work order');
select throws_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.wo('d', 2)),
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t cancel one');
select throws_ok(format($$insert into public.work_order_certifications (work_order_id, kind_id)
                          select %L, k.id from public.people_certification_kind_v1 k where k.name = 'Welding'$$, pg_temp.wo('d', 2)),
                 '42501', 'You can''t change jobs. Ask an admin to turn it on for you.', 'jobs off: Priya can''t change what one needs');
select pg_temp.sign_out();
select pg_temp.switch('d1000000-0000-4000-8000-000000000002', 'jobs', true);

-- ---------------------------------------------------------------- status and the done rule

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.wo('a', 1)),
                 '23514', 'Take this work order off the schedule before cancelling it.', 'cancel: not a scheduled one');
select throws_ok(format('delete from public.work_orders where id = %L', pg_temp.wo('a', 1)),
                 '23514', 'Only an open work order can be removed. Cancel it instead.', 'remove: not a scheduled one');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('a'), pg_temp.shop_today()),
                 '23514', 'Work orders 2 and 3 aren''t done yet. Mark them done or cancel them first.',
                 'done rule: the job waits for its other work orders');
select lives_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo('a', 2)), 'done: Priya marks work order 2 done');
select throws_ok(format('update public.work_orders set title = %L where id = %L', 'Later', pg_temp.wo('a', 2)),
                 '23514', 'This work order is done and can''t be changed.', 'done: a done work order doesn''t change');
select throws_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo('a', 2)),
                 '23514', 'This work order is done and can''t be changed.', 'done: not twice');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('a'), pg_temp.shop_today()),
                 '23514', 'Work order 3, Clean up, isn''t done yet. Mark it done or cancel it first.',
                 'done rule: one left besides the first');
select lives_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.wo('a', 3)), 'cancel: Priya cancels work order 3');
select throws_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo('a', 1)),
                 '23514', 'This is the job''s last open work order. Use Mark done on the job.',
                 'done: the last open one goes with the job');
select lives_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('a'), pg_temp.shop_today()),
                'done rule: with all others done or cancelled, the job is marked done');
select is((select array_agg(w.status order by w.number) from public.work_orders w where w.job_id = pg_temp.j('a')),
          array['done', 'done', 'cancelled'], 'done rule: work order 1 is done with the job');
select throws_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Too late')$$, pg_temp.j('a')),
                 '23514', 'This job is done and can''t be changed.', 'done: no new work order on a done job');

-- The last one: never removed or cancelled on its own.
select throws_ok(format('delete from public.work_orders where id = %L', pg_temp.wo('c', 1)),
                 '23514', 'This is the job''s last work order. Cancel the job instead.', 'remove: never the last one');
select throws_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.wo('c', 1)),
                 '23514', 'This is the job''s last open work order. Cancel the job instead.', 'cancel: never the last open one');
select lives_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Extra')$$, pg_temp.j('c')), 'add: c gets a second');
select lives_ok(format('delete from public.work_orders where id = %L', pg_temp.wo('c', 2)), 'remove: an open one, not the last');
select lives_ok(format($$insert into public.work_orders (job_id, title) values (%L, 'Extra again')$$, pg_temp.j('c')), 'add: c gets another');
select lives_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.j('c'), 'Not needed'), 'cancel: Priya cancels job c');
select is((select array_agg(w.status order by w.number) from public.work_orders w where w.job_id = pg_temp.j('c')),
          array['cancelled', 'cancelled'], 'cancel: the job''s work orders are cancelled with it');
select throws_ok(format('update public.work_orders set title = %L where id = %L', 'Later', pg_temp.wo('c', 1)),
                 '23514', 'This work order is cancelled and can''t be changed.', 'cancel: a cancelled one doesn''t change');

-- Scheduling: work order 1 follows the job and shows the assignment's day.
select public.scheduling_assign(pg_temp.j('d'), 'd1000000-0000-4000-8000-000000000006', pg_temp.shop_today(), '10:00', null);
select is((select array[status, work_on::text, start_time::text] from public.work_order_v1 where id = pg_temp.wo('d', 1)),
          array['scheduled', pg_temp.shop_today()::text, '10:00:00'], 'schedule: work order 1 scheduled, on the assignment''s day');
select is((select status from public.work_orders where id = pg_temp.wo('d', 2)), 'open', 'schedule: the others stay open');
select public.scheduling_unassign(pg_temp.j('d'));
select is((select array[status, coalesce(work_on::text, '-')] from public.work_order_v1 where id = pg_temp.wo('d', 1)),
          array['open', '-'], 'schedule: off the schedule, work order 1 is open with no day');
select is((select array[work_on::text, start_time::text] from public.work_order_v1 where id = pg_temp.wo('a', 2)),
          array[(pg_temp.shop_today() + 1)::text, '07:00:00'], 'view: other work orders show their own day');
select is((select required_kind_ids from public.work_order_v1 where id = pg_temp.wo('a', 2)),
          (select array_agg(k.id) from public.people_certification_kind_v1 k where k.name = 'Forklift'),
          'view: what each needs');
select pg_temp.sign_out();

select ok((select count(*) from public.audit_log where table_name like '%work_orders' and row_id::text = pg_temp.wo('a', 2)::text) >= 2,
          'audit: work order 2''s add and changes are in the audit log');

-- ---------------------------------------------------------------- the setting: admin only

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(public.jobs_work_orders_on(), 'setting: on by default');
select throws_ok('select public.jobs_set_work_orders_on(false)',
                 '42501', 'You can''t change the work orders setting. Only an admin can.', 'setting: Priya (office) can''t turn it off');
select throws_ok('update public.jobs_settings set work_orders_on = false',
                 '42501', 'You can''t change the work orders setting. Only an admin can.', 'setting: nor change the row');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok('select public.jobs_set_work_orders_on(false)', 'setting: Dana (admin) turns it off');
select ok(not public.jobs_work_orders_on(), 'setting: off for Grand River');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select ok(public.jobs_work_orders_on(), 'setting: still on for Other Shop');
select is((select count(*) from public.jobs_settings where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'wall: Olive reads only her own setting');
select pg_temp.sign_out();

select * from finish();
rollback;
