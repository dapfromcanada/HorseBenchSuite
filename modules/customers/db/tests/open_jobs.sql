-- customers' job counts and history tabs (SPEC "Screens": Customers list "open jobs"; Customer,
-- Site and Machine Jobs tabs), read from jobs' view jobs_job_v1. Open = status open, scheduled or
-- checked_out (out on a tech's tablet: still work to do).
-- Known numbers from the seed (supabase/seed/data/jobs.json): open jobs per customer
--   Grand River: Brant Valley Pumps 3, Caledonia Aggregate 2, Cambridge Conveyor Co. 9,
--                Fergus Feed & Grain 3, Paris Plains Dairy 3
--   Other Shop:  Sample Farms Ltd. 2
-- Paris Plains Dairy has 73 jobs: Main barn 42, Feed shed 31; Milk pump #2 has 14.
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.open_jobs(customer text) returns bigint language sql as $$
  select coalesce((select o.open_jobs from public.customers_open_jobs_v1 o
                   join public.customers_customer_v1 c on c.id = o.customer_id
                   where c.name = $1), 0)
$$;

select has_view('public', 'customers_open_jobs_v1', 'the open jobs view exists');
select ok((select reloptions::text from pg_class where oid = 'public.customers_open_jobs_v1'::regclass)
          like '%security_invoker=true%', 'it reads as the person asking (the wall applies)');

-- ---------------------------------------------------------------- Grand River's office

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select is((select array_agg(c.name || ' ' || o.open_jobs order by c.name)
           from public.customers_open_jobs_v1 o join public.customers_customer_v1 c on c.id = o.customer_id),
          array['Brant Valley Pumps 3', 'Caledonia Aggregate 2', 'Cambridge Conveyor Co. 9',
                'Fergus Feed & Grain 3', 'Paris Plains Dairy 3'],
          'open jobs per customer: the seed''s numbers, Grand River''s only');
select is((select count(*) from public.jobs_job_v1 j join public.customers_customer_v1 c on c.id = j.customer_id
           where c.name = 'Paris Plains Dairy'), 73::bigint, 'Customer Jobs tab: Paris Plains Dairy has 73 jobs');
select is((select count(*) from public.jobs_job_v1 j join public.customers_site_v1 s on s.id = j.site_id
           join public.customers_customer_v1 c on c.id = s.customer_id
           where c.name = 'Paris Plains Dairy' and s.name = 'Main barn'), 42::bigint, 'Site Jobs tab: Main barn has 42');
select is((select count(*) from public.jobs_job_v1 j join public.customers_equipment_v1 e on e.id = j.equipment_id
           where e.name = 'Milk pump #2'), 14::bigint, 'Machine Jobs tab: Milk pump #2 has 14');

-- Cancelling an open job takes it out of the count.
select lives_ok($$select public.jobs_cancel(
                    (select j.id from public.jobs_job_v1 j join public.customers_customer_v1 c on c.id = j.customer_id
                     where c.name = 'Paris Plains Dairy' and j.status = 'open' order by j.number limit 1),
                    'Customer called it off')$$,
                'office cancels one of Paris Plains Dairy''s open jobs');
select is(pg_temp.open_jobs('Paris Plains Dairy'), 2::bigint, 'its open jobs go from 3 to 2');
select pg_temp.sign_out();

-- A job out on a tech's tablet is still open work. Set as our side (jobs_check_out needs the
-- assigned tech's sign-in and certifications; jobs' own tests cover that), rolled back.
-- The seed may already have some out (field work: Cambridge's 1351 is out), so count them first.
create temp table cambridge_out as
  select count(*) as n from public.jobs j join public.customers c on c.id = j.customer_id
  where c.name = 'Cambridge Conveyor Co.' and j.status = 'checked_out';
grant select on cambridge_out to public;
update public.jobs set status = 'checked_out'
  where id = (select j.id from public.jobs j join public.customers c on c.id = j.customer_id
              where c.name = 'Cambridge Conveyor Co.' and j.status = 'scheduled' order by j.number limit 1);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select is((select count(*) from public.jobs_job_v1 j join public.customers_customer_v1 c on c.id = j.customer_id
           where c.name = 'Cambridge Conveyor Co.' and j.status = 'checked_out'), (select n + 1 from cambridge_out),
          'one more of Cambridge Conveyor Co.''s scheduled jobs is now out');
select is(pg_temp.open_jobs('Cambridge Conveyor Co.'), 9::bigint, 'it still counts: Cambridge Conveyor Co. keeps 9 open jobs');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a tech reads the counts too

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select is(pg_temp.open_jobs('Cambridge Conveyor Co.'), 9::bigint, 'a tech sees the same count');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Other Shop's jobs are never counted

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop's Admin
select is((select array_agg(c.name || ' ' || o.open_jobs)
           from public.customers_open_jobs_v1 o join public.customers_customer_v1 c on c.id = o.customer_id),
          array['Sample Farms Ltd. 2'], 'Other Shop sees only its own customer''s 2 open jobs');
select is((select count(*) from public.customers_open_jobs_v1
           where customer_id in (select id from public.customers where client_id = 'd1000000-0000-4000-8000-000000000000')),
          0::bigint, 'and no count for any of Grand River''s customers');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');  -- Dana, Grand River's Admin
select is((select count(*) from public.customers_open_jobs_v1 o
           join public.customers c on c.id = o.customer_id
           where c.client_id <> 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Grand River never sees Other Shop''s counts');
select is((select sum(open_jobs)::bigint from public.customers_open_jobs_v1), 19::bigint,
          'Grand River''s total is its own 19 open jobs (not 21 with Other Shop''s)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- not signed in: nothing

select throws_ok($$set local role anon; select count(*) from public.customers_open_jobs_v1$$, '42501', null,
                 'nobody signed out reads it');
reset role;

select * from finish();
rollback;
