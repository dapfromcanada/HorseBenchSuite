-- Phase 5 slice 5.5 (Derek approved 2026-12-21; oversight/SPEC_DRAFT_5_5_quotes.md and jobs SPEC
-- "Slice 5.5"): a job made from an accepted quote, an accepted change order's work orders, both
-- ways, own shop only. Money calls both functions from its own security definer functions; this
-- test stands in for money with two definer wrappers (owned by the test's postgres).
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

-- Grand River: Dana admin, Priya office, Marcus tech. Other Shop: Olive owner.
create function pg_temp.dana() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v uuid);
grant select, insert, update on t_vals to public;
create function pg_temp.got(k text) returns uuid language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create temp table t_out (k text primary key, v jsonb);
grant select, insert, update on t_out to public;
create function pg_temp.out(k text) returns jsonb language sql as $$ select v from t_out where t_out.k = $1 $$;

-- money's stand-ins: definer functions that call jobs' two functions as the signed-in person.
create function pg_temp.make(q uuid, cust uuid, site uuid, eq uuid, jt uuid, d text, wos jsonb) returns jsonb
  language sql security definer as $$
  select public.jobs_make_job_from_quote(q, cust, site, eq, jt, d, null, wos) $$;
create function pg_temp.add_co(j uuid, co uuid, wos jsonb) returns jsonb
  language sql security definer as $$
  select public.jobs_add_change_order_work_orders(j, co, wos) $$;

-- The places, job types and vendors, read as our side.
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
insert into public.vendors (id, client_id, name, kind) values
  ('e1000000-0000-4000-8000-0000000005b1', 'd1000000-0000-4000-8000-000000000000', 'Mold Away (test)', 'contractor'),
  ('e2000000-0000-4000-8000-0000000005b2', 'd2000000-0000-4000-8000-000000000000', 'Other Shop Cranes (test 5.5)', 'rental');
insert into t_vals values ('gr_vendor', 'e1000000-0000-4000-8000-0000000005b1'),
                          ('os_vendor', 'e2000000-0000-4000-8000-0000000005b2'),
                          ('quote', 'f1000000-0000-4000-8000-000000000551'),
                          ('quote2', 'f1000000-0000-4000-8000-000000000552'),
                          ('co1', 'f1000000-0000-4000-8000-0000000005c1'),
                          ('p1', 'f1000000-0000-4000-8000-0000000005a1'),
                          ('p2', 'f1000000-0000-4000-8000-0000000005a2'),
                          ('p3', 'f1000000-0000-4000-8000-0000000005a3'),
                          ('p4', 'f1000000-0000-4000-8000-0000000005a4'),
                          ('p5', 'f1000000-0000-4000-8000-0000000005a5');
insert into t_vals
  select 'gr_done', j.id from public.jobs j
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.status = 'done' order by j.number limit 1;
insert into t_vals
  select 'gr_cancelled', j.id from public.jobs j
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.status = 'cancelled' order by j.number limit 1;
insert into t_vals
  select 'os_open', j.id from public.jobs j
  where j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.status = 'open' order by j.number limit 1;

select ok(pg_temp.got('gr_customer') is not null and pg_temp.got('gr_site') is not null and pg_temp.got('gr_type') is not null
          and pg_temp.got('os_customer') is not null and pg_temp.got('os_site') is not null and pg_temp.got('os_type') is not null
          and pg_temp.got('gr_done') is not null and pg_temp.got('gr_cancelled') is not null and pg_temp.got('os_open') is not null,
          'the seed has what this test needs');

-- ---------------------------------------------------------------- existing jobs keep a blank quote

select is((select count(*) from public.jobs where quote_id is not null), 0::bigint, 'every existing job has a blank quote');
select is((select count(*) from public.work_orders where change_order_id is not null), 0::bigint,
          'no existing work order came from a change order');
select is((select version from public.module_versions where module = 'jobs'), '0.10.10', 'version: jobs 0.10.10');

-- ---------------------------------------------------------------- nobody but money calls them

select pg_temp.sign_in(pg_temp.priya());
select throws_ok($$ select public.jobs_make_job_from_quote(pg_temp.got('quote'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Straight call', null, '[]') $$,
                 '42501', null, 'the app can''t call jobs_make_job_from_quote itself (money calls it)');
select throws_ok($$ select public.jobs_add_change_order_work_orders(pg_temp.got('gr_done'), pg_temp.got('co1'), '[]') $$,
                 '42501', null, 'nor jobs_add_change_order_work_orders');
select pg_temp.sign_out();
select ok(not has_function_privilege('anon', 'public.jobs_make_job_from_quote(uuid, uuid, uuid, uuid, uuid, text, date, jsonb)', 'execute')
          and not has_function_privilege('authenticated', 'public.jobs_make_job_from_quote(uuid, uuid, uuid, uuid, uuid, text, date, jsonb)', 'execute')
          and not has_function_privilege('service_role', 'public.jobs_make_job_from_quote(uuid, uuid, uuid, uuid, uuid, text, date, jsonb)', 'execute')
          and not has_function_privilege('anon', 'public.jobs_add_change_order_work_orders(uuid, uuid, jsonb)', 'execute')
          and not has_function_privilege('authenticated', 'public.jobs_add_change_order_work_orders(uuid, uuid, jsonb)', 'execute')
          and not has_function_privilege('service_role', 'public.jobs_add_change_order_work_orders(uuid, uuid, jsonb)', 'execute'),
          'execute is closed to anon, authenticated and service_role');

-- ---------------------------------------------------------------- make a job: the yes way (Priya)

select pg_temp.sign_in(pg_temp.priya());
select lives_ok($$ insert into t_out select 'made', pg_temp.make(pg_temp.got('quote'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Basement mold clean-up',
                    jsonb_build_array(
                      jsonb_build_object('planned_id', pg_temp.got('p1'), 'title', 'Tear out walls', 'kind', 'ours', 'vendor_id', null),
                      jsonb_build_object('planned_id', pg_temp.got('p2'), 'title', 'Mold removal', 'kind', 'outside', 'vendor_id', pg_temp.got('gr_vendor')),
                      jsonb_build_object('planned_id', pg_temp.got('p3'), 'title', 'Customer empties the room', 'kind', 'client'))) $$,
                'an office person makes a job from an accepted quote with three work orders');
insert into t_vals select 'job', (pg_temp.out('made') ->> 'job_id')::uuid;

select is((select quote_id from public.jobs where id = pg_temp.got('job')), pg_temp.got('quote'), 'the job holds its quote');
select is((select quote_id from public.jobs_job_v1 where id = pg_temp.got('job')), pg_temp.got('quote'), 'jobs_job_v1 shows quote_id');
select is((select number from public.jobs where id = pg_temp.got('job')), (pg_temp.out('made') ->> 'job_number')::integer,
          'the answer gives the job number');
select is((select row(customer_id, site_id, job_type_id, description, status, created_by)::text from public.jobs where id = pg_temp.got('job')),
          row(pg_temp.got('gr_customer'), pg_temp.got('gr_site'), pg_temp.got('gr_type'), 'Basement mold clean-up', 'open', pg_temp.priya())::text,
          'the job has the quote''s customer, site, job type and title, open, made by Priya');
select results_eq($$ select number, title, kind, status, work_on is null, change_order_id is null
                     from public.work_order_v1 where job_id = pg_temp.got('job') order by number $$,
                  $$ values (1, 'Tear out walls', 'ours', 'open', true, true),
                            (2, 'Mold removal', 'outside', 'open', true, true),
                            (3, 'Customer empties the room', 'client', 'open', true, true) $$,
                  'work orders 1 to 3 in the quote''s order, open, no day');
select is((select vendor_id from public.work_orders where job_id = pg_temp.got('job') and number = 2), pg_temp.got('gr_vendor'),
          'the outside work order has its vendor');
select results_eq($$ select (e ->> 'planned_id')::uuid, (e ->> 'number')::integer, (e ->> 'work_order_id')::uuid
                     from jsonb_array_elements(pg_temp.out('made') -> 'work_orders') e order by (e ->> 'number')::integer $$,
                  $$ select v, w.number, w.id from (values ('p1', 1), ('p2', 2), ('p3', 3)) x(k, n)
                     join t_vals t on t.k = x.k
                     join public.work_orders w on w.job_id = pg_temp.got('job') and w.number = x.n
                     order by w.number $$,
                  'the answer maps each expected work order to its work order and number');

-- ---------------------------------------------------------------- make a job: the no ways

select throws_ok($$ select pg_temp.make(pg_temp.got('quote'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Again', '[]') $$,
                 '23505', format('This quote already has job %s.', (pg_temp.out('made') ->> 'job_number')),
                 'a quote makes one job only');
select throws_ok($$ select pg_temp.make(pg_temp.got('quote2'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, null, 'No type', '[]') $$,
                 '23502', 'Pick a job type for this quote before making the job.', 'a quote with no job type is refused');
select throws_ok($$ select pg_temp.make(pg_temp.got('quote2'), pg_temp.got('os_customer'), pg_temp.got('os_site'),
                    null, pg_temp.got('gr_type'), 'Their customer', '[]') $$,
                 '42501', 'This record belongs to another business.', 'another business''s customer is refused (customers'' check)');
select throws_ok($$ select pg_temp.make(pg_temp.got('quote2'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('os_type'), 'Their job type', '[]') $$,
                 '42501', 'This record belongs to another business.', 'another business''s job type is refused');
select throws_ok($$ select pg_temp.make(pg_temp.got('quote2'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Their vendor',
                    jsonb_build_array(jsonb_build_object('title', 'Crane', 'kind', 'outside', 'vendor_id', pg_temp.got('os_vendor')))) $$,
                 '42501', 'That vendor isn''t in your business.', 'another business''s vendor is refused (customers'' check)');
select throws_ok($$ select pg_temp.make(pg_temp.got('quote2'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Vendor on ours',
                    jsonb_build_array(jsonb_build_object('title', 'Ours', 'kind', 'ours', 'vendor_id', pg_temp.got('gr_vendor')))) $$,
                 '23514', 'Only outside work orders have a vendor.', 'a vendor only on outside work');
select is((select count(*) from public.jobs where quote_id = pg_temp.got('quote2')), 0::bigint,
          'nothing was kept from the refused tries (all or nothing)');

-- No list: work order 1 only, titled with the description.
select lives_ok($$ insert into t_out select 'plain', pg_temp.make(pg_temp.got('quote2'), pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Q-2032', '[]') $$,
                'a quote with no expected work orders makes a job');
select results_eq($$ select number, title, kind from public.work_orders
                     where job_id = (pg_temp.out('plain') ->> 'job_id')::uuid order by number $$,
                  $$ values (1, 'Q-2032', 'ours') $$,
                  'work order 1 only, titled after the quote');
select is(pg_temp.out('plain') -> 'work_orders', '[]'::jsonb, 'and nothing to map');

-- A tech can't.
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select throws_ok($$ select pg_temp.make('f1000000-0000-4000-8000-000000000553', pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Tech try', '[]') $$,
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t make a job from a quote');
select throws_ok($$ select pg_temp.add_co(pg_temp.got('job'), pg_temp.got('co1'), '[]') $$,
                 '42501', 'Only an admin or office staff can change jobs.', 'nor add a change order''s work orders');
select pg_temp.sign_out();

-- Nobody signed in can't.
select throws_ok($$ select pg_temp.make('f1000000-0000-4000-8000-000000000554', pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Nobody', '[]') $$,
                 '42501', 'Only an admin or office staff can change jobs.', 'nobody signed in can''t');

-- Work orders off: more than one is refused; none makes work order 1.
select pg_temp.sign_in(pg_temp.dana());
select public.jobs_set_work_orders_on(false);
select throws_ok($$ select pg_temp.make('f1000000-0000-4000-8000-000000000555', pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Off',
                    '[{"title": "One"}, {"title": "Two"}]') $$,
                 '23514', 'Work orders are turned off. Turn them on in Settings to make more than one.',
                 'work orders off: a list of two is refused');
select lives_ok($$ insert into t_out select 'off', pg_temp.make('f1000000-0000-4000-8000-000000000555', pg_temp.got('gr_customer'),
                    pg_temp.got('gr_site'), null, pg_temp.got('gr_type'), 'Off', '[]') $$,
                'work orders off: no list makes the job');
select is((select count(*) from public.work_orders where job_id = (pg_temp.out('off') ->> 'job_id')::uuid), 1::bigint,
          'with work order 1 only');
select throws_ok($$ select pg_temp.add_co(pg_temp.got('job'), pg_temp.got('co1'), '[{"title": "More"}]') $$,
                 '23514', 'Work orders are turned off. Turn them on in Settings to make more than one.',
                 'work orders off: a change order adds none');
select public.jobs_set_work_orders_on(true);
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a change order's work orders

select pg_temp.sign_in(pg_temp.priya());
select lives_ok($$ insert into t_out select 'co', pg_temp.add_co(pg_temp.got('job'), pg_temp.got('co1'),
                    jsonb_build_array(
                      jsonb_build_object('planned_id', pg_temp.got('p4'), 'title', 'Extra anchor bolts', 'kind', 'ours'),
                      jsonb_build_object('planned_id', pg_temp.got('p5'), 'title', 'Second mold pass', 'kind', 'outside',
                                         'vendor_id', pg_temp.got('gr_vendor')))) $$,
                'an accepted change order adds its work orders');
select results_eq($$ select number, title, kind, status, work_on is null, change_order_id
                     from public.work_order_v1 where job_id = pg_temp.got('job') and number > 3 order by number $$,
                  $$ values (4, 'Extra anchor bolts', 'ours', 'open', true, pg_temp.got('co1')),
                            (5, 'Second mold pass', 'outside', 'open', true, pg_temp.got('co1')) $$,
                  'numbered after the job''s last, open, no day, from the change order (work_order_v1)');
select results_eq($$ select (e ->> 'planned_id')::uuid, (e ->> 'number')::integer
                     from jsonb_array_elements(pg_temp.out('co') -> 'work_orders') e order by 2 $$,
                  $$ values (pg_temp.got('p4'), 4), (pg_temp.got('p5'), 5) $$,
                  'the answer maps them');
select is(pg_temp.add_co(pg_temp.got('job'), pg_temp.got('co1'), '[]'), '{"work_orders": []}'::jsonb,
          'an empty list adds nothing');
select is((select count(*) from public.work_orders where job_id = pg_temp.got('job')), 5::bigint, 'still five work orders');

select throws_ok($$ select pg_temp.add_co(pg_temp.got('gr_done'), pg_temp.got('co1'), '[{"title": "Late"}]') $$,
                 '23514', format('Job %s is done. A change order can''t be added.',
                                 (select number from public.jobs where id = pg_temp.got('gr_done'))),
                 'a done job takes no change order');
select throws_ok($$ select pg_temp.add_co(pg_temp.got('gr_cancelled'), pg_temp.got('co1'), '[{"title": "Late"}]') $$,
                 '23514', format('Job %s is cancelled. A change order can''t be added.',
                                 (select number from public.jobs where id = pg_temp.got('gr_cancelled'))),
                 'a cancelled job takes no change order');
select throws_ok($$ select pg_temp.add_co(pg_temp.got('os_open'), pg_temp.got('co1'), '[{"title": "Theirs"}]') $$,
                 '42501', 'This record belongs to another business.', 'another business''s job is refused');

-- ---------------------------------------------------------------- only the functions set the links

select throws_ok($$ update public.jobs set quote_id = 'f1000000-0000-4000-8000-000000000556' where id = pg_temp.got('gr_done') $$,
                 null, null, 'the app can''t put a quote on a job');
select throws_ok($$ update public.jobs set quote_id = null where id = pg_temp.got('job') $$,
                 '42501', 'Only a quote or change order sets this.', 'nor take it off');
select throws_ok($$ update public.work_orders set change_order_id = null where job_id = pg_temp.got('job') and number = 4 $$,
                 '42501', 'Only a quote or change order sets this.', 'nor change a work order''s change order');
select throws_ok($$ insert into public.work_orders (job_id, title, change_order_id)
                    values (pg_temp.got('job'), 'Sneaky', pg_temp.got('co1')) $$,
                 '42501', 'Only a quote or change order sets this.', 'nor add a work order with one');
select throws_ok($$ insert into public.jobs (customer_id, site_id, job_type_id, description, quote_id)
                    values (pg_temp.got('gr_customer'), pg_temp.got('gr_site'), pg_temp.got('gr_type'), 'Sneaky',
                            'f1000000-0000-4000-8000-000000000557') $$,
                 '42501', 'Only a quote or change order sets this.', 'nor add a job with one');
select lives_ok($$ insert into public.jobs (customer_id, site_id, job_type_id, description)
                   values (pg_temp.got('gr_customer'), pg_temp.got('gr_site'), pg_temp.got('gr_type'), 'No quote, as today') $$,
                'a job without a quote is still allowed');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- own shop only

select pg_temp.sign_in(pg_temp.olive());
select throws_ok($$ select pg_temp.make('f2000000-0000-4000-8000-000000000551', pg_temp.got('gr_customer'), pg_temp.got('gr_site'),
                    null, pg_temp.got('gr_type'), 'Their customer', '[]') $$,
                 '42501', 'This record belongs to another business.', 'Other Shop can''t make a job for Grand River''s customer');
select throws_ok($$ select pg_temp.add_co(pg_temp.got('job'), pg_temp.got('co1'), '[{"title": "Theirs"}]') $$,
                 '42501', 'This record belongs to another business.', 'nor add work orders to Grand River''s job');
select throws_ok($$ select pg_temp.make(pg_temp.got('quote'), pg_temp.got('os_customer'), pg_temp.got('os_site'),
                    null, pg_temp.got('os_type'), 'Same quote id', '[]') $$,
                 null, null, 'a quote id already used is refused even from another business');
select lives_ok($$ insert into t_out select 'olive', pg_temp.make('f2000000-0000-4000-8000-000000000552', pg_temp.got('os_customer'),
                    pg_temp.got('os_site'), null, pg_temp.got('os_type'), 'Other Shop quote', '[]') $$,
                'Other Shop makes its own job from its own quote');
select is((select client_id from public.jobs where id = (pg_temp.out('olive') ->> 'job_id')::uuid),
          'd2000000-0000-4000-8000-000000000000'::uuid, 'in Other Shop');
select is((select count(*) from public.jobs_job_v1 where quote_id is not null), 1::bigint, 'Olive sees only her own quoted job');
select is((select count(*) from public.work_order_v1 where change_order_id is not null), 0::bigint,
          'and none of Grand River''s change order work orders');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.priya());
select is((select count(*) from public.jobs_job_v1 where id = (pg_temp.out('olive') ->> 'job_id')::uuid), 0::bigint,
          'Priya doesn''t see Other Shop''s quoted job');
select pg_temp.sign_out();

select * from finish();
rollback;
