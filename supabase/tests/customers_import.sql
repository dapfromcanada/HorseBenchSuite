-- The customer import (modules/customers/SPEC.md "Import customers"; docs/CONTRACTS.md §9):
-- a file with one bad row saves nothing and lists the row; a good file saves every row;
-- importing the same file twice reports the duplicates and saves nothing. Also the equipment
-- file, and who may import. Everything is rolled back.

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

-- Grand River's counts, as postgres.
create function pg_temp.counts() returns bigint[] language sql as $$
  select array[
    (select count(*) from public.customers where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select count(*) from public.customer_sites where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select count(*) from public.customer_equipment where client_id = 'd1000000-0000-4000-8000-000000000000')]
$$;

-- A good file: two new customers, one with two sites (the second row leaves the customer
-- columns empty), as the screen sends it (line numbers from the file).
create temp table good_file as select $j$[
  {"line": 2, "customer": "Ayr Apiaries", "contact": "Beth Hives", "phone": "519-555-0101",
   "email": "beth@ayrapiaries.test", "site": "Honey house", "street": "5 Hive Rd", "city": "Ayr",
   "province": "on", "postal_code": "n0b1e0"},
  {"line": 3, "customer": "Ayr Apiaries", "site": "Bee yard", "city": "Ayr", "province": "ON"},
  {"line": 4, "customer": "Galt Gears", "contact": "Gus Galt", "site": "Plant", "province": "ON",
   "postal_code": "N1R 1A1"}
]$j$::jsonb as rows;
grant select on good_file to public;

-- The same with one bad row (line 3: a postal code that isn't one).
create temp table bad_file as select $j$[
  {"line": 2, "customer": "Ayr Apiaries", "contact": "Beth Hives", "site": "Honey house", "province": "ON"},
  {"line": 3, "customer": "Ayr Apiaries", "site": "Bee yard", "postal_code": "12345"},
  {"line": 4, "customer": "Galt Gears", "site": "Plant"}
]$j$::jsonb as rows;
grant select on bad_file to public;

create temp table before as select pg_temp.counts() as n;
grant select on before to public;

-- ---------------------------------------------------------------- one bad row: nothing saved, the row listed

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select results_eq(
  $$select line, customer, site, problems from public.customers_import((select rows from bad_file), false)$$,
  $$values (2, 'Ayr Apiaries'::text, 'Honey house'::text, '{}'::text[]),
           (3, 'Ayr Apiaries'::text, 'Bee yard'::text, array['Postal code looks like A1A 1A1.']),
           (4, 'Galt Gears'::text, 'Plant'::text, '{}'::text[])$$,
  'the preview lists every row, and the bad row with its problem and line number');
select results_eq(
  $$select line, problems from public.customers_import((select rows from bad_file), true) where cardinality(problems) > 0$$,
  $$values (3, array['Postal code looks like A1A 1A1.'])$$,
  'saving a file with a bad row returns the same problem');
select pg_temp.sign_out();
select is(pg_temp.counts(), (select n from before), 'a file with one bad row saves nothing (all or nothing)');

-- ---------------------------------------------------------------- a good file: preview, then every row saved

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.customers_import((select rows from good_file), false) where cardinality(problems) > 0),
          0::bigint, 'the good file''s preview has no problems');
select pg_temp.sign_out();
select is(pg_temp.counts(), (select n from before), 'the preview saves nothing');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.customers_import((select rows from good_file), true) where cardinality(problems) = 0),
          3::bigint, 'the good file saves: all 3 rows without problems');
select pg_temp.sign_out();
select is(pg_temp.counts(), (select array[n[1] + 2, n[2] + 3, n[3]] from before),
          'every row saved: 2 customers, 3 sites');
select results_eq(
  $$select c.name, c.contact_name, c.email, s.name, s.province, s.postal_code
    from public.customers c join public.customer_sites s on s.customer_id = c.id
    where c.name in ('Ayr Apiaries', 'Galt Gears') order by c.name, s.name$$,
  $$values ('Ayr Apiaries'::text, 'Beth Hives'::text, 'beth@ayrapiaries.test'::text, 'Bee yard'::text, 'ON'::text, null::text),
           ('Ayr Apiaries', 'Beth Hives', 'beth@ayrapiaries.test', 'Honey house', 'ON', 'N0B 1E0'),
           ('Galt Gears', 'Gus Galt', null, 'Plant', 'ON', 'N1R 1A1')$$,
  'saved as the file says: two sites for Ayr Apiaries, values tidied like the form''s');

-- ---------------------------------------------------------------- the same file twice: duplicates, nothing saved

create temp table after_first as select pg_temp.counts() as n;
grant select on after_first to public;
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq(
  $$select line, problems from public.customers_import((select rows from good_file), true)$$,
  $$values (2, array['There''s already a customer called Ayr Apiaries.']),
           (3, array['There''s already a customer called Ayr Apiaries.']),
           (4, array['There''s already a customer called Galt Gears.'])$$,
  'importing the same file again reports every duplicate');
select pg_temp.sign_out();
select is(pg_temp.counts(), (select n from after_first), 'and saves nothing');

-- ---------------------------------------------------------------- every other problem a row can have

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq(
  $q$select line, problems from public.customers_import($j$[
    {"line": 2, "customer": "", "site": "Shop"},
    {"line": 3, "customer": "Hespeler Hydraulics", "contact": "Ann", "email": "ann@", "site": ""},
    {"line": 4, "customer": "hespeler hydraulics", "contact": "Bob", "site": "Yard", "province": "NY"},
    {"line": 5, "customer": "Hespeler Hydraulics", "site": "YARD"},
    {"line": 6, "customer": "Paris Plains Dairy", "site": "New barn"}
  ]$j$::jsonb, false)$q$,
  $$values (2, array['Customer: Add a name.']),
           (3, array['Email looks like name@example.com.', 'Site: Add a name.']),
           (4, array['The customer details differ from line 3. Leave them empty or make them match.',
                     'Province must be a Canadian province or territory.']),
           (5, array['Line 4 already has a site called YARD for this customer.']),
           (6, array['There''s already a customer called Paris Plains Dairy.'])$$,
  'every problem of every row is listed, not just the first');
select throws_ok($$select * from public.customers_import('[]'::jsonb, false)$$, '22023',
                 'The file has no customers in it. Use the template: one row per site.', 'an empty file is refused');
select throws_ok($$select * from public.customers_import(
                     (select jsonb_agg(jsonb_build_object('customer', 'C' || g, 'site', 'S')) from generate_series(1, 2001) g), false)$$,
                 '22023', 'A file can have at most 2000 rows. Split it into smaller files.', 'a file over 2000 rows is refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- equipment (the second file)

create temp table before_eq as select pg_temp.counts() as n;
grant select on before_eq to public;
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq(
  $q$select line, problems from public.customers_import_equipment($j$[
    {"line": 2, "customer": "Ayr Apiaries", "site": "Honey house", "name": "Extractor", "make": "Dadant", "serial": "DD-1"},
    {"line": 3, "customer": "Ayr Apiaries", "site": "Honey house", "name": "extractor"},
    {"line": 4, "customer": "Paris Plains Dairy", "site": "Main barn", "name": "Milk pump #2"},
    {"line": 5, "customer": "Nobody Ltd.", "site": "Shop", "name": "Lathe"},
    {"line": 6, "customer": "Galt Gears", "site": "Basement", "name": ""}
  ]$j$::jsonb, true)$q$,
  $$values (2, '{}'::text[]),
           (3, array['Line 2 already has equipment called extractor at this site.']),
           (4, array['There''s already equipment called Milk pump #2 at this site.']),
           (5, array['There''s no customer called Nobody Ltd.']),
           (6, array['Galt Gears has no site called Basement.', 'Equipment: Add a name.'])$$,
  'the equipment file lists every problem');
select pg_temp.sign_out();
select is(pg_temp.counts(), (select n from before_eq), 'an equipment file with problems saves nothing');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.customers_import_equipment($j$[
    {"line": 2, "customer": "Ayr Apiaries", "site": "Honey house", "name": "Extractor", "make": "Dadant", "serial": "DD-1"},
    {"line": 3, "customer": "ayr apiaries", "site": "bee yard", "name": "Smoker"}
  ]$j$::jsonb, true) where cardinality(problems) = 0), 2::bigint, 'a good equipment file saves');
select pg_temp.sign_out();
select is(pg_temp.counts(), (select array[n[1], n[2], n[3] + 2] from before_eq), 'both machines saved');
select is((select s.name from public.customer_equipment e join public.customer_sites s on s.id = e.site_id where e.name = 'Smoker'),
          'Bee yard', 'names match ignoring case');

-- ---------------------------------------------------------------- who may import

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select throws_ok($$select * from public.customers_import((select rows from good_file), false)$$, '42501',
                 'Only an admin or office staff can change customers.', 'a tech can''t import, not even a preview');
select throws_ok($$select * from public.customers_import_equipment('[{"customer":"x","site":"y","name":"z"}]'::jsonb, false)$$, '42501',
                 'Only an admin or office staff can change customers.', 'nor the equipment file');
select pg_temp.sign_out();

-- Other Shop's import only ever sees its own customers: Grand River's names aren't duplicates there.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Admin
select is((select count(*) from public.customers_import((select rows from good_file), false) where cardinality(problems) > 0),
          0::bigint, 'another business''s customers are not duplicates (each business has its own list)');
select results_eq(
  $q$select problems from public.customers_import_equipment('[{"customer":"Ayr Apiaries","site":"Honey house","name":"X"}]'::jsonb, false)$q$,
  $$values (array['There''s no customer called Ayr Apiaries.'])$$,
  'another business''s customer can''t be found by an equipment import');
select pg_temp.sign_out();

select * from finish();
rollback;
