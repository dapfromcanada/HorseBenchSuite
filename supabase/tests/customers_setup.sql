-- customers' setup step (modules/customers/SPEC.md "Setup step"; docs/CONTRACTS.md §9): a
-- brand-new business is not done, with its line; after one customer with a site it is done;
-- both fake shops are done. Also the module row, version and setup_steps row. Rolled back.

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

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text, status text)
returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, status);
$$;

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

-- ---------------------------------------------------------------- registered

select results_eq($$select name, core from public.modules where code = 'customers'$$,
                  $$values ('Customers'::text, true)$$, 'customers is a core module');
select is((select version from public.module_versions where module = 'customers'), '0.1.0',
          'module_versions shows customers at 0.1.0');
select results_eq($$select title, required, after, screen, add_on from public.setup_steps where module = 'customers'$$,
                  $$values ('Customers'::text, false, array['foundation'], '/customers'::text, false)$$,
                  'the setup step: "Customers", optional, after foundation, not an add-on');

-- ---------------------------------------------------------------- both fake shops are done

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select results_eq($$select done, missing from public.customers_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Grand River: done');
select results_eq($$select done from public.foundation_setup_overview() where module = 'customers'$$,
                  $$values (true)$$, 'the setup list shows Grand River''s Customers step done');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select results_eq($$select done, missing from public.customers_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'Other Shop: done (asked by its tech)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a brand-new business

insert into public.clients (id, name, plan_code) values
  ('c5000000-0000-4000-8000-0000000000c5', 'Customers Setup Test', 'team_5');
select public.foundation_turn_module_on('c5000000-0000-4000-8000-0000000000c5', m.code)
from public.modules m where m.core;
select pg_temp.make_user('c5000000-0000-4000-8000-0000000005c1', 'c5000000-0000-4000-8000-0000000000c5',
                         'owner@cust-setup.test', 'Cy Owner', 'owner', 'active');

select pg_temp.sign_in('c5000000-0000-4000-8000-0000000005c1');
select results_eq($$select done, missing from public.customers_setup_status()$$,
                  $$values (false, array['Add your first customer, or import your customer list.'])$$,
                  'a brand-new business: not done, with its line');
select results_eq($$select module, can_start from public.foundation_setup_overview()
                    where module in ('foundation', 'customers') order by step_no$$,
                  $$values ('foundation'::text, true), ('customers'::text, false)$$,
                  'the setup list: Business details first, then Customers (waits for it)');
select is((select count(*) from public.customers_customer_v1), 0::bigint, 'it sees none of the fake shops'' customers');

select lives_ok($$select public.customers_add_customer('First Customer', null, null, null, null, 'Shop', null, null, null, null, null)$$,
                'the admin adds one customer with a site');
select results_eq($$select done, missing from public.customers_setup_status()$$,
                  $$values (true, '{}'::text[])$$, 'after one customer with a site: done');

update public.customers set archived_at = now();
select ok(not (select done from public.customers_setup_status()), 'an archived customer doesn''t count');
update public.customers set archived_at = null;
update public.customer_sites set archived_at = now();
select ok(not (select done from public.customers_setup_status()), 'nor a customer whose only site is archived');
select pg_temp.sign_out();

-- Nobody signed in: no row.
select is((select count(*) from public.customers_setup_status()), 0::bigint, 'nobody signed in: no answer');

select * from finish();
rollback;
