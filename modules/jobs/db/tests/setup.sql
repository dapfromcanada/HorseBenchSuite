-- jobs' setup step "Jobs" (modules/jobs/SPEC.md "Setup step"; docs/CONTRACTS.md §9): a
-- brand-new business is not done, with both missing lines, and a new job is blocked with the
-- spec's words until it has a job type and a first job number; both fake shops are done.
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

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, 'active');
$$;

-- ---------------------------------------------------------------- registered

select is((select array[title, screen] from public.setup_steps where module = 'jobs'),
          array['Jobs', '/m/jobs/types'], 'jobs'' setup step "Jobs" is registered, on the Job types screen');
select ok((select required and not add_on and after = array['foundation', 'people'] from public.setup_steps where module = 'jobs'),
          'required, not an add-on, after foundation and people');
select ok((select core from public.modules where code = 'jobs'), 'jobs is registered as core');
select is((select version from public.module_versions where module = 'jobs'), '0.9.0', 'module_versions: jobs 0.9.0 (slice 5.4: outside and client work, waits-for, permits, documents, warnings)');

-- ---------------------------------------------------------------- the fake shops: done

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select results_eq($$select done, missing from public.jobs_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Grand River: done');
select ok((select done from public.foundation_setup_overview() where module = 'jobs'),
          'Grand River''s setup list shows Jobs done');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select results_eq($$select done, missing from public.jobs_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Other Shop: done (asked by its tech)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a brand-new business

insert into public.clients (id, name, plan_code) values ('c7000000-0000-4000-8000-0000000000c7', 'Jobs Setup J', 'team_5');
select public.foundation_turn_module_on('c7000000-0000-4000-8000-0000000000c7', m.code) from public.modules m where m.core;
select pg_temp.make_user('c7000000-0000-4000-8000-0000000007c1', 'c7000000-0000-4000-8000-0000000000c7',
                         'owner@jobs-j.test', 'Jo Owner', 'owner');

select pg_temp.sign_in('c7000000-0000-4000-8000-0000000007c1');
select results_eq($$select done, missing from public.jobs_setup_status()$$,
                  $$values (false, array['Add at least one job type.', 'Choose your first job number.'])$$,
                  'a brand-new business: not done, with both missing lines');
select results_eq(
  $$select done, required from public.foundation_setup_overview() where module = 'jobs'$$,
  $$values (false, true)$$, 'the setup list carries it: required, not done');

-- Its first customer, so a job has a place.
select lives_ok($$select public.customers_add_customer('Setup Farm', null, null, null, null, 'Barn', null, null, null, null, null)$$,
                'the admin adds a customer with a site');
create temp table new_place as select c.id as customer_id, s.id as site_id
  from public.customers c join public.customer_sites s on s.customer_id = c.id;

select throws_ok($$insert into public.jobs (customer_id, site_id, description) select customer_id, site_id, 'First job' from new_place$$,
                 '23514', 'Add a job type first.', 'a new job before any job type is refused');
select lives_ok($$insert into public.job_types (name, usual_labour_minutes) values ('Repair', 60)$$, 'the admin adds a job type');
select results_eq($$select done, missing from public.jobs_setup_status()$$,
                  $$values (false, array['Choose your first job number.'])$$,
                  'one job type, no first number: not done, one line');
select throws_ok($$insert into public.jobs (customer_id, site_id, job_type_id, description)
                   select customer_id, site_id, (select id from public.job_types), 'First job' from new_place$$,
                 '23514', 'Choose your first job number in Setup.', 'a new job before the first job number is refused (no guessed number)');
select lives_ok($$insert into public.job_numbers (next_number) values (500)$$, 'the admin chooses 500 as the first job number');
select results_eq($$select done, missing from public.jobs_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'job type and first number: done');
select lives_ok($$insert into public.jobs (customer_id, site_id, job_type_id, description)
                  select customer_id, site_id, (select id from public.job_types), 'First job' from new_place$$,
                'now the first job is saved');
select is((select number from public.jobs), 500, 'and it is number 500');
select throws_ok($$insert into public.job_numbers (next_number) values (900)$$, '23505', null,
                 'a business has one next number');

update public.job_types set archived_at = now();
select results_eq($$select done, missing from public.jobs_setup_status()$$,
                  $$values (false, array['Add at least one job type.'])$$, 'its only job type archived: not done again');
select throws_ok($$insert into public.jobs (customer_id, site_id, job_type_id, description)
                   select customer_id, site_id, (select id from public.job_types), 'Second job' from new_place$$,
                 '23514', 'Add a job type first.', 'and a new job is blocked again');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select ok((select done from public.jobs_setup_status()), 'one business''s setup doesn''t change another''s');
select pg_temp.sign_out();

select is((select count(*) from public.jobs_setup_status()), 0::bigint, 'nobody signed in: no row');

select * from finish();
rollback;
