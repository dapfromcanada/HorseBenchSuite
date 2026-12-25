-- Audit D9, first point (2026-12-24): a work order can't be put on a past day by an app person.
-- As Priya, a direct update put work order 2 of job 1352 on a past day and it saved. Now: refused
-- with "Choose today or a later day." on a new work order or when the day changes; a work order
-- already in the past keeps taking title changes; our side is not stopped. Everything is rolled back.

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
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create temp table t_vals (k text primary key, v uuid);
grant select, insert, update on t_vals to public;
create function pg_temp.got(k text) returns uuid language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.day_of(k text) returns date language sql security definer as $$
  select work_on from public.work_orders where id = pg_temp.got(k) $$;
grant execute on function pg_temp.day_of(text) to public;

-- A job and its work order 2 (Priya), in a week.
select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Past day check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', j.id from j;
insert into t_vals (k, v) values ('wo', public.jobs_save_work_order(null, pg_temp.got('job'), 'Second', pg_temp.today() + 7,
                                  null, null, null, '{}'));
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the audit's case: a direct update
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format('update public.work_orders set work_on = %L where id = %L', pg_temp.today() - 7, pg_temp.got('wo')),
                 '23514', 'Choose today or a later day.', 'a direct update to a past day is refused');
select throws_ok(format('update public.work_orders set work_on = %L where id = %L', pg_temp.today() - 1, pg_temp.got('wo')),
                 '23514', 'Choose today or a later day.', 'yesterday is refused');
select is(pg_temp.day_of('wo'), pg_temp.today() + 7, 'the day is left as it was');
select lives_ok(format('update public.work_orders set work_on = %L where id = %L', pg_temp.today(), pg_temp.got('wo')),
                'today is saved');
select is(pg_temp.day_of('wo'), pg_temp.today(), 'today, kept');

-- ---------------------------------------------------------------- the form's functions
select throws_ok(format($$select public.jobs_save_work_order(%L, %L, 'Second', %L, null, null, null, '{}')$$,
                        pg_temp.got('wo'), pg_temp.got('job'), pg_temp.today() - 3),
                 '23514', 'Choose today or a later day.', 'the Work order form: a past day is refused');
select throws_ok(format($$select public.jobs_save_work_order(null, %L, 'Third', %L, null, null, null, '{}')$$,
                        pg_temp.got('job'), pg_temp.today() - 1),
                 '23514', 'Choose today or a later day.', 'a new work order on a past day is refused');
select throws_ok(format('insert into public.work_orders (client_id, job_id, title, work_on) values (%L, %L, %L, %L)',
                        'd1000000-0000-4000-8000-000000000000', pg_temp.got('job'), 'Direct', pg_temp.today() - 1),
                 '23514', 'Choose today or a later day.', 'a direct insert on a past day is refused');
select lives_ok(format($$select public.jobs_save_work_order(null, %L, 'No day yet', null, null, null, null, '{}')$$, pg_temp.got('job')),
                'a work order with no day is fine');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a work order already in the past
update public.work_orders set work_on = pg_temp.today() - 10 where id = pg_temp.got('wo');
select is(pg_temp.day_of('wo'), pg_temp.today() - 10, 'our side can put a day in the past (the seed, the functions)');
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format($$update public.work_orders set title = 'Second, renamed', notes = 'Still fine' where id = %L$$, pg_temp.got('wo')),
                'a past work order''s title and notes can still change');
select lives_ok(format('update public.work_orders set work_on = %L where id = %L', pg_temp.today() - 10, pg_temp.got('wo')),
                'saving the same past day again is not a change');
select throws_ok(format('update public.work_orders set work_on = %L where id = %L', pg_temp.today() - 9, pg_temp.got('wo')),
                 '23514', 'Choose today or a later day.', 'moving it to another past day is refused');
select lives_ok(format('update public.work_orders set work_on = %L where id = %L', pg_temp.today() + 1, pg_temp.got('wo')),
                'moving it to tomorrow is fine');
select pg_temp.sign_out();

select * from finish();
rollback;
