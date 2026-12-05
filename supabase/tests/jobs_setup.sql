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

-- UNTIL THE SEED HAS THEM: the fake shop's job types (supabase/seed/data/job_types.json, all 10,
-- same values) and a few of its jobs (data/jobs.json, same values: Grand River 1001, 1061, 1341,
-- 1349, 1355, 1360; Other Shop 1001, 1004, 1005), added only when the seed has none. Loading a
-- job with its number moves that business's next number past it (Grand River 1361, Other Shop
-- 1006), as the full seed will. Description: "<job type>: <machine>" (jobs.json has none).
-- Remove this block once shell's seed loads job_types.json and jobs.json.
do $seed$
declare
  gr uuid := 'd1000000-0000-4000-8000-000000000000';
  os uuid := 'd2000000-0000-4000-8000-000000000000';
begin
  if not exists (select 1 from public.job_types) then
    insert into public.job_types (client_id, name, usual_labour_minutes) values
      (gr, 'Hydraulic pump rebuild', 210), (gr, 'CNC turned part', 180), (gr, 'CNC milled part', 180),
      (gr, 'Manual machining', 120), (gr, 'Weld repair', 150), (gr, 'Conveyor belt replacement', 240),
      (gr, 'Bearing replacement', 120), (gr, 'Equipment move', 90), (gr, 'Inspection', 60),
      (os, 'General repair', 120);
    insert into public.job_type_certifications (client_id, job_type_id, kind_id)
    select t.client_id, t.id, k.id
    from (values ('Hydraulic pump rebuild', 'Hydraulics repair'), ('Hydraulic pump rebuild', 'Lockout/tagout'),
                 ('CNC turned part', 'CNC lathe'), ('CNC milled part', 'CNC mill'),
                 ('Manual machining', 'Manual machining'), ('Weld repair', 'Welding'),
                 ('Conveyor belt replacement', 'Lockout/tagout'), ('Bearing replacement', 'Lockout/tagout'),
                 ('Equipment move', 'Forklift')) r (type_name, kind_name)
    join public.job_types t on t.client_id = gr and t.name = r.type_name
    join public.certification_kinds k on k.client_id = gr and k.name = r.kind_name;
  end if;
  if not exists (select 1 from public.jobs) then
    insert into public.jobs (client_id, number, customer_id, site_id, equipment_id, job_type_id, description,
                             status, created_at, done_on, labour_minutes, done_note, cancel_reason, done_by)
    select r.client_id, r.number, c.id, s.id, e.id, t.id, t.name || ': ' || e.name,
           r.status, now() + make_interval(days => r.created_day),
           current_date + r.done_day, case when r.status = 'done' then r.labour_minutes end,
           case when r.status = 'done' then r.note end, case when r.status = 'cancelled' then r.note end,
           case when r.status = 'done' then r.assigned end
    from (values
      (gr, 1001, 'Brant Valley Pumps', 'Pump shop', 'Pump test stand', 'Hydraulic pump rebuild', 'done', -365, -360, 300, 'Work finished and tested.', 'd1000000-0000-4000-8000-000000000005'::uuid),
      (gr, 1061, 'Brant Valley Pumps', 'Pump shop', 'Gear pump GP-7', 'Conveyor belt replacement', 'cancelled', -294, null, 0, 'Cancelled by the customer.', null),
      (gr, 1341, 'Cambridge Conveyor Co.', 'Plant 1', 'Roller conveyor R-12', 'Manual machining', 'open', -22, null, 0, 'Waiting to be scheduled.', null),
      (gr, 1349, 'Fergus Feed & Grain', 'Elevator', 'Bucket elevator', 'Inspection', 'scheduled', -16, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000007'),
      (gr, 1355, 'Paris Plains Dairy', 'Main barn', 'Milk pump #2', 'Equipment move', 'scheduled', -5, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000006'),
      (gr, 1360, 'Fergus Feed & Grain', 'Elevator', 'Bucket elevator', 'Bearing replacement', 'scheduled', -2, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000004'),
      (os, 1001, 'Sample Farms Ltd.', 'Yard', 'Water pump', 'General repair', 'done', -120, -118, 120, 'Work finished and tested.', 'd2000000-0000-4000-8000-000000000002'),
      (os, 1004, 'Sample Farms Ltd.', 'Yard', 'Grain auger', 'General repair', 'scheduled', -3, null, 0, 'Scheduled.', 'd2000000-0000-4000-8000-000000000002'),
      (os, 1005, 'Sample Farms Ltd.', 'Yard', 'Water pump', 'General repair', 'open', -1, null, 0, 'Waiting to be scheduled.', null)
    ) r (client_id, number, customer, site, machine, job_type, status, created_day, done_day, labour_minutes, note, assigned)
    join public.customers c on c.client_id = r.client_id and c.name = r.customer
    join public.customer_sites s on s.customer_id = c.id and s.name = r.site
    join public.customer_equipment e on e.site_id = s.id and e.name = r.machine
    join public.job_types t on t.client_id = r.client_id and t.name = r.job_type
    order by r.client_id, r.number;
  end if;
end
$seed$;

-- ---------------------------------------------------------------- registered

select is((select array[title, screen] from public.setup_steps where module = 'jobs'),
          array['Jobs', '/m/jobs/types'], 'jobs'' setup step "Jobs" is registered, on the Job types screen');
select ok((select required and not add_on and after = array['foundation', 'people'] from public.setup_steps where module = 'jobs'),
          'required, not an add-on, after foundation and people');
select ok((select core from public.modules where code = 'jobs'), 'jobs is registered as core');
select is((select version from public.module_versions where module = 'jobs'), '0.1.0', 'module_versions: jobs 0.1.0');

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
