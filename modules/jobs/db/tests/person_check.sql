-- A person approves (outside audit C2; Derek, 2026-12-12; foundation SPEC "A person approves").
-- Every change jobs makes to jobs, job types, their certifications and the next number, and every
-- cancel and mark (scheduled, unscheduled, done, recalled, reviewed), needs a signed-in person:
-- a token with the hbs_agent mark (top level or in app_metadata) is refused, "A person has to do
-- this.", and nothing changes. The same calls without the mark work as today. The tablet's own
-- check-out and check-in stay as they are (the tech themself).
-- Dates are the shop's own. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent text default null) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case agent
      when 'top' then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
      when 'app_metadata' then json_build_object('sub', uid, 'role', 'authenticated',
                                                 'app_metadata', json_build_object('hbs_agent', true))
      else json_build_object('sub', uid, 'role', 'authenticated')
    end::text, true);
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

create temp table t_jobs (k text primary key, id uuid, checkout_id uuid);
grant select, insert, update on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;

-- Priya, a person: jobs a (open) and b..e (scheduled for Tom today). Tom takes d out.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Person check ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b'), ('c'), ('d'), ('e')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null)
  from t_jobs where k <> 'a';
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
update t_jobs set checkout_id = (public.jobs_check_out(id, 'tab-person')->>'checkout_id')::uuid where k = 'd';
select pg_temp.sign_out();

select is((select count(*) from t_jobs), 5::bigint, 'five test jobs');
select is((select status from public.jobs where id = pg_temp.j('b')), 'scheduled', 'b is scheduled for Tom');
select is((select status from public.jobs where id = pg_temp.j('d')), 'checked_out', 'd is out on Tom''s tablet');

-- ---------------------------------------------------------------- Priya with the agent mark: refused

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002', 'top');
select ok(not public.foundation_caller_is_person(), 'the mark makes the caller not a person');
select throws_ok($$insert into public.jobs (customer_id, site_id, job_type_id, description)
                   select c.id, s.id, t.id, 'Agent job' from public.customers c
                   join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
                   join public.job_types t on t.name = 'Hydraulic pump rebuild'
                   where c.name = 'Brant Valley Pumps'$$,
                 '42501', 'A person has to do this.', 'agent: adding a job is refused');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'Changed by agent', pg_temp.j('a')),
                 '42501', 'A person has to do this.', 'agent: changing a job is refused');
select throws_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.j('a'), 'Not needed'),
                 '42501', 'A person has to do this.', 'agent: cancelling a job is refused');
select throws_ok($$select public.jobs_save_job_type(null, 'Agent type', 60, '{}')$$,
                 '42501', 'A person has to do this.', 'agent: saving a job type is refused');
select throws_ok($$insert into public.job_types (client_id, name) values ('d1000000-0000-4000-8000-000000000000', 'Agent type 2')$$,
                 '42501', 'A person has to do this.', 'agent: adding a job type directly is refused');
select throws_ok($$update public.job_numbers set next_number = next_number + 10$$,
                 '42501', 'A person has to do this.', 'agent: changing the next job number is refused');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('a')),
                 '42501', 'A person has to do this.', 'agent: mark scheduled is refused');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('b')),
                 '42501', 'A person has to do this.', 'agent: mark unscheduled is refused');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('b'), pg_temp.shop_today()),
                 '42501', 'A person has to do this.', 'agent: mark done is refused');
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('d'), 'Wrong job'),
                 '42501', 'A person has to do this.', 'agent: recall is refused');
select pg_temp.sign_out();

-- The mark inside app_metadata counts the same.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002', 'app_metadata');
select throws_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.j('a'), 'Not needed'),
                 '42501', 'A person has to do this.', 'agent (app_metadata): cancelling a job is refused');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'Changed by agent', pg_temp.j('a')),
                 '42501', 'A person has to do this.', 'agent (app_metadata): changing a job is refused');
select pg_temp.sign_out();

-- Tom, assigned, with the mark: his own Mark done is refused too.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005', 'top');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('c'), pg_temp.shop_today()),
                 '42501', 'A person has to do this.', 'agent: the assigned tech''s mark done is refused');
-- Audit D3 (Derek 2026-12-24): the tablet's check-out needs a person too.
select throws_ok(format('select public.jobs_check_out(%L, %L)', pg_temp.j('e'), 'tab-person'),
                 '42501', 'A person has to do this.', 'agent: the tablet''s check-out is refused (audit D3)');
select pg_temp.sign_out();

-- Nothing changed.
select is((select array[status, description] from public.jobs where id = pg_temp.j('a')),
          array['open', 'Person check a'], 'a: unchanged');
select is((select status from public.jobs where id = pg_temp.j('b')), 'scheduled', 'b: unchanged');
select is((select status from public.jobs where id = pg_temp.j('c')), 'scheduled', 'c: unchanged');
select is((select status from public.jobs where id = pg_temp.j('d')), 'checked_out', 'd: still out');
select is((select count(*) from public.job_types where name like 'Agent type%'), 0::bigint, 'no job type added');
select is((select count(*) from public.jobs where description = 'Agent job'), 0::bigint, 'no job added');

-- ---------------------------------------------------------------- without the mark: as today

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(public.foundation_caller_is_person(), 'without the mark the caller is a person');
select lives_ok(format('update public.jobs set description = %L where id = %L', 'Changed by Priya', pg_temp.j('a')),
                'Priya changes a job');
select lives_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('d'), 'Wrong job'), 'Priya recalls d');
select lives_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('b'), pg_temp.shop_today()),
                'Priya marks b done');
select lives_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.j('a'), 'Not needed'), 'Priya cancels a');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select lives_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('c'), pg_temp.shop_today()),
                'Tom marks his own job c done');
-- Tom's tablet sends d's work after the recall: kept for review.
select is(public.jobs_check_in(jsonb_build_object(
            'id', 'c2000000-0000-4000-8000-00000000000d', 'client_id', 'd1000000-0000-4000-8000-000000000000',
            'user_id', 'd1000000-0000-4000-8000-000000000005',
            'checkout_id', (select checkout_id from t_jobs where k = 'd'), 'done_on', pg_temp.shop_today(),
            'time_entries', '[]'::jsonb, 'notes', '[]'::jsonb, 'photos', '[]'::jsonb))->>'outcome',
          'needs_review', 'd''s late work needs review');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002', 'top');
select throws_ok($$select public.jobs_review_field_work('c2000000-0000-4000-8000-00000000000d', 'ok')$$,
                 '42501', 'A person has to do this.', 'agent: Reviewed is refused');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select public.jobs_review_field_work('c2000000-0000-4000-8000-00000000000d', 'ok')$$,
                'Priya marks it reviewed');
select pg_temp.sign_out();

select is((select status from public.jobs where id = pg_temp.j('a')), 'cancelled', 'a: cancelled by Priya');
select is((select status from public.jobs where id = pg_temp.j('b')), 'done', 'b: done');
select is((select status from public.jobs where id = pg_temp.j('c')), 'done', 'c: done');

select * from finish();
rollback;
