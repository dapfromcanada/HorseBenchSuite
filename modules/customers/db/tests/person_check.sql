-- A person approves (outside audit C2; Derek, 2026-12-12; foundation SPEC "A person approves").
-- Every add, change, archive, delete and import of customers (with their contact details), sites
-- and equipment needs a signed-in person: a token with the hbs_agent mark (top level or in
-- app_metadata) is refused, "A person has to do this.", and nothing changes. The same calls
-- without the mark work as today. Reading stays allowed.
-- Uses its own customer "Person Check Ltd." (made as postgres). Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent text default null) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case agent
      when 'top' then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
      when 'app_metadata' then json_build_object('sub', uid, 'role', 'authenticated',
                                                 'app_metadata', json_build_object('hbs_agent', true))
      else json_build_object('sub', uid, 'role', 'authenticated')
    end::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- Test rows: a customer with two sites and two machines, as our side.
insert into public.customers (client_id, name, contact_name)
  values ('d1000000-0000-4000-8000-000000000000', 'Person Check Ltd.', 'Pat Check');
insert into public.customer_sites (client_id, customer_id, name)
  select c.client_id, c.id, s.site_name from public.customers c cross join (values ('Yard'), ('Back lot')) s (site_name)
  where c.name = 'Person Check Ltd.';
insert into public.customer_equipment (client_id, site_id, name)
  select s.client_id, s.id, m.name from public.customer_sites s
  join public.customers c on c.id = s.customer_id and c.name = 'Person Check Ltd.' and s.name = 'Yard'
  cross join (values ('Check pump 1'), ('Check pump 2')) m (name);

create temp table k (k text primary key, id uuid);
grant select on k to public;
insert into k
  select 'customer', id from public.customers where name = 'Person Check Ltd.'
  union all select 'yard', s.id from public.customer_sites s join public.customers c on c.id = s.customer_id
    where c.name = 'Person Check Ltd.' and s.name = 'Yard'
  union all select 'back lot', s.id from public.customer_sites s join public.customers c on c.id = s.customer_id
    where c.name = 'Person Check Ltd.' and s.name = 'Back lot'
  union all select 'pump 1', id from public.customer_equipment where name = 'Check pump 1'
  union all select 'pump 2', id from public.customer_equipment where name = 'Check pump 2';
create function pg_temp.id(name text) returns uuid language sql as $$ select id from k where k.k = $1 $$;

-- The files an agent might import.
create temp table files (k text primary key, rows jsonb);
grant select on files to public;
insert into files values
  ('customers', '[{"line": 2, "customer": "Agent Imported Ltd.", "site": "Shop", "contact_name": "Ann Agent"}]'),
  ('equipment', '[{"line": 2, "customer": "Person Check Ltd.", "site": "Back lot", "name": "Imported lathe"}]');

-- Counts and values that must not change while the agent tries, taken as postgres.
create function pg_temp.snapshot() returns text language sql as $$
  select concat_ws('|',
    (select count(*) from public.customers where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select count(*) from public.customer_sites where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select count(*) from public.customer_equipment where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select string_agg(concat_ws(',', name, contact_name, phone, email, notes, archived_at), ';' order by id)
       from public.customers where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select string_agg(concat_ws(',', customer_id, name, street, city, notes, archived_at), ';' order by id)
       from public.customer_sites where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select string_agg(concat_ws(',', site_id, name, make, serial, notes, archived_at), ';' order by id)
       from public.customer_equipment where client_id = 'd1000000-0000-4000-8000-000000000000'))
$$;
create temp table before_agent as select pg_temp.snapshot() as s;

-- ---------------------------------------------------------------- Priya with the agent mark: refused

-- Each change, with the mark at the top level and in app_metadata (alternating).
create temp table tries (n serial, mark text, what text, sql text);
grant select on tries to public;
insert into tries (mark, what, sql) values
  ('top',          'add a customer (straight into the table)',
     $$insert into public.customers (name) values ('Agent Customer')$$),
  ('app_metadata', 'add a customer with its first site',
     $$select public.customers_add_customer('Agent Customer', null, null, null, null, 'Shop', null, null, null, null, null)$$),
  ('top',          'change a customer''s contact details',
     format($$update public.customers set contact_name = 'Agent', phone = '519-555-0000', email = 'a@b.test' where id = %L$$, pg_temp.id('customer'))),
  ('app_metadata', 'change a customer''s name',
     format($$update public.customers set name = 'Renamed by agent' where id = %L$$, pg_temp.id('customer'))),
  ('top',          'archive a customer',
     format($$update public.customers set archived_at = now() where id = %L$$, pg_temp.id('customer'))),
  ('app_metadata', 'delete a customer',
     format($$select public.customers_delete('customer', %L)$$, pg_temp.id('customer'))),
  ('top',          'delete a customer (straight from the table)',
     format($$delete from public.customers where id = %L$$, pg_temp.id('customer'))),
  ('app_metadata', 'add a site',
     format($$insert into public.customer_sites (customer_id, name) values (%L, 'Agent site')$$, pg_temp.id('customer'))),
  ('top',          'change a site''s address',
     format($$update public.customer_sites set street = '1 Agent Rd', city = 'Paris' where id = %L$$, pg_temp.id('yard'))),
  ('app_metadata', 'archive a site',
     format($$update public.customer_sites set archived_at = now() where id = %L$$, pg_temp.id('back lot'))),
  ('top',          'delete a site',
     format($$select public.customers_delete('site', %L)$$, pg_temp.id('back lot'))),
  ('app_metadata', 'delete a site (straight from the table)',
     format($$delete from public.customer_sites where id = %L$$, pg_temp.id('back lot'))),
  ('top',          'add a machine',
     format($$insert into public.customer_equipment (site_id, name) values (%L, 'Agent machine')$$, pg_temp.id('yard'))),
  ('app_metadata', 'change a machine',
     format($$update public.customer_equipment set serial = 'AGENT-1' where id = %L$$, pg_temp.id('pump 1'))),
  ('top',          'move a machine to another of the customer''s sites',
     format($$update public.customer_equipment set site_id = %L where id = %L$$, pg_temp.id('back lot'), pg_temp.id('pump 1'))),
  ('app_metadata', 'archive a machine',
     format($$update public.customer_equipment set archived_at = now() where id = %L$$, pg_temp.id('pump 2'))),
  ('top',          'delete a machine',
     format($$select public.customers_delete('equipment', %L)$$, pg_temp.id('pump 2'))),
  ('app_metadata', 'delete a machine (straight from the table)',
     format($$delete from public.customer_equipment where id = %L$$, pg_temp.id('pump 2'))),
  ('top',          'import customers (save)',
     $$select count(*) from public.customers_import((select rows from files where k = 'customers'), true)$$),
  ('app_metadata', 'import customers (preview)',
     $$select count(*) from public.customers_import((select rows from files where k = 'customers'), false)$$),
  ('top',          'import equipment (save)',
     $$select count(*) from public.customers_import_equipment((select rows from files where k = 'equipment'), true)$$),
  ('app_metadata', 'import equipment (preview)',
     $$select count(*) from public.customers_import_equipment((select rows from files where k = 'equipment'), false)$$);

-- One refusal test per change: Priya (office) with the mark.
create function pg_temp.agent_try(n int) returns setof text language plpgsql as $$
declare t record;
begin
  select * into t from tries where tries.n = agent_try.n;
  perform pg_temp.sign_in('d1000000-0000-4000-8000-000000000002', t.mark);
  return query select throws_ok(t.sql, '42501', 'A person has to do this.',
                                'Priya with the agent mark (' || t.mark || '): ' || t.what || ' is refused');
  perform pg_temp.sign_out();
end $$;
select pg_temp.agent_try(n) from tries order by n;

-- Dana (Admin) with the mark, too.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001', 'top');
select throws_ok(format($$update public.customers set notes = 'agent' where id = %L$$, pg_temp.id('customer')),
                 '42501', 'A person has to do this.', 'Dana (Admin) with the agent mark: changing a customer is refused');
select pg_temp.sign_out();

select is(pg_temp.snapshot(), (select s from before_agent), 'nothing changed while the agent tried');

-- ---------------------------------------------------------------- reading stays allowed

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002', 'top');
select is((select count(*) from public.customers where name = 'Person Check Ltd.'), 1::bigint,
          'Priya with the agent mark still reads the customer');
select is((select count(*) from public.customers_equipment_v1 where name like 'Check pump _'), 2::bigint,
          'and its machines, through the view');
select lives_ok(format($$select public.customers_check_place(%L, %L, %L)$$, pg_temp.id('customer'), pg_temp.id('yard'), pg_temp.id('pump 1')),
                'and checks a place (it changes nothing)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the same changes by Priya, a person: work as today

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into public.customers (name) values ('Person Customer')$$, 'Priya adds a customer (straight into the table)');
select lives_ok($$insert into public.customer_sites (customer_id, name) select id, 'Shop' from public.customers where name = 'Person Customer'$$,
                'and its first site');
select lives_ok($$select public.customers_add_customer('Person Customer 2', null, null, null, null, 'Shop', null, null, null, null, null)$$,
                'Priya adds a customer with its first site');
select lives_ok(format($$update public.customers set contact_name = 'Pat Person', phone = '519-555-0101', email = 'pat@check.test' where id = %L$$,
                       pg_temp.id('customer')), 'Priya changes a customer''s contact details');
select lives_ok(format($$insert into public.customer_sites (customer_id, name) values (%L, 'Person site')$$, pg_temp.id('customer')),
                'Priya adds a site');
select lives_ok(format($$update public.customer_sites set street = '1 Person Rd', city = 'Paris' where id = %L$$, pg_temp.id('yard')),
                'Priya changes a site''s address');
select lives_ok(format($$insert into public.customer_equipment (site_id, name) values (%L, 'Person machine')$$, pg_temp.id('yard')),
                'Priya adds a machine');
select lives_ok(format($$update public.customer_equipment set serial = 'PERSON-1' where id = %L$$, pg_temp.id('pump 1')),
                'Priya changes a machine');
select lives_ok(format($$update public.customer_equipment set site_id = %L where id = %L$$, pg_temp.id('back lot'), pg_temp.id('pump 1')),
                'Priya moves a machine to another of the customer''s sites');
select lives_ok(format($$update public.customer_equipment set archived_at = now() where id = %L$$, pg_temp.id('pump 1')),
                'Priya archives a machine');
select lives_ok(format($$select public.customers_delete('equipment', %L)$$, pg_temp.id('pump 2')), 'Priya deletes a machine');
select lives_ok($$select count(*) from public.customers_import_equipment((select rows from files where k = 'equipment'), false)$$,
                'Priya previews an equipment import');
select is((select count(*) from public.customers_import_equipment((select rows from files where k = 'equipment'), true)
           where cardinality(problems) = 0), 1::bigint, 'Priya imports equipment');
select lives_ok($$select count(*) from public.customers_import((select rows from files where k = 'customers'), false)$$,
                'Priya previews a customer import');
select is((select count(*) from public.customers_import((select rows from files where k = 'customers'), true)
           where cardinality(problems) = 0), 1::bigint, 'Priya imports customers');
select lives_ok(format($$update public.customer_sites set archived_at = now() where id = %L$$, pg_temp.id('back lot')),
                'Priya archives a site');
select lives_ok(format($$select public.customers_delete('site', %L)$$, pg_temp.id('back lot')), 'Priya deletes a site');
select lives_ok(format($$update public.customers set archived_at = now() where id = %L$$, pg_temp.id('customer')),
                'Priya archives a customer');
select lives_ok(format($$update public.customers set name = 'Person Check Renamed Ltd.' where id = %L$$, pg_temp.id('customer')),
                'Priya changes a customer''s name');
select lives_ok(format($$select public.customers_delete('customer', %L)$$, pg_temp.id('customer')), 'Priya deletes a customer');
select pg_temp.sign_out();

select is((select count(*) from public.customers where id = pg_temp.id('customer')), 0::bigint, 'the customer is gone');
select is((select count(*) from public.customers where name in ('Person Customer', 'Person Customer 2', 'Agent Imported Ltd.')),
          3::bigint, 'and the customers Priya added and imported are there');

-- ---------------------------------------------------------------- the old refusals keep their words

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech, a person
select throws_ok($$insert into public.customers (name) values ('Tech''s Customer')$$, '42501',
                 'Only an admin or office staff can change customers.', 'a tech (a person) still gets the office message');
select pg_temp.sign_out();

select * from finish();
rollback;
