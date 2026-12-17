-- At most 24 hours per person per day (exploratory pass 2026-12-12, E3: the tablet took 99 h in
-- one day and it went onto the invoice). A person's day counts the work that landed: time from
-- applied check-ins, and the time worked of jobs the office marked done for them. Office Mark done
-- over 24 h is refused; a check-in over 24 h is kept as needs review, named (work done offline is
-- never thrown away), so it never reaches the job or the invoice. Exactly 24 h is fine.
-- Dates are the shop's own. Everything is rolled back.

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
create function pg_temp.said(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

-- Before: Tom has no time today or yesterday (so the sums below are this test's own).
select is((select count(*) from public.job_time_entries
           where user_id = 'd1000000-0000-4000-8000-000000000005' and work_on >= pg_temp.shop_today() - 1), 0::bigint,
          'Tom has no time entries today or yesterday in the seed');
select is((select count(*) from public.jobs
           where done_by = 'd1000000-0000-4000-8000-000000000005' and done_on >= pg_temp.shop_today() - 1), 0::bigint,
          'Tom has no jobs done today or yesterday in the seed');

-- Jobs a..e, Hydraulic pump rebuild, scheduled for Tom today (Priya). Tom takes a, b, d, e out; c
-- stays scheduled for the office's Mark done.
create temp table t_jobs (k text primary key, id uuid, checkout_id uuid);
grant select, insert, update on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;
create function pg_temp.co(k text) returns uuid language sql as $$ select checkout_id from t_jobs where t_jobs.k = $1 $$;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Day limit test ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b'), ('c'), ('d'), ('e')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null) from t_jobs;
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
update t_jobs set checkout_id = (public.jobs_check_out(id, 'tab-day')->>'checkout_id')::uuid where k in ('a', 'b', 'd', 'e');
select pg_temp.sign_out();

-- A check-in body: entries (minutes, day) with ids fixed per check-in.
create function pg_temp.body(k text, checkin uuid, done date, entries jsonb) returns jsonb
language sql as $$
  select jsonb_build_object(
    'id', checkin, 'client_id', 'd1000000-0000-4000-8000-000000000000',
    'user_id', 'd1000000-0000-4000-8000-000000000005', 'checkout_id', pg_temp.co(k), 'done_on', done,
    'time_entries', coalesce((select jsonb_agg(jsonb_build_object(
                                 'id', md5(checkin::text || i)::uuid, 'work_on', e->>'day', 'minutes', (e->>'minutes')::int) order by i)
                              from jsonb_array_elements(entries) with ordinality u (e, i)), '[]'),
    'notes', '[]'::jsonb, 'photos', '[]'::jsonb)
$$;
create temp table answers (k text, a jsonb);
grant select, insert on answers to public;
create function pg_temp.day(minutes int, d date) returns jsonb language sql as $$
  select jsonb_build_object('minutes', minutes, 'day', d)
$$;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');

-- b: 10 h today, applied.
insert into answers select 'b', public.jobs_check_in(pg_temp.body('b', 'c1000000-0000-4000-8000-00000000000b',
  pg_temp.shop_today(), jsonb_build_array(pg_temp.day(600, pg_temp.shop_today()))));
select is((select a->>'outcome' from answers where k = 'b'), 'applied', 'b: 10 h today is applied');

-- a: 15 h more today (25 h in all): kept, needs review, named; job a unchanged.
insert into answers select 'a', public.jobs_check_in(pg_temp.body('a', 'c1000000-0000-4000-8000-00000000000a',
  pg_temp.shop_today(), jsonb_build_array(pg_temp.day(540, pg_temp.shop_today()), pg_temp.day(360, pg_temp.shop_today()))));
select is((select a from answers where k = 'a'),
          jsonb_build_object('checkin_id', 'c1000000-0000-4000-8000-00000000000a', 'outcome', 'needs_review',
                             'problems', jsonb_build_array(format('Tom Kowalczyk would have more than 24 hours on %s.', pg_temp.said(pg_temp.shop_today())))),
          'a: 25 h today needs review, the day named');
select is((select status from public.jobs where id = pg_temp.j('a')), 'checked_out', 'a: the job is unchanged (still out)');
select is((select count(*) from public.job_time_entries where checkin_id = 'c1000000-0000-4000-8000-00000000000a'), 2::bigint,
          'a: the time is kept (two entries), for the office to review');

-- d: 24 h 1 min on yesterday alone (the done day is today): named by its own day.
insert into answers select 'd', public.jobs_check_in(pg_temp.body('d', 'c1000000-0000-4000-8000-00000000000d',
  pg_temp.shop_today(), jsonb_build_array(pg_temp.day(1000, pg_temp.shop_today() - 1), pg_temp.day(441, pg_temp.shop_today() - 1))));
select is((select a->'problems' from answers where k = 'd'),
          jsonb_build_array(format('Tom Kowalczyk would have more than 24 hours on %s.', pg_temp.said(pg_temp.shop_today() - 1))),
          'd: 24 h 1 min yesterday needs review, yesterday named');
select pg_temp.sign_out();

-- c: the office marks it done for Tom today. 10 h applied already (b; a needs review doesn't count).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select throws_ok(format('select public.jobs_mark_done(%L, %L, 841, null)', pg_temp.j('c'), pg_temp.shop_today()),
                 '23514', format('Tom Kowalczyk would have more than 24 hours on %s.', pg_temp.said(pg_temp.shop_today())),
                 'c: Mark done with 14 h 1 min (24 h 1 min today) is refused');
select is((select status from public.jobs where id = pg_temp.j('c')), 'scheduled', 'c: the job is unchanged');
select lives_ok(format('select public.jobs_mark_done(%L, %L, 840, null)', pg_temp.j('c'), pg_temp.shop_today()),
                'c: Mark done with 14 h (exactly 24 h today) is fine');
select pg_temp.sign_out();

-- e: 1 more minute today (24 h 1 min, counting the office's 14 h on c): needs review.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
insert into answers select 'e', public.jobs_check_in(pg_temp.body('e', 'c1000000-0000-4000-8000-00000000000e',
  pg_temp.shop_today(), jsonb_build_array(pg_temp.day(1, pg_temp.shop_today()))));
select is((select a->>'outcome' from answers where k = 'e'), 'needs_review',
          'e: one more minute today (the office''s Mark done counts) needs review');
-- The same check-in sent again: the same answer, nothing doubled.
select is(public.jobs_check_in(pg_temp.body('e', 'c1000000-0000-4000-8000-00000000000e',
            pg_temp.shop_today(), jsonb_build_array(pg_temp.day(1, pg_temp.shop_today())))),
          (select a from answers where k = 'e'), 'e: sent again, the same answer');
select pg_temp.sign_out();

-- A single Mark done of more than 24 h on a day with nothing else.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Day limit test f' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_jobs (k, id) select 'f', id from x;
select public.scheduling_assign(pg_temp.j('f'), 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null);
-- Scheduled today, marked done for yesterday (a past day is allowed); yesterday has nothing applied.
select throws_ok(format('select public.jobs_mark_done(%L, %L, %s, null)', pg_temp.j('f'), pg_temp.shop_today() - 1, 99 * 60),
                 '23514', format('Tom Kowalczyk would have more than 24 hours on %s.', pg_temp.said(pg_temp.shop_today() - 1)),
                 'f: Mark done with 99 h on one day is refused');
select pg_temp.sign_out();

select * from finish();
rollback;
