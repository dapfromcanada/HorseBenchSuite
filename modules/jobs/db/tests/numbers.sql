-- Job numbers (modules/jobs/SPEC.md "Tests": Numbers; docs/CONTRACTS.md §1): on the fake shop,
-- Grand River's next job is 1361; two jobs saved at once get two numbers, no gap, no duplicate;
-- Other Shop's numbers are separate; setting `number` is refused; the first job number is the
-- business's own choice and can't go back below a number already given. Everything is rolled back.
--
-- "Saved at the same moment": numbers are taken with an UPDATE on the business's job_numbers row,
-- which holds the row lock until the transaction ends. Here two jobs are saved by one statement;
-- two separate connections were also tried by hand (see modules/jobs/MODULE.md).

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

-- A new job the Job form's way (no number, no status): Paris Plains Dairy / Main barn / Milk
-- pump #2, an Inspection. Returns its number.
create function pg_temp.add_job(note text) returns integer language plpgsql as $$
declare n integer;
begin
  insert into public.jobs (customer_id, site_id, equipment_id, job_type_id, description)
  select c.id, s.id, e.id, t.id, note
  from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Main barn'
  join public.customer_equipment e on e.site_id = s.id and e.name = 'Milk pump #2'
  join public.job_types t on t.name = 'Inspection'
  where c.name = 'Paris Plains Dairy'
  returning number into n;
  return n;
end $$;

-- ---------------------------------------------------------------- the fake shop

select is((select max(number) from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000'), 1360,
          'Grand River''s highest job number is 1360');
select is((select next_number from public.job_numbers where client_id = 'd1000000-0000-4000-8000-000000000000'), 1361,
          'Grand River''s next job number is 1361');
select is((select next_number from public.job_numbers where client_id = 'd2000000-0000-4000-8000-000000000000'), 1006,
          'Other Shop''s next job number is 1006 (its own count)');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select is(pg_temp.add_job('Check the pump seals'), 1361, 'Priya''s new job is number 1361');
select is((select status from public.jobs where number = 1361), 'open', 'and its status is open');
select is((select created_by from public.jobs where number = 1361), 'd1000000-0000-4000-8000-000000000002'::uuid,
          'created_by is Priya, filled in by the database');

-- Two jobs in one save: two numbers, next to each other.
insert into public.jobs (customer_id, site_id, job_type_id, description)
select c.id, s.id, t.id, 'Two at once ' || g
from public.customers c
join public.customer_sites s on s.customer_id = c.id and s.name = 'Main barn'
join public.job_types t on t.name = 'Inspection'
cross join generate_series(1, 2) g
where c.name = 'Paris Plains Dairy';
select results_eq($$select number from public.jobs where description like 'Two at once%' order by number$$,
                  $$values (1362), (1363)$$, 'two jobs saved together get 1362 and 1363: no duplicate, no gap');
select is((select next_number from public.job_numbers), 1364, 'the next number is now 1364');
select is((select count(*) from public.jobs where number between 1361 and 1363), 3::bigint,
          'exactly three jobs hold 1361 to 1363');

-- ---------------------------------------------------------------- setting a number is refused

select throws_ok(
  $$insert into public.jobs (number, customer_id, site_id, job_type_id, description)
    select 5000, c.id, s.id, t.id, 'Typed number' from public.customers c
    join public.customer_sites s on s.customer_id = c.id join public.job_types t on t.name = 'Inspection'
    where c.name = 'Brant Valley Pumps'$$,
  '42501', 'Job numbers are given automatically.', 'a new job with a typed number is refused');
select throws_ok($$update public.jobs set number = 9999 where number = 1361$$,
                 '42501', 'Job numbers are given automatically.', 'changing a job''s number is refused');
select pg_temp.sign_out();

select throws_ok($$update public.jobs set number = 9999 where number = 1341 and client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                 '42501', 'Job numbers are given automatically.', 'our side can''t change a number either');
select throws_ok(
  $$insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description)
    select c.client_id, 1361, c.id, s.id, t.id, 'Same number' from public.customers c
    join public.customer_sites s on s.customer_id = c.id
    join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
    where c.name = 'Brant Valley Pumps'$$,
  '23505', null, 'a second job 1361 for Grand River is refused (unique per business)');

-- ---------------------------------------------------------------- Other Shop: its own numbers

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop's admin
insert into public.jobs (customer_id, site_id, job_type_id, description)
select c.id, s.id, t.id, 'Other Shop job' from public.customers c
join public.customer_sites s on s.customer_id = c.id join public.job_types t on t.name = 'General repair';
select is((select number from public.jobs where description = 'Other Shop job'), 1006,
          'Other Shop''s new job is 1006, whatever Grand River is at');
select is((select count(*) from public.job_numbers), 1::bigint, 'Olive sees only her own next number');
select pg_temp.sign_out();
select is((select next_number from public.job_numbers where client_id = 'd1000000-0000-4000-8000-000000000000'), 1364,
          'Grand River''s next number didn''t move');

-- ---------------------------------------------------------------- choosing the next number

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$update public.job_numbers set next_number = 1300$$,
                 '23514', 'Job numbers already go up to 1363. Choose a number above 1363.',
                 'the next number can''t go back to one already given');
select throws_ok($$update public.job_numbers set next_number = 1363$$,
                 '23514', 'Job numbers already go up to 1363. Choose a number above 1363.',
                 'nor to the highest one');
select throws_ok($$update public.job_numbers set next_number = 0$$,
                 '23514', 'The first job number must be 1 or more.', 'a number below 1 is refused');
select lives_ok($$update public.job_numbers set next_number = 2000$$, 'the office jumps the next number to 2000');
select is(pg_temp.add_job('After the jump'), 2000, 'the next job is 2000');
select throws_ok($$delete from public.job_numbers$$,
                 '42501', 'The next job number can''t be removed. Change it instead.', 'the next number can''t be removed');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select throws_ok($$update public.job_numbers set next_number = 3000$$,
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t change the next number');
select pg_temp.sign_out();

select * from finish();
rollback;
