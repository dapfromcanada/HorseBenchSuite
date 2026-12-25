-- Audit D3 (Derek 2026-12-24, DECISIONS: "All changes AI makes need to be OK'd by us"): every jobs
-- function that changes data refuses an agent's token (foundation_caller_is_person() false) with
-- "A person has to do this." (42501), and nothing changes. The audit measured jobs_check_out and
-- the check-in going through for Tom's agent-marked token. Each call below would change something
-- for a person (shown first where it matters). Every jobs table also refuses an agent's direct
-- write. Our side (no token) is never stopped. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- A person, or (agent) the same person's token with the agent mark in app_metadata.
create function pg_temp.sign_in(uid uuid, agent boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when agent then json_build_object('sub', uid, 'role', 'authenticated', 'app_metadata', json_build_object('hbs_agent', true))
         else json_build_object('sub', uid, 'role', 'authenticated') end::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.dana() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.tom() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create temp table t_vals (k text primary key, v uuid);
grant select, insert, update on t_vals to public;
create function pg_temp.got(k text) returns uuid language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.wo(job text, n integer) returns uuid language sql as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.got(job) and w.number = n $$;

-- The words, and the check that a call is refused with them.
create function pg_temp.refused(q text, what text) returns text language sql as $$
  select throws_ok(q, '42501', 'A person has to do this.', 'agent refused: ' || what) $$;

-- ---------------------------------------------------------------- setup, by people
-- Jobs a..e: Hydraulic pump rebuild, Tom today (a, b, c scheduled; d open; e scheduled then put
-- back to open with its assignment kept by scheduling). b is out on Tom's tablet and recalled, then
-- checked in: its work waits for review. c is out on Tom's tablet.
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Person check ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild' and t.client_id = c.client_id
  cross join (values ('a'), ('b'), ('c'), ('d')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_vals (k, v) select right(description, 1), id from x;
select public.scheduling_assign(pg_temp.got(k), pg_temp.tom(), pg_temp.today(), null, null) from (values ('a'), ('b'), ('c')) g (k);
-- WO 2 (ours) and WO 3 (outside) on job a.
insert into t_vals (k, v) values ('wo2', public.jobs_save_work_order_plan(null, pg_temp.got('a'), 'Second', pg_temp.today() + 5,
                                  null, null, null, '{}', 'ours', '{}', null, null, null));
insert into t_vals (k, v) values ('wo3', public.jobs_save_work_order_plan(null, pg_temp.got('a'), 'Outside', pg_temp.today() + 5,
                                  null, null, null, '{}', 'outside', '{}', null, null, null));
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.tom());
insert into t_vals (k, v) values ('co_b', (public.jobs_check_out(pg_temp.got('b'), 'tab-p')->>'checkout_id')::uuid);
insert into t_vals (k, v) values ('co_c', (public.jobs_check_out(pg_temp.got('c'), 'tab-p')->>'checkout_id')::uuid);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select public.jobs_mark_recalled(pg_temp.got('b'), 'Wrong job');
select pg_temp.sign_out();

-- A check-in body as the tablet sends it.
create function pg_temp.body(co text, checkin uuid) returns jsonb language sql as $$
  select jsonb_build_object(
    'id', checkin, 'client_id', 'd1000000-0000-4000-8000-000000000000', 'user_id', 'd1000000-0000-4000-8000-000000000005',
    'checkout_id', pg_temp.got(co), 'done_on', pg_temp.today(),
    'time_entries', jsonb_build_array(jsonb_build_object('id', md5(checkin::text || 't')::uuid, 'work_on', pg_temp.today(), 'minutes', 60)),
    'notes', '[]'::jsonb, 'photos', '[]'::jsonb) $$;
select pg_temp.sign_in(pg_temp.tom());
select public.jobs_check_in(pg_temp.body('co_b', 'c0000000-0000-4000-8000-0000000000b1'));
select pg_temp.sign_out();
insert into t_vals (k, v) values ('checkin_b', 'c0000000-0000-4000-8000-0000000000b1');
select ok(exists (select 1 from public.job_checkins where id = pg_temp.got('checkin_b')), 'setup: b''s recalled work came in');

-- Counts that must not move while the agents try (as our side).
create temp table before_counts as
  select (select count(*) from public.jobs) as jobs, (select count(*) from public.work_orders) as wos,
         (select count(*) from public.job_types) as types, (select count(*) from public.job_permits) as permits,
         (select count(*) from public.job_checkouts) as checkouts, (select count(*) from public.job_checkins) as checkins,
         (select count(*) from public.job_time_entries) as times,
         (select string_agg(id || status, ',' order by id) from public.jobs) as statuses,
         (select string_agg(id || status, ',' order by id) from public.work_orders) as wo_statuses,
         (select string_agg(client_id || coalesce(work_orders_on::text, '') || coalesce(time_per_person_on::text, ''), ',')
            from public.jobs_settings) as settings;
grant select on before_counts to public;

-- ---------------------------------------------------------------- the office's functions (Priya's agent)
select pg_temp.sign_in(pg_temp.priya(), true);
select ok(not public.foundation_caller_is_person(), 'setup: Priya''s agent token is not a person');
select pg_temp.refused(format($$insert into public.jobs (customer_id, site_id, job_type_id, description)
  select customer_id, site_id, job_type_id, 'Agent job' from public.jobs where id = %L$$, pg_temp.got('a')), 'add a job directly');
select pg_temp.refused(format($$update public.jobs set description = 'Agent edit' where id = %L$$, pg_temp.got('a')), 'edit a job directly');
select pg_temp.refused($$select public.jobs_save_job_type(null, 'Agent type', 60, '{}')$$, 'jobs_save_job_type');
select pg_temp.refused(format($$select public.jobs_save_work_order(null, %L, 'Agent WO', %L, null, null, null, '{}')$$,
                              pg_temp.got('a'), pg_temp.today() + 5), 'jobs_save_work_order');
select pg_temp.refused(format($$select public.jobs_save_work_order_plan(null, %L, 'Agent plan', %L, null, null, null, '{}', 'ours', '{}')$$,
                              pg_temp.got('a'), pg_temp.today() + 5), 'jobs_save_work_order_plan (10)');
select pg_temp.refused(format($$select public.jobs_save_work_order_plan(null, %L, 'Agent plan', %L, null, null, null, '{}', 'ours', '{}', null, null, null)$$,
                              pg_temp.got('a'), pg_temp.today() + 5), 'jobs_save_work_order_plan (13)');
select pg_temp.refused(format($$select public.jobs_set_waits_for(%L, array[%L]::uuid[])$$, pg_temp.got('wo2'), pg_temp.wo('a', 1)),
                       'jobs_set_waits_for');
select pg_temp.refused(format($$select public.jobs_save_permit(null, %L, 'Agent permit', null, null, null, 'needed', null, null, null, '{}')$$,
                              pg_temp.got('a')), 'jobs_save_permit');
select pg_temp.refused(format($$select public.jobs_set_work_order_kind(%L, 'client')$$, pg_temp.got('wo2')), 'jobs_set_work_order_kind');
select pg_temp.refused(format($$select public.jobs_set_work_order_vendor(%L, null, %L)$$, pg_temp.got('wo3'), pg_temp.today() + 30),
                       'jobs_set_work_order_vendor');
select pg_temp.refused(format($$select public.jobs_set_work_order_vendor_cost(%L, 100)$$, pg_temp.got('wo3')), 'jobs_set_work_order_vendor_cost');
select pg_temp.refused(format($$select public.jobs_cancel_work_order(%L)$$, pg_temp.got('wo2')), 'jobs_cancel_work_order');
select pg_temp.refused(format($$select public.jobs_cancel(%L, 'Agent says so')$$, pg_temp.got('d')), 'jobs_cancel');
select pg_temp.refused(format($$select public.jobs_mark_unscheduled(%L)$$, pg_temp.got('a')), 'jobs_mark_unscheduled');
select pg_temp.refused(format($$select public.jobs_mark_done(%L, %L, 60, null)$$, pg_temp.got('a'), pg_temp.today()), 'jobs_mark_done');
select pg_temp.refused(format($$select public.jobs_mark_work_order_done(%L)$$, pg_temp.wo('a', 1)), 'jobs_mark_work_order_done');
select pg_temp.refused(format($$select public.jobs_mark_recalled(%L, 'Agent recall')$$, pg_temp.got('c')), 'jobs_mark_recalled');
select pg_temp.refused(format($$select public.jobs_mark_work_order_recalled(%L, 'Agent recall')$$, pg_temp.wo('c', 1)),
                       'jobs_mark_work_order_recalled');
select pg_temp.refused(format($$select public.jobs_review_field_work(%L, 'Agent reviewed')$$, pg_temp.got('checkin_b')),
                       'jobs_review_field_work');
select pg_temp.sign_out();
-- The two switches are admin only: Dana's agent.
select pg_temp.sign_in(pg_temp.dana(), true);
select pg_temp.refused($$select public.jobs_set_time_per_person_on(not public.jobs_time_per_person_on())$$, 'jobs_set_time_per_person_on');
select pg_temp.refused($$select public.jobs_set_work_orders_on(not public.jobs_work_orders_on())$$, 'jobs_set_work_orders_on');
select pg_temp.sign_out();

-- Mark scheduled: its person check (audit C2) comes before it looks at the job.
select pg_temp.sign_in(pg_temp.priya(), true);
select pg_temp.refused(format($$select public.jobs_mark_scheduled(%L)$$, pg_temp.got('a')), 'jobs_mark_scheduled');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the tablet's functions (Tom's agent)
select pg_temp.sign_in(pg_temp.tom(), true);
select pg_temp.refused(format($$select public.jobs_check_out(%L, 'tab-agent')$$, pg_temp.got('a')), 'jobs_check_out');
select pg_temp.refused(format($$select public.jobs_check_out_work_order(%L, 'tab-agent')$$, pg_temp.wo('a', 1)), 'jobs_check_out_work_order');
select pg_temp.refused(format($$select public.jobs_check_in(%L::jsonb)$$, pg_temp.body('co_c', 'c0000000-0000-4000-8000-0000000000c1')),
                       'jobs_check_in');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- nothing changed
select is((select row(jobs, wos, types, permits, checkouts, checkins, times, statuses, wo_statuses, settings)::text from before_counts),
          (select row((select count(*) from public.jobs), (select count(*) from public.work_orders), (select count(*) from public.job_types),
                      (select count(*) from public.job_permits), (select count(*) from public.job_checkouts),
                      (select count(*) from public.job_checkins), (select count(*) from public.job_time_entries),
                      (select string_agg(id || status, ',' order by id) from public.jobs),
                      (select string_agg(id || status, ',' order by id) from public.work_orders),
                      (select string_agg(client_id || coalesce(work_orders_on::text, '') || coalesce(time_per_person_on::text, ''), ',')
                         from public.jobs_settings))::text),
          'nothing changed while the agents tried');

-- ---------------------------------------------------------------- every jobs table, and people still can
select is((select array_agg(t order by t) from unnest(array['job_checkins', 'job_checkouts', 'job_notes', 'job_numbers', 'job_permit_costs',
             'job_permit_work_orders', 'job_permits', 'job_photos', 'job_time_entries', 'job_type_certifications', 'job_types', 'jobs',
             'jobs_settings', 'work_order_certifications', 'work_order_documents', 'work_order_vendor_costs', 'work_order_waits_for',
             'work_orders']) t
           where not exists (select 1 from pg_trigger g where g.tgrelid = ('public.' || t)::regclass and g.tgname = 'jobs_rules_person')),
          null::text[], 'every jobs table has the person rule (jobs_rules_person)');

select pg_temp.sign_in(pg_temp.tom());
select lives_ok(format($$select public.jobs_check_out(%L, 'tab-p')$$, pg_temp.got('a')), 'a person (Tom) still takes work out');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format($$select public.jobs_save_work_order(null, %L, 'Person WO', %L, null, null, null, '{}')$$,
                       pg_temp.got('d'), pg_temp.today() + 5), 'a person (Priya) still saves a work order');
select pg_temp.sign_out();
select lives_ok(format($$update public.jobs set description = 'Changed by our side' where id = %L$$, pg_temp.got('d')),
                'our side (no token) is never stopped');

select * from finish();
rollback;
