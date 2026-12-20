-- Slice 5.2 fix (overseer, 2026-12-20; jobs SPEC statuses open / scheduled / done / cancelled):
-- work order 2 and up is "scheduled" when it has a day and a supervisor, and "open" again when
-- either is taken away. Work order 1 still follows its job. Done and cancelled never change.
-- The day is jobs' (work_orders.work_on: follows at once). The supervisor is scheduling's
-- (work_order_people): scheduling calls jobs_work_order_status_follow when its people change;
-- here our side adds and removes people and calls it, as scheduling's trigger does.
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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

create temp table t_jobs (k text primary key, id uuid);
grant select, insert, update on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;
create function pg_temp.wo(k text, n integer) returns uuid language sql as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.j(k) and w.number = n $$;
create function pg_temp.status(k text, n integer) returns text language sql as $$
  select w.status from public.work_orders w where w.job_id = pg_temp.j(k) and w.number = n $$;

-- Our side, as scheduling's writers do it: people on and off, then the call.
create function pg_temp.put(k text, n integer, uid uuid, role text) returns void language plpgsql as $$
begin
  insert into public.work_order_people (client_id, work_order_id, user_id, role)
  values ('d1000000-0000-4000-8000-000000000000', pg_temp.wo(k, n), uid, role);
  perform public.jobs_work_order_status_follow(pg_temp.wo(k, n));
end $$;
create function pg_temp.take(k text, n integer, uid uuid) returns void language plpgsql as $$
begin
  delete from public.work_order_people where work_order_id = pg_temp.wo(k, n) and user_id = uid;
  perform public.jobs_work_order_status_follow(pg_temp.wo(k, n));
end $$;

-- Priya (office): Inspection jobs e and f (nothing needed); each gets work order 2 on tomorrow.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Work order status ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  cross join (values ('e'), ('f')) g (k)
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.jobs_save_work_order(null, pg_temp.j('e'), 'Rig and move', pg_temp.shop_today() + 1, '07:00', 120, null, null);
select public.jobs_save_work_order(null, pg_temp.j('f'), 'Clean up', pg_temp.shop_today() + 1, null, null, null, null);
select pg_temp.sign_out();

-- ---------------------------------------------------------------- open -> scheduled

select is(pg_temp.status('e', 2), 'open', 'a day and nobody on it: open');
select pg_temp.put('e', 2, 'd1000000-0000-4000-8000-000000000008', 'crew');
select is(pg_temp.status('e', 2), 'open', 'a day and crew, no supervisor: still open');
select pg_temp.put('e', 2, 'd1000000-0000-4000-8000-000000000006', 'supervisor');
select is(pg_temp.status('e', 2), 'scheduled', 'a day and a supervisor: scheduled');
select is(pg_temp.status('e', 1), 'open', 'work order 1 still follows its job (open)');
select is((select status from public.jobs where id = pg_temp.j('e')), 'open', 'the job itself is unchanged');

-- ---------------------------------------------------------------- the day, from the Work order form

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format($$select public.jobs_save_work_order(%L, null, 'Rig and move', null, null, 120, null, null)$$,
                       pg_temp.wo('e', 2)), 'Priya takes the day off work order 2');
select is(pg_temp.status('e', 2), 'open', 'no day: open again, at once');
select lives_ok(format($$select public.jobs_save_work_order(%L, null, 'Rig and move', %L, null, 120, null, null)$$,
                       pg_temp.wo('e', 2), pg_temp.shop_today() + 2), 'Priya gives it a day again');
select is(pg_temp.status('e', 2), 'scheduled', 'a day back, supervisor still on: scheduled again');
select lives_ok(format('update public.work_orders set work_on = %L where id = %L', pg_temp.shop_today() + 3, pg_temp.wo('e', 2)),
                'Priya moves it to another day');
select is(pg_temp.status('e', 2), 'scheduled', 'another day: still scheduled');
select throws_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.wo('e', 2)),
                 '23514', 'Take this work order off the schedule before cancelling it.', 'scheduled: not cancelled as it is');
select throws_ok(format('update public.work_orders set status = %L where id = %L', 'open', pg_temp.wo('e', 2)),
                 '42501', 'Use Mark done or Cancel to change a work order''s status.', 'Priya still can''t set the status herself');
select throws_ok(format('select public.jobs_work_order_status_follow(%L)', pg_temp.wo('e', 2)),
                 '42501', null, 'the status call is our side''s only (not app users)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- scheduled -> open

select pg_temp.take('e', 2, 'd1000000-0000-4000-8000-000000000008');
select is(pg_temp.status('e', 2), 'scheduled', 'crew off, supervisor on: still scheduled');
select pg_temp.take('e', 2, 'd1000000-0000-4000-8000-000000000006');
select is(pg_temp.status('e', 2), 'open', 'supervisor off: open again');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.wo('e', 2)), 'open again: Priya can cancel it');
select pg_temp.sign_out();
select pg_temp.put('f', 2, 'd1000000-0000-4000-8000-000000000006', 'supervisor');
select is(pg_temp.status('f', 2), 'scheduled', 'f: work order 2 scheduled');

-- ---------------------------------------------------------------- done and cancelled never move

select pg_temp.put('e', 2, 'd1000000-0000-4000-8000-000000000006', 'supervisor');
select is(pg_temp.status('e', 2), 'cancelled', 'a cancelled work order stays cancelled');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo('f', 2)), 'Priya marks f''s work order 2 done');
select pg_temp.sign_out();
select pg_temp.take('f', 2, 'd1000000-0000-4000-8000-000000000006');
select is(pg_temp.status('f', 2), 'done', 'a done work order stays done when its supervisor goes');
select lives_ok(format('select public.jobs_work_order_status_follow(%L)', gen_random_uuid()), 'no such work order: nothing happens');

select * from finish();
rollback;
