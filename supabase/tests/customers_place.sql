-- customers_check_place (modules/customers/SPEC.md, "Functions and views offered", "Rules"):
-- what jobs calls on every job create and change. On the fake shop: Paris Plains Dairy / Main
-- barn / Milk pump #2 fits; Main barn with Feed mixer doesn't; another business's site is
-- refused; anything archived is refused. Everything is rolled back.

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

create temp table ids as
  select 'c:' || c.name as k, c.id from public.customers c
  union all select 's:' || c.name || '/' || s.name, s.id
    from public.customer_sites s join public.customers c on c.id = s.customer_id
  union all select 'e:' || e.name, e.id from public.customer_equipment e;
grant select on ids to public;
create function pg_temp.id(k text) returns uuid language sql as $$ select id from ids where ids.k = $1 $$;

-- The call jobs makes, as text for throws_ok / lives_ok.
create function pg_temp.place(c text, s text, e text) returns text language sql as $$
  select format('select public.customers_check_place(%L, %L, %L)', pg_temp.id(c), pg_temp.id(s), pg_temp.id(e))
$$;

-- ---------------------------------------------------------------- fits

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select lives_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Milk pump #2'),
                'Paris Plains Dairy / Main barn / Milk pump #2 fits');
select lives_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', null),
                'Paris Plains Dairy / Main barn with no machine fits');
select is((select public.customers_check_place(pg_temp.id('c:Paris Plains Dairy'), pg_temp.id('s:Paris Plains Dairy/Main barn'),
                                               pg_temp.id('e:Milk pump #2'))::text), '', 'a fit returns nothing');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select lives_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Feed shed', 'e:Feed mixer'),
                'a tech''s call works the same (read only)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- doesn't fit

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Feed mixer'),
                 '23514', 'That equipment isn''t at this site.', 'Main barn with Feed mixer is refused');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Brant Valley Pumps/Pump shop', null),
                 '23514', 'That site isn''t one of this customer''s.', 'another customer''s site is refused');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Brant Valley Pumps/Pump shop', 'e:Gear pump GP-7'),
                 '23514', 'That site isn''t one of this customer''s.', 'another customer''s site and its machine are refused');
select throws_ok(pg_temp.place(null, 's:Paris Plains Dairy/Main barn', null),
                 '23502', 'Choose a customer.', 'no customer is refused');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', null, null),
                 '23502', 'Choose a site.', 'no site is refused');

-- ---------------------------------------------------------------- another business

select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Sample Farms Ltd./Yard', null),
                 '42501', 'This record belongs to another business.', 'another business''s site is refused');
select throws_ok(pg_temp.place('c:Sample Farms Ltd.', 's:Sample Farms Ltd./Yard', null),
                 '42501', 'This record belongs to another business.', 'another business''s customer and site are refused');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Water pump'),
                 '42501', 'This record belongs to another business.', 'another business''s machine is refused');
select throws_ok(format('select public.customers_check_place(%L, %L, null)', gen_random_uuid(), gen_random_uuid()),
                 '42501', 'This record belongs to another business.', 'ids that aren''t ours are refused the same way');
select pg_temp.sign_out();

-- Other Shop's tech can't use Grand River's place either.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Milk pump #2'),
                 '42501', 'This record belongs to another business.', 'Other Shop can''t use Grand River''s customer');
select lives_ok(pg_temp.place('c:Sample Farms Ltd.', 's:Sample Farms Ltd./Yard', 'e:Grain auger'),
                'Other Shop''s own place fits');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- archived takes no new work

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
update public.customers set archived_at = now() where id = pg_temp.id('c:Paris Plains Dairy');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Milk pump #2'),
                 '23514', 'Paris Plains Dairy is archived. Bring it back first.', 'an archived customer is refused');
update public.customers set archived_at = null where id = pg_temp.id('c:Paris Plains Dairy');
select lives_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Milk pump #2'),
                'brought back, it fits again');

update public.customer_sites set archived_at = now() where id = pg_temp.id('s:Paris Plains Dairy/Main barn');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', null),
                 '23514', 'Main barn is archived. Bring it back first.', 'an archived site is refused');
update public.customer_sites set archived_at = null where id = pg_temp.id('s:Paris Plains Dairy/Main barn');

update public.customer_equipment set archived_at = now() where id = pg_temp.id('e:Milk pump #2');
select throws_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Milk pump #2'),
                 '23514', 'Milk pump #2 is archived. Bring it back first.', 'an archived machine is refused');
select lives_ok(pg_temp.place('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Milk pump #1'),
                'another machine at the same site still fits');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the views jobs reads

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select results_eq(
  format($$select name, customer_id, archived from public.customers_equipment_v1 where id = %L$$, pg_temp.id('e:Milk pump #2')),
  format($$values ('Milk pump #2'::text, %L::uuid, true)$$, pg_temp.id('c:Paris Plains Dairy')),
  'customers_equipment_v1 gives the machine''s customer and its archived flag');
select results_eq(
  format($$select name, street, city, province, postal_code, archived from public.customers_site_v1 where id = %L$$,
         pg_temp.id('s:Paris Plains Dairy/Main barn')),
  $$values ('Main barn'::text, '2310 Paris Plains Church Rd'::text, 'Paris'::text, 'ON'::text, 'N3L 0A1'::text, false)$$,
  'customers_site_v1 gives the address');
select results_eq(
  format($$select name, contact_name, phone, email, archived from public.customers_customer_v1 where id = %L$$,
         pg_temp.id('c:Paris Plains Dairy')),
  $$values ('Paris Plains Dairy'::text, 'Hannah Vos'::text, '519-555-0177'::text, 'hannah@parisplainsdairy.test'::text, false)$$,
  'customers_customer_v1 gives the main contact');
select is((select count(*) from public.customers_site_v1), 7::bigint, 'customers_site_v1: Grand River''s 7 sites only');
select pg_temp.sign_out();

select * from finish();
rollback;
