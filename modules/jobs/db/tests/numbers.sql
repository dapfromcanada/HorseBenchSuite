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
