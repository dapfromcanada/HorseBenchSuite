-- customers: name length and phone shape (exploratory pass 2026-12-12, finding E10: a 295-character
-- name and the phone "not a phone!!" were both saved). Every blocked case is refused with its exact
-- message, in the tables and in the import preview; the fake shop's own values still pass.
-- Everything is rolled back.
--
--   Grand River: Priya (office) d1..02

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.add(name text, site text default 'Shop', phone text default null)
returns uuid language sql as $$
  select public.customers_add_customer(name, null, phone, null, null, site, null, null, null, null, null)
$$;

-- The first Grand River site and machine, looked up as postgres.
create temp table here as
  select s.id as site_id, s.customer_id, e.id as machine_id
  from public.customer_sites s
  join public.customer_equipment e on e.site_id = s.id
  where s.client_id = 'd1000000-0000-4000-8000-000000000000'
  order by s.name, e.name limit 1;
grant select on here to public;

-- The fake shop's own names and phones all pass (checked before this test adds any).
select is((select count(*) from public.customers where not public.customers_phone_ok(phone)), 0::bigint,
          'every seeded phone passes the phone check');
select is((select count(*) from public.customers where not public.customers_name_ok(name))
          + (select count(*) from public.customer_sites where not public.customers_name_ok(name))
          + (select count(*) from public.customer_equipment where not public.customers_name_ok(name)), 0::bigint,
          'every seeded name is 100 characters or fewer');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office

-- ---------------------------------------------------------------- names: at most 100 characters

select throws_ok(format('select pg_temp.add(%L)', repeat('A', 101)), '23514',
                 'Keep the name to 100 characters or fewer.', 'a 101-character customer name is refused');
select throws_ok(format('select pg_temp.add(%L)', 'Explore Test Farm ' || repeat('A', 277)), '23514',
                 'Keep the name to 100 characters or fewer.', 'the pass''s 295-character name is refused');
select lives_ok(format('select pg_temp.add(%L)', repeat('B', 100)), 'a 100-character customer name is fine');
select lives_ok(format('select pg_temp.add(%L)', '  ' || repeat('C', 100) || '  '),
                'spaces around the name don''t count (it is saved trimmed)');
select throws_ok(format('update public.customers set name = %L where id = (select customer_id from here)', repeat('D', 101)),
                 '23514', 'Keep the name to 100 characters or fewer.', 'renaming a customer to 101 characters is refused');
select throws_ok(format('select pg_temp.add(%L, %L)', 'Long Site Farm', repeat('E', 101)), '23514',
                 'Keep the name to 100 characters or fewer.', 'a 101-character first site name is refused');
select throws_ok(format('insert into public.customer_sites (customer_id, name) values ((select customer_id from here), %L)', repeat('F', 101)),
                 '23514', 'Keep the name to 100 characters or fewer.', 'a 101-character site name is refused');
select throws_ok(format('update public.customer_equipment set name = %L where id = (select machine_id from here)', repeat('G', 101)),
                 '23514', 'Keep the name to 100 characters or fewer.', 'a 101-character machine name is refused');
select lives_ok(format('update public.customer_equipment set name = %L where id = (select machine_id from here)', repeat('G', 100)),
                'a 100-character machine name is fine');

-- ---------------------------------------------------------------- phone: looks like a phone number

select throws_ok($$select pg_temp.add('Phone Test 1', 'Shop', 'not a phone!!')$$, '23514',
                 'Phone looks like 519-555-0123.', 'the phone "not a phone!!" is refused');
select throws_ok($$select pg_temp.add('Phone Test 2', 'Shop', '555-0123')$$, '23514',
                 'Phone looks like 519-555-0123.', 'seven digits (no area code) is refused');
select throws_ok($$select pg_temp.add('Phone Test 3', 'Shop', '1234567890123456')$$, '23514',
                 'Phone looks like 519-555-0123.', 'sixteen digits is refused');
select throws_ok($$update public.customers set phone = 'call Glen' where id = (select customer_id from here)$$, '23514',
                 'Phone looks like 519-555-0123.', 'a changed phone is checked too');
select lives_ok($$select pg_temp.add('Phone Test 4', 'Shop', '519-555-0123')$$, '519-555-0123 is fine');
select lives_ok($$select pg_temp.add('Phone Test 5', 'Shop', '+1 (519) 555-0123')$$, '+1 (519) 555-0123 is fine');
select lives_ok($$select pg_temp.add('Phone Test 6', 'Shop', '519.555.0123 ext. 22')$$, 'an extension is fine');
select lives_ok($$select pg_temp.add('Phone Test 7', 'Shop', '5195550123 x4')$$, 'x4 is an extension too');
select lives_ok($$select pg_temp.add('Phone Test 8', 'Shop', '   ')$$, 'no phone is fine (it is optional)');

-- ---------------------------------------------------------------- the import preview says so too

select is(
  (select problems from public.customers_import(jsonb_build_array(jsonb_build_object(
     'customer', repeat('H', 101), 'site', repeat('I', 101), 'phone', 'not a phone!!')), false)),
  array['Customer: Keep the name to 100 characters or fewer.', 'Phone looks like 519-555-0123.',
        'Site: Keep the name to 100 characters or fewer.'],
  'import: a long customer and site name and a bad phone are each named in the preview');
select is(
  (select problems from public.customers_import(jsonb_build_array(jsonb_build_object(
     'customer', 'Import Fine Farm', 'site', 'Barn', 'phone', '519-555-0123')), false)),
  '{}'::text[], 'import: a good row has no problems');
select is(
  (select problems from public.customers_import_equipment(jsonb_build_array(jsonb_build_object(
     'customer', (select c.name from public.customers c where c.id = (select customer_id from here)),
     'site', (select s.name from public.customer_sites s where s.id = (select site_id from here)),
     'name', repeat('J', 101))), false)),
  array['Equipment: Keep the name to 100 characters or fewer.'],
  'import: a long machine name is named in the preview');

select * from finish();
rollback;
