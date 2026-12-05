-- customers' rules (modules/customers/SPEC.md, "Rules to enforce"): every blocked case refused
-- with its exact message; a tech reads but can't change; archiving and bringing back work;
-- nothing with job history is deleted. Uses the fake shops (seed people) and their customers.
-- Everything is rolled back.
--
--   Grand River: Dana (Admin) d1..01, Priya (office) d1..02, Marcus (tech) d1..03
--   Other Shop:  Olive (Admin) d2..01, Otto (tech) d2..02

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

-- ---------------------------------------------------------------- helpers (this session only)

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

-- UNTIL THE SEED HAS THEM: the fake shops' customers, sites and machines, the same values as
-- supabase/seed/data/customers.json (6 customers, 8 sites, 17 machines). Added only where missing.
do $load$
declare
  cu jsonb; si jsonb; eq jsonb; cid uuid; sid uuid;
begin
  for cu in select jsonb_array_elements($json$[
{"client_id": "d1000000-0000-4000-8000-000000000000", "name": "Brant Valley Pumps", "contact": "Glen Mercer", "phone": "519-555-0161", "email": "glen@brantvalleypumps.test", "sites": [{"name": "Pump shop", "street": "44 Colborne St W", "city": "Brantford", "province": "ON", "postal_code": "N3T 0A1", "equipment": [{"name": "Centrifugal pump P-101", "make": "Goulds", "model": null, "serial": "GP-101-7731"}, {"name": "Gear pump GP-7", "make": "Viking", "model": null, "serial": "VK-GP7-2210"}, {"name": "Pump test stand", "make": "Shop built", "model": null, "serial": "TS-1"}]}]},
{"client_id": "d1000000-0000-4000-8000-000000000000", "name": "Paris Plains Dairy", "contact": "Hannah Vos", "phone": "519-555-0177", "email": "hannah@parisplainsdairy.test", "sites": [{"name": "Main barn", "street": "2310 Paris Plains Church Rd", "city": "Paris", "province": "ON", "postal_code": "N3L 0A1", "equipment": [{"name": "Milk pump #1", "make": "DeLaval", "model": null, "serial": "DL-MP-40112"}, {"name": "Milk pump #2", "make": "DeLaval", "model": null, "serial": "DL-MP-40113"}, {"name": "Bulk tank agitator", "make": "Mueller", "model": null, "serial": "MU-AG-881"}]}, {"name": "Feed shed", "street": "2310 Paris Plains Church Rd", "city": "Paris", "province": "ON", "postal_code": "N3L 0A1", "equipment": [{"name": "Feed mixer", "make": "Jaylor", "model": null, "serial": "JY-5575"}]}]},
{"client_id": "d1000000-0000-4000-8000-000000000000", "name": "Cambridge Conveyor Co.", "contact": "Raj Sandhu", "phone": "519-555-0188", "email": "raj@cambridgeconveyor.test", "sites": [{"name": "Plant 1", "street": "75 Industrial Rd", "city": "Cambridge", "province": "ON", "postal_code": "N1R 0B2", "equipment": [{"name": "Belt conveyor C-3", "make": "Hytrol", "model": null, "serial": "HY-C3-0990"}, {"name": "Roller conveyor R-12", "make": "Hytrol", "model": null, "serial": "HY-R12-1204"}]}]},
{"client_id": "d1000000-0000-4000-8000-000000000000", "name": "Fergus Feed & Grain", "contact": "Linda McTavish", "phone": "519-555-0193", "email": "linda@fergusfeed.test", "sites": [{"name": "Elevator", "street": "9 Mill St", "city": "Fergus", "province": "ON", "postal_code": "N1M 0A1", "equipment": [{"name": "Bucket elevator", "make": "Sukup", "model": null, "serial": "SK-BE-3307"}, {"name": "Grain dryer fan", "make": "GSI", "model": null, "serial": "GSI-DF-118"}]}, {"name": "Mill", "street": "11 Mill St", "city": "Fergus", "province": "ON", "postal_code": "N1M 0A1", "equipment": [{"name": "Hammer mill", "make": "Roskamp", "model": null, "serial": "RK-HM-650"}]}]},
{"client_id": "d1000000-0000-4000-8000-000000000000", "name": "Caledonia Aggregate", "contact": "Pete Okafor", "phone": "905-555-0124", "email": "pete@caledoniaaggregate.test", "sites": [{"name": "Pit 2", "street": "1450 Haldimand Rd 9", "city": "Caledonia", "province": "ON", "postal_code": "N3W 0A1", "equipment": [{"name": "Jaw crusher", "make": "Metso", "model": null, "serial": "MT-JC-2042"}, {"name": "Screen deck", "make": "Deister", "model": null, "serial": "DS-SD-771"}, {"name": "Loader hydraulic pump", "make": "Rexroth", "model": null, "serial": "RX-A10V-5521"}]}]},
{"client_id": "d2000000-0000-4000-8000-000000000000", "name": "Sample Farms Ltd.", "contact": "Sam Sample", "phone": "403-555-0111", "email": "sam@samplefarms.test", "sites": [{"name": "Yard", "street": "1 Range Rd 270", "city": "Red Deer County", "province": "AB", "postal_code": "T4E 0A1", "equipment": [{"name": "Water pump", "make": "Grundfos", "model": null, "serial": "GF-WP-100"}, {"name": "Grain auger", "make": "Westfield", "model": null, "serial": "WF-GA-31"}]}]}
]$json$::jsonb) loop
    continue when exists (select 1 from public.customers c
                          where c.client_id = (cu ->> 'client_id')::uuid and c.name = cu ->> 'name');
    insert into public.customers (client_id, name, contact_name, phone, email)
    values ((cu ->> 'client_id')::uuid, cu ->> 'name', cu ->> 'contact', cu ->> 'phone', cu ->> 'email')
    returning id into cid;
    for si in select jsonb_array_elements(cu -> 'sites') loop
      insert into public.customer_sites (client_id, customer_id, name, street, city, province, postal_code)
      values ((cu ->> 'client_id')::uuid, cid, si ->> 'name', si ->> 'street', si ->> 'city',
              si ->> 'province', si ->> 'postal_code')
      returning id into sid;
      for eq in select jsonb_array_elements(si -> 'equipment') loop
        insert into public.customer_equipment (client_id, site_id, name, make, model, serial)
        values ((cu ->> 'client_id')::uuid, sid, eq ->> 'name', eq ->> 'make', eq ->> 'model', eq ->> 'serial');
      end loop;
    end loop;
  end loop;
end
$load$;

-- Ids by name, looked up as postgres (sees every business).
create temp table ids as
  select 'c:' || c.name as k, c.id from public.customers c
  union all select 's:' || c.name || '/' || s.name, s.id
    from public.customer_sites s join public.customers c on c.id = s.customer_id
  union all select 'e:' || e.name, e.id from public.customer_equipment e;
grant select on ids to public;
create function pg_temp.id(k text) returns uuid language sql as $$ select id from ids where ids.k = $1 $$;

-- A stand-in for jobs (not built yet): any table with a foreign key to customers' rows is job
-- history. Rolled back with the rest.
create table public.history_probe (
  id           bigint generated always as identity primary key,
  customer_id  uuid references public.customers (id),
  site_id      uuid references public.customer_sites (id),
  equipment_id uuid references public.customer_equipment (id)
);
grant select on public.history_probe to authenticated;

-- A new customer saved on its own, with no site, checked now instead of at the end.
create function pg_temp.customer_without_site() returns void language plpgsql as $$
begin
  insert into public.customers (name) values ('Lonely Customer');
  set constraints public.customers_needs_site immediate;
end $$;

create function pg_temp.add(name text, site text default 'Shop', province text default null,
                             postal text default null, email text default null)
returns uuid language sql as $$
  select public.customers_add_customer(name, null, null, email, null, site, null, null, province, postal, null)
$$;

-- ---------------------------------------------------------------- the fake shop is there

select is((select count(*) from public.customers where client_id = 'd1000000-0000-4000-8000-000000000000'),
          5::bigint, 'Grand River has its 5 customers');
select is((select count(*) from public.customer_equipment), 17::bigint, '17 machines in all (both shops)');

-- ---------------------------------------------------------------- office: every blocked case

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office

select throws_ok($$select pg_temp.add('   ')$$, '23514', 'Add a name.', 'a customer with an empty name is refused');
select throws_ok($$select pg_temp.add('Glen''s Garage', '  ')$$, '23514', 'Add a name.',
                 'a site with an empty name is refused');
select throws_ok($$select pg_temp.add('Paris Plains Dairy')$$, '23505',
                 'There''s already a customer called Paris Plains Dairy.',
                 'a second active "Paris Plains Dairy" is refused');
select throws_ok($$select pg_temp.add(' paris plains DAIRY ')$$, '23505',
                 'There''s already a customer called paris plains DAIRY.',
                 'the duplicate check ignores case and spaces');
select throws_ok($$select pg_temp.customer_without_site()$$, '23514',
                 'Add at least one site: where the work happens.',
                 'a new customer with no site is refused');
set constraints public.customers_needs_site deferred;
select throws_ok($$select pg_temp.add('Glen''s Garage', 'Shop', 'XX')$$, '23514',
                 'Province must be a Canadian province or territory.', 'a bad province is refused (foundation''s words)');
select throws_ok($$select pg_temp.add('Glen''s Garage', 'Shop', 'NY')$$, '23514',
                 'Province must be a Canadian province or territory.', 'a US state is refused');
select throws_ok($$select pg_temp.add('Glen''s Garage', 'Shop', 'ON', '12345')$$, '23514',
                 'Postal code looks like A1A 1A1.', 'a bad postal code is refused (foundation''s words)');
select throws_ok($$select pg_temp.add('Glen''s Garage', 'Shop', 'ON', 'D1A 1A1')$$, '23514',
                 'Postal code looks like A1A 1A1.', 'a postal code starting with D is refused');
select throws_ok($$select pg_temp.add('Glen''s Garage', 'Shop', null, null, 'glen@')$$, '23514',
                 'Email looks like name@example.com.', 'the email "glen@" is refused');
select throws_ok($$update public.customers set email = 'glen at example.com' where name = 'Brant Valley Pumps'$$, '23514',
                 'Email looks like name@example.com.', 'a changed email is checked too');
select throws_ok($$update public.customers set name = '' where name = 'Brant Valley Pumps'$$, '23514',
                 'Add a name.', 'clearing a customer''s name is refused');
select throws_ok($$update public.customers set name = 'Fergus Feed & Grain' where name = 'Brant Valley Pumps'$$, '23505',
                 'There''s already a customer called Fergus Feed & Grain.', 'renaming onto another customer''s name is refused');

select lives_ok($$select pg_temp.add(' Glen''s Garage ', 'Bay 1', 'on', 'n3l0a1', 'glen@glensgarage.test')$$,
                'office adds a customer with its first site in one save');
select is((select array[c.name, s.province, s.postal_code] from public.customers c
           join public.customer_sites s on s.customer_id = c.id where c.name = 'Glen''s Garage'),
          array['Glen''s Garage', 'ON', 'N3L 0A1'], 'saved values are tidied (trimmed, capitals, postal code space)');

-- Sites and machines
select throws_ok(
  format($$insert into public.customer_sites (customer_id, name) values (%L, 'main BARN')$$, pg_temp.id('c:Paris Plains Dairy')),
  '23505', 'There''s already a site called main BARN for this customer.', 'a second "Main barn" for Paris Plains Dairy is refused');
select lives_ok(
  format($$insert into public.customer_sites (customer_id, name) values (%L, 'Main barn')$$, (select id from public.customers where name = 'Glen''s Garage')),
  'another customer may have a site with the same name');
select throws_ok(
  format($$insert into public.customer_sites (customer_id, name, postal_code) values (%L, 'Back lot', 'ABC')$$, pg_temp.id('c:Paris Plains Dairy')),
  '23514', 'Postal code looks like A1A 1A1.', 'a site''s postal code is checked on its own too');
select throws_ok(
  format($$insert into public.customer_equipment (site_id, name) values (%L, ' ')$$, pg_temp.id('s:Paris Plains Dairy/Main barn')),
  '23514', 'Add a name.', 'a machine with an empty name is refused');
select throws_ok(
  format($$insert into public.customer_equipment (site_id, name) values (%L, 'MILK PUMP #2')$$, pg_temp.id('s:Paris Plains Dairy/Main barn')),
  '23505', 'There''s already equipment called MILK PUMP #2 at this site.', 'a second "Milk pump #2" at Main barn is refused');

-- Moving
select lives_ok(
  format($$update public.customer_equipment set site_id = %L where id = %L$$,
         pg_temp.id('s:Paris Plains Dairy/Feed shed'), pg_temp.id('e:Bulk tank agitator')),
  'a machine moves to another site of the same customer');
select throws_ok(
  format($$update public.customer_equipment set site_id = %L where id = %L$$,
         pg_temp.id('s:Brant Valley Pumps/Pump shop'), pg_temp.id('e:Milk pump #1')),
  '23514', 'Equipment can only move between this customer''s sites.', 'a machine can''t move to another customer''s site');
select throws_ok(
  format($$update public.customer_sites set customer_id = %L where id = %L$$,
         pg_temp.id('c:Brant Valley Pumps'), pg_temp.id('s:Paris Plains Dairy/Feed shed')),
  '23514', 'A site can''t move to another customer.', 'a site can''t move to another customer');

-- Same business only
select throws_ok(
  format($$insert into public.customer_sites (customer_id, name) values (%L, 'Sneaky site')$$, pg_temp.id('c:Sample Farms Ltd.')),
  '42501', 'This record belongs to another business.', 'a site for another business''s customer is refused');
select throws_ok(
  format($$insert into public.customer_equipment (site_id, name) values (%L, 'Sneaky pump')$$, pg_temp.id('s:Sample Farms Ltd./Yard')),
  '42501', 'This record belongs to another business.', 'a machine at another business''s site is refused');
select throws_ok(
  format($$update public.customer_equipment set site_id = %L where id = %L$$,
         pg_temp.id('s:Sample Farms Ltd./Yard'), pg_temp.id('e:Milk pump #1')),
  '42501', 'This record belongs to another business.', 'a machine can''t move to another business''s site');

-- Archiving and bringing back
select lives_ok($$update public.customers set archived_at = now() where name = 'Cambridge Conveyor Co.'$$,
                'office archives a customer');
select ok((select archived from public.customers_customer_v1 where name = 'Cambridge Conveyor Co.'),
          'the view shows it archived');
select lives_ok($$select pg_temp.add('Cambridge Conveyor Co.', 'New plant')$$,
                'an archived customer''s name can be used by a new customer');
select throws_ok($$update public.customers set archived_at = null where name = 'Cambridge Conveyor Co.' and archived_at is not null$$,
                 '23505', 'There''s already a customer called Cambridge Conveyor Co.',
                 'bringing back is refused while an active customer has its name');
select lives_ok($$update public.customers set archived_at = now() where name = 'Cambridge Conveyor Co.' and archived_at is null$$,
                'archive the new one');
select lives_ok($$update public.customers set archived_at = null where name = 'Cambridge Conveyor Co.'
                    and id = (select id from ids where k = 'c:Cambridge Conveyor Co.')$$,
                'office brings the first one back');
select ok(not (select archived from public.customers_customer_v1 where id = pg_temp.id('c:Cambridge Conveyor Co.')),
          'it is active again');

select pg_temp.sign_out();

-- ---------------------------------------------------------------- nothing with history is deleted

insert into public.history_probe (equipment_id) values (pg_temp.id('e:Milk pump #2'));
insert into public.history_probe (customer_id, site_id) values (pg_temp.id('c:Fergus Feed & Grain'), pg_temp.id('s:Fergus Feed & Grain/Mill'));

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select throws_ok(format($$select public.customers_delete('equipment', %L)$$, pg_temp.id('e:Milk pump #2')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'a machine with a job can''t be deleted');
select throws_ok(format($$delete from public.customer_equipment where id = %L$$, pg_temp.id('e:Milk pump #2')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'not straight from the table either');
select throws_ok(format($$select public.customers_delete('site', %L)$$, pg_temp.id('s:Paris Plains Dairy/Main barn')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'a site whose machine has a job can''t be deleted');
select throws_ok(format($$select public.customers_delete('customer', %L)$$, pg_temp.id('c:Paris Plains Dairy')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'a customer whose machine has a job can''t be deleted');
select throws_ok(format($$select public.customers_delete('customer', %L)$$, pg_temp.id('c:Fergus Feed & Grain')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'a customer with a job can''t be deleted');
select throws_ok(format($$delete from public.customers where id = %L$$, pg_temp.id('c:Fergus Feed & Grain')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'not straight from the table either');
select lives_ok(format($$update public.customer_equipment set archived_at = now() where id = %L$$, pg_temp.id('e:Milk pump #2')),
                'a machine with a job can be archived instead');

select lives_ok(format($$select public.customers_delete('equipment', %L)$$, pg_temp.id('e:Milk pump #1')),
                'office deletes a machine with no jobs');
select is((select count(*) from public.customer_equipment where id = pg_temp.id('e:Milk pump #1')), 0::bigint, 'it is gone');
select throws_ok(format($$select public.customers_delete('site', %L)$$, pg_temp.id('s:Caledonia Aggregate/Pit 2')),
                 '23514', 'Add at least one site: where the work happens.', 'a customer''s last site can''t be deleted');
set constraints public.customers_needs_site deferred;
select lives_ok(format($$select public.customers_delete('customer', %L)$$, pg_temp.id('c:Caledonia Aggregate')),
                'office deletes a customer with no jobs, with its site and machines');
select is((select count(*) from public.customer_sites where customer_id = pg_temp.id('c:Caledonia Aggregate')), 0::bigint,
          'its site went with it');
select pg_temp.sign_out();
select is((select count(*) from public.customer_equipment e join ids on ids.id = e.id
           where ids.k in ('e:Jaw crusher', 'e:Screen deck', 'e:Loader hydraulic pump')), 0::bigint,
          'and its machines (checked as postgres)');

-- ---------------------------------------------------------------- the Admin may change too

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');  -- Dana, Admin
select lives_ok($$update public.customers set notes = 'Calls ahead' where name = 'Brant Valley Pumps'$$,
                'the Admin changes a customer');
select lives_ok($$select pg_temp.add('Dana''s Test Customer')$$, 'the Admin adds a customer');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a tech reads but never changes

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select ok((select count(*) from public.customers) >= 5, 'a tech reads the customers');
select ok((select count(*) from public.customer_sites) >= 7, 'a tech reads the sites (the address for the job)');
select ok((select count(*) from public.customer_equipment) >= 10, 'a tech reads the machines');
select throws_ok($$select pg_temp.add('Tech''s Customer')$$, '42501',
                 'Only an admin or office staff can change customers.', 'a tech can''t add a customer');
select throws_ok($$insert into public.customers (name) values ('Tech''s Customer')$$, '42501',
                 'Only an admin or office staff can change customers.', 'not straight into the table either');
select throws_ok($$update public.customers set phone = '555' where name = 'Brant Valley Pumps'$$, '42501',
                 'Only an admin or office staff can change customers.', 'a tech can''t change a customer');
select throws_ok($$update public.customers set archived_at = now() where name = 'Brant Valley Pumps'$$, '42501',
                 'Only an admin or office staff can change customers.', 'a tech can''t archive a customer');
select throws_ok(format($$delete from public.customer_equipment where id = %L$$, pg_temp.id('e:Feed mixer')), '42501',
                 'Only an admin or office staff can change customers.', 'a tech can''t delete a machine');
select throws_ok(format($$select public.customers_delete('equipment', %L)$$, pg_temp.id('e:Feed mixer')), '42501',
                 'Only an admin or office staff can change customers.', 'nor through customers_delete');
select throws_ok(format($$insert into public.customer_sites (customer_id, name) values (%L, 'Tech site')$$, pg_temp.id('c:Brant Valley Pumps')),
                 '42501', 'Only an admin or office staff can change customers.', 'a tech can''t add a site');
select throws_ok(format($$update public.customer_equipment set serial = 'X' where id = %L$$, pg_temp.id('e:Feed mixer')),
                 '42501', 'Only an admin or office staff can change customers.', 'a tech can''t change a machine');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the other business sees nothing of ours

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop's Admin
select is((select count(*) from public.customers where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'Other Shop reads none of Grand River''s customers');
select is((select array_agg(name) from public.customers_customer_v1), array['Sample Farms Ltd.'],
          'customers_customer_v1: only Other Shop''s own customer');
select is((select count(*) from public.customers_equipment_v1), 2::bigint, 'customers_equipment_v1: only its own 2 machines');
update public.customers set notes = 'hijacked' where client_id = 'd1000000-0000-4000-8000-000000000000';
delete from public.customer_equipment where client_id = 'd1000000-0000-4000-8000-000000000000';
select throws_ok(format($$select public.customers_delete('customer', %L)$$, pg_temp.id('c:Brant Valley Pumps')),
                 'P0002', 'That customer wasn''t found.', 'customers_delete can''t reach another business''s customer');
select throws_ok($$update public.customers_customer_v1 set name = 'x'$$, '42501', null, 'the views are read-only');
select pg_temp.sign_out();
select is((select count(*) from public.customers where notes = 'hijacked'), 0::bigint, 'nothing of Grand River''s changed');
select is((select count(*) from public.customer_equipment where client_id = 'd1000000-0000-4000-8000-000000000000'), 11::bigint,
          'nothing of Grand River''s deleted');

-- ---------------------------------------------------------------- audit

select ok((select count(*) from public.audit_log where table_name = 'customers' and action = 'update'
           and changes -> 'new' ->> 'notes' = 'Calls ahead') = 1, 'a change to a customer is in the audit log');
select ok(exists (select 1 from public.audit_log where table_name = 'customer_equipment' and action = 'delete'
                  and row_id = pg_temp.id('e:Milk pump #1')::text), 'a deleted machine is in the audit log');
select ok(exists (select 1 from public.audit_log where table_name = 'customer_sites' and action = 'insert'),
          'added sites are in the audit log');

select * from finish();
rollback;
