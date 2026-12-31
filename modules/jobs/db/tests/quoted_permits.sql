-- Explore #17 (Derek decided 2026-12-30, "Yes, add the permit"; SPEC "Explore fix #17"): when a job
-- is made from an accepted quote, each permit line becomes a needed permit on the new job, in the
-- same all-or-nothing step: kind = the line's description, cost in cents, status needed, made by the
-- person who made the job, tied to the work order made from the line's planned work order if any.
-- jobs_add_quoted_permits(job_id, permits jsonb) is called by money's Make job right after
-- jobs_make_job_from_quote; nobody else may run it. Own shop only.
-- This test stands in for money with definer wrappers (owned by the test's postgres), as quotes.sql.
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

-- Grand River: Priya office, Marcus tech. Other Shop: Olive owner.
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v uuid);
grant select, insert, update on t_vals to public;
create function pg_temp.got(k text) returns uuid language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create temp table t_out (k text primary key, v jsonb);
grant select, insert, update on t_out to public;
create function pg_temp.keep(k text, v jsonb) returns void language sql as $$
  insert into t_out values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.out(k text) returns jsonb language sql as $$ select v from t_out where t_out.k = $1 $$;

-- money's stand-in for Make job: the job, then its permits, in one call (one transaction). The
-- permits list names planned work orders by their place in the work order list (wo_n, 1-based),
-- and the stand-in turns that into the work order made from it, as money does with planned_id.
create function pg_temp.make_job(q uuid, cust uuid, site uuid, jt uuid, d text, wos jsonb, permits jsonb) returns jsonb
  language plpgsql security definer as $$
declare
  made jsonb;
  list jsonb := '[]'::jsonb;
  p    jsonb;
begin
  made := public.jobs_make_job_from_quote(q, cust, site, null, jt, d, null, wos);
  for p in select value from jsonb_array_elements(permits) loop
    list := list || jsonb_build_array(jsonb_build_object(
      'description', p -> 'description',
      'cost_cents', p -> 'cost_cents',
      'work_order_id', case when p ? 'wo_n' then made -> 'work_orders' -> ((p ->> 'wo_n')::int - 1) -> 'work_order_id'
                            else coalesce(p -> 'work_order_id', 'null'::jsonb) end));
  end loop;
  perform public.jobs_add_quoted_permits((made ->> 'job_id')::uuid, list);
  return made;
end $$;
-- A permit's cost, read as our side: since audit D6 (20261224100000_jobs_permit_cost.sql) it lives in
-- job_permit_costs (read only with see_cost); job_permits.cost_cents is always empty.
create function pg_temp.cost(p uuid) returns integer language sql security definer as $$
  select c.cost_cents from public.job_permit_costs c where c.permit_id = p $$;
-- money's stand-in calling only the permits half (to try another shop's job).
create function pg_temp.add_permits(j uuid, permits jsonb) returns void
  language plpgsql security definer as $$
begin
  perform public.jobs_add_quoted_permits(j, permits);
end $$;

insert into t_vals
  select 'gr_customer', c.id from public.customers c
  where c.client_id = 'd1000000-0000-4000-8000-000000000000' and c.name = 'Brant Valley Pumps';
insert into t_vals
  select 'gr_site', s.id from public.customer_sites s where s.customer_id = pg_temp.got('gr_customer') and s.name = 'Pump shop';
insert into t_vals
  select 'gr_type', t.id from public.job_types t
  where t.client_id = 'd1000000-0000-4000-8000-000000000000' and t.name = 'Inspection';
insert into t_vals
  select 'os_customer', c.id from public.customers c
  where c.client_id = 'd2000000-0000-4000-8000-000000000000' order by c.name limit 1;
insert into t_vals
  select 'os_site', s.id from public.customer_sites s where s.customer_id = pg_temp.got('os_customer') order by s.name limit 1;
insert into t_vals
  select 'os_type', t.id from public.job_types t
  where t.client_id = 'd2000000-0000-4000-8000-000000000000' and t.archived_at is null order by t.name limit 1;
insert into t_vals
  select 'os_open', j.id from public.jobs j
  where j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.status = 'open' order by j.number limit 1;
insert into t_vals
  select 'gr_other_wo', w.id from public.work_orders w join public.jobs j on j.id = w.job_id
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347 and w.number = 1;
insert into t_vals values ('q1', 'f1000000-0000-4000-8000-000000001701'),
                          ('q2', 'f1000000-0000-4000-8000-000000001702'),
                          ('q3', 'f1000000-0000-4000-8000-000000001703'),
                          ('q4', 'f2000000-0000-4000-8000-000000001704');

select ok(pg_temp.got('gr_customer') is not null and pg_temp.got('gr_site') is not null and pg_temp.got('gr_type') is not null
          and pg_temp.got('os_customer') is not null and pg_temp.got('os_site') is not null and pg_temp.got('os_type') is not null
          and pg_temp.got('os_open') is not null and pg_temp.got('gr_other_wo') is not null,
          'the seed has what this test needs');
select is((select version from public.module_versions where module = 'jobs'), '0.10.12',
          'version: jobs 0.10.12 (quoted permit lines become permits, explore #17)');

-- ---------------------------------------------------------------- nobody but money calls it

select has_function('public', 'jobs_add_quoted_permits', array['uuid', 'jsonb'], 'jobs_add_quoted_permits(uuid, jsonb) exists');
select ok(coalesce((select not has_function_privilege('anon', f, 'execute')
                           and not has_function_privilege('authenticated', f, 'execute')
                           and not has_function_privilege('service_role', f, 'execute')
                    from (select to_regprocedure('public.jobs_add_quoted_permits(uuid, jsonb)') as f) x where f is not null), false),
          'nobody signed in (or anon, or service_role) may run it directly');
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format($$ select public.jobs_add_quoted_permits(%L, '[]') $$, pg_temp.got('os_open')),
                 '42501', null, 'a signed-in person can''t call it directly');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- two permit lines, one under WO 2

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format($$ select pg_temp.keep('j1', pg_temp.make_job(%L, %L, %L, %L, 'Pump house rebuild',
                          '[{"planned_id": "a1", "title": "Tear out"}, {"planned_id": "a2", "title": "Wire new panel"}]',
                          '[{"description": "Building permit", "cost_cents": 25000},
                            {"description": "Electrical permit", "cost_cents": 12050, "wo_n": 2}]')) $$,
                        pg_temp.got('q1'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'), pg_temp.got('gr_type')),
                'Make job with two permit lines: made');
select is((select array_agg(format('%s|%s|%s|%s', p.kind, pg_temp.cost(p.id), p.status, p.created_by) order by p.kind)
           from public.job_permits p where p.job_id = (pg_temp.out('j1') ->> 'job_id')::uuid),
          array[format('Building permit|25000|needed|%s', pg_temp.priya()), format('Electrical permit|12050|needed|%s', pg_temp.priya())],
          'two needed permits, with the lines'' words and cost, made by Priya');
select is((select array_agg(w.number order by w.number) from public.job_permit_work_orders pw
           join public.job_permits p on p.id = pw.permit_id join public.work_orders w on w.id = pw.work_order_id
           where p.job_id = (pg_temp.out('j1') ->> 'job_id')::uuid and p.kind = 'Electrical permit'),
          array[2], 'the electrical permit is tied to WO 2, the work order made from its planned one');
select is((select count(*)::int from public.job_permit_work_orders pw join public.job_permits p on p.id = pw.permit_id
           where p.job_id = (pg_temp.out('j1') ->> 'job_id')::uuid and p.kind = 'Building permit'),
          0, 'the building permit (no work order) is tied to none');
select is((select array_agg(x.message order by x.position) from public.jobs_work_order_warnings_v1 x
           where x.work_order_id = (pg_temp.out('j1') -> 'work_orders' -> 1 ->> 'work_order_id')::uuid and x.kind = 'permit'),
          array['Electrical permit isn''t approved yet.'], 'WO 2 warns that its permit isn''t approved yet (a warning, never a block)');

-- ---------------------------------------------------------------- no permit lines, no permits

select lives_ok(format($$ select pg_temp.keep('j2', pg_temp.make_job(%L, %L, %L, %L, 'Straight call', '[]', '[]')) $$,
                        pg_temp.got('q2'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'), pg_temp.got('gr_type')),
                'Make job with no permit lines: made');
select is((select count(*)::int from public.job_permits p where p.job_id = (pg_temp.out('j2') ->> 'job_id')::uuid), 0,
          'no permit lines, no permits');

-- ---------------------------------------------------------------- a failed Make job leaves nothing

select pg_temp.keep('before', to_jsonb((select count(*) from public.job_permits)));
select throws_ok(format($$ select pg_temp.make_job(%L, %L, %L, %L, 'Bad permit line', '[]',
                          jsonb_build_array(jsonb_build_object('description', 'Gas permit', 'cost_cents', 5000,
                                                               'work_order_id', %L))) $$,
                        pg_temp.got('q3'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'), pg_temp.got('gr_type'),
                        pg_temp.got('gr_other_wo')),
                 null, null, 'a permit line tied to another job''s work order: Make job fails');
select is((select count(*)::int from public.jobs where quote_id = pg_temp.got('q3')), 0, 'the failed Make job left no job');
select is((select count(*) from public.job_permits), (pg_temp.out('before') #>> '{}')::bigint, 'and no permit');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a tech, and the wall

select pg_temp.sign_in(pg_temp.marcus());
select throws_ok(format($$ select pg_temp.add_permits(%L, '[{"description": "Hot work permit", "cost_cents": 0}]') $$,
                        (pg_temp.out('j2') ->> 'job_id')),
                 '42501', null, 'a tech (no jobs changes) can''t add them, even through Make job');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.olive());
select throws_ok(format($$ select pg_temp.add_permits(%L, '[{"description": "Their permit", "cost_cents": 100}]') $$,
                        (pg_temp.out('j2') ->> 'job_id')),
                 '42501', 'This record belongs to another business.', 'Other Shop''s Make job never touches Grand River''s jobs');
select lives_ok(format($$ select pg_temp.keep('j4', pg_temp.make_job(%L, %L, %L, %L, 'Other Shop quote', '[]',
                          '[{"description": "Road permit", "cost_cents": 900}]')) $$,
                        pg_temp.got('q4'), pg_temp.got('os_customer'), pg_temp.got('os_site'), pg_temp.got('os_type')),
                'Other Shop''s own Make job with a permit line: made');
select is((select array_agg(format('%s|%s', p.kind, p.client_id)) from public.job_permits p
           where p.job_id = (pg_temp.out('j4') ->> 'job_id')::uuid),
          array['Road permit|d2000000-0000-4000-8000-000000000000'], 'its permit is on its own job, in its own business');
select pg_temp.sign_out();

select is((select count(*)::int from public.job_permits p where p.job_id = (pg_temp.out('j2') ->> 'job_id')::uuid), 0,
          'Grand River''s job still has no permits');

select * from finish();
rollback;
