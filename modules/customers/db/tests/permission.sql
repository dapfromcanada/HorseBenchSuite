-- Phase 5 slice 5.1 (Derek, 2026-12-19; SPEC "Phase 5, slice 5.1: roles and switches"): adding,
-- changing, archiving, deleting and importing customers, sites and equipment ask
-- foundation_caller_can('customers'), in customers_require_changer().
-- Both ways: a tech with it switched on (their own switch, or the shop's default for techs) is
-- allowed; an office person with it switched off is refused at the database, "You can't change
-- customers. Ask an admin to turn it on for you.", and nothing changes. A tech by default keeps
-- today's words. A person's own switch beats the shop default. The wall and the person check stay.
-- Uses its own customer "Switch Test Ltd." (made as postgres). Everything is rolled back.
--
--   Grand River: Dana (Admin) d1..01, Priya (office) d1..02, Marcus (tech) d1..03, Tom (tech) d1..05

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when agent then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
         else json_build_object('sub', uid, 'role', 'authenticated') end::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

insert into public.customers (client_id, name) values ('d1000000-0000-4000-8000-000000000000', 'Switch Test Ltd.');
insert into public.customer_sites (client_id, customer_id, name)
  select c.client_id, c.id, s.site_name from public.customers c cross join (values ('Yard'), ('Back lot')) s (site_name)
  where c.name = 'Switch Test Ltd.';
insert into public.customer_equipment (client_id, site_id, name)
  select s.client_id, s.id, m.name from public.customer_sites s
  join public.customers c on c.id = s.customer_id and c.name = 'Switch Test Ltd.' and s.name = 'Yard'
  cross join (values ('Switch pump 1'), ('Switch pump 2')) m (name);

create temp table k (k text primary key, id uuid);
grant select on k to public;
insert into k
  select 'customer', id from public.customers where name = 'Switch Test Ltd.'
  union all select 'yard', s.id from public.customer_sites s join public.customers c on c.id = s.customer_id
    where c.name = 'Switch Test Ltd.' and s.name = 'Yard'
  union all select 'back lot', s.id from public.customer_sites s join public.customers c on c.id = s.customer_id
    where c.name = 'Switch Test Ltd.' and s.name = 'Back lot'
  union all select 'pump 1', id from public.customer_equipment where name = 'Switch pump 1'
  union all select 'pump 2', id from public.customer_equipment where name = 'Switch pump 2'
  union all select 'other shop customer', id from public.customers where name = 'Sample Farms Ltd.';
create function pg_temp.id(name text) returns uuid language sql as $$ select id from k where k.k = $1 $$;

create temp table files (k text primary key, rows jsonb);
grant select on files to public;
insert into files values
  ('customers', '[{"line": 2, "customer": "Switch Imported Ltd.", "site": "Shop"}]'),
  ('equipment', '[{"line": 2, "customer": "Switch Test Ltd.", "site": "Back lot", "name": "Switch lathe"}]');

create function pg_temp.snapshot() returns text language sql as $$
  select concat_ws('|',
    (select count(*) from public.customers where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select count(*) from public.customer_sites where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select count(*) from public.customer_equipment where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select string_agg(concat_ws(',', name, contact_name, phone, notes, archived_at), ';' order by id)
       from public.customers where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select string_agg(concat_ws(',', name, street, archived_at), ';' order by id)
       from public.customer_sites where client_id = 'd1000000-0000-4000-8000-000000000000'),
    (select string_agg(concat_ws(',', site_id, name, serial, archived_at), ';' order by id)
       from public.customer_equipment where client_id = 'd1000000-0000-4000-8000-000000000000'))
$$;

-- Every kind of change, for the "refused" side.
create temp table tries (n serial, what text, sql text);
grant select on tries to public;
insert into tries (what, sql) values
  ('add a customer with its first site',
     $$select public.customers_add_customer('Switched Off Customer', null, null, null, null, 'Shop', null, null, null, null, null)$$),
  ('add a customer (straight into the table)', $$insert into public.customers (name) values ('Switched Off Customer')$$),
  ('change a customer''s contact', format($$update public.customers set contact_name = 'X', phone = '519-555-0199' where id = %L$$, pg_temp.id('customer'))),
  ('archive a customer', format($$update public.customers set archived_at = now() where id = %L$$, pg_temp.id('customer'))),
  ('delete a customer', format($$select public.customers_delete('customer', %L)$$, pg_temp.id('customer'))),
  ('add a site', format($$insert into public.customer_sites (customer_id, name) values (%L, 'Off site')$$, pg_temp.id('customer'))),
  ('change a site', format($$update public.customer_sites set street = '1 Off Rd' where id = %L$$, pg_temp.id('yard'))),
  ('archive a site', format($$update public.customer_sites set archived_at = now() where id = %L$$, pg_temp.id('back lot'))),
  ('delete a site', format($$select public.customers_delete('site', %L)$$, pg_temp.id('back lot'))),
  ('add a machine', format($$insert into public.customer_equipment (site_id, name) values (%L, 'Off machine')$$, pg_temp.id('yard'))),
  ('change a machine', format($$update public.customer_equipment set serial = 'OFF-1' where id = %L$$, pg_temp.id('pump 1'))),
  ('archive a machine', format($$update public.customer_equipment set archived_at = now() where id = %L$$, pg_temp.id('pump 2'))),
  ('delete a machine', format($$delete from public.customer_equipment where id = %L$$, pg_temp.id('pump 2'))),
  ('import customers', $$select count(*) from public.customers_import((select rows from files where k = 'customers'), true)$$),
  ('preview an equipment import', $$select count(*) from public.customers_import_equipment((select rows from files where k = 'equipment'), false)$$);

create function pg_temp.refused(who uuid, words text, label text) returns setof text language plpgsql as $$
declare t record;
begin
  for t in select * from tries order by n loop
    perform pg_temp.sign_in(who);
    return query select throws_ok(t.sql, '42501', words, label || ': ' || t.what || ' is refused');
    perform pg_temp.sign_out();
  end loop;
end $$;

-- ---------------------------------------------------------------- the built-in defaults: as today

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select is(public.foundation_caller_can('customers'), false, 'a tech doesn''t have "customers" by default');
select throws_ok($$insert into public.customers (name) values ('Tech''s Customer')$$, '42501',
                 'Only an admin or office staff can change customers.', 'so a tech is refused with today''s words');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select is(public.foundation_caller_can('customers'), true, 'an office person has "customers" by default');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- an office person switched off: refused

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000002', 'customers', false)$$,
                'Dana switches "customers" off for Priya');
select pg_temp.sign_out();

create temp table before_off as select pg_temp.snapshot() as s;
select pg_temp.refused('d1000000-0000-4000-8000-000000000002',
                       'You can''t change customers. Ask an admin to turn it on for you.', 'Priya, office, switched off');
select is(pg_temp.snapshot(), (select s from before_off), 'nothing changed while Priya was switched off');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.customers where id = pg_temp.id('customer')), 1::bigint, 'Priya still reads customers');
select lives_ok(format($$select public.customers_check_place(%L, %L, null)$$, pg_temp.id('customer'), pg_temp.id('yard')),
                'and checks a place');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000002', 'customers', null)$$,
                'Dana puts Priya back to the default');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a tech switched on: allowed

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');  -- Dana, Admin
select lives_ok($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000003', 'customers', true)$$,
                'Dana switches "customers" on for Marcus');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech, switched on
select is(public.foundation_caller_can('customers'), true, 'Marcus now has "customers"');
select lives_ok($$select public.customers_add_customer('Marcus Customer', 'Mo', '519-555-0144', null, null, 'Shop', null, null, null, null, null)$$,
                'Marcus adds a customer with its first site');
select lives_ok(format($$update public.customers set contact_name = 'Marcus set this', phone = '519-555-0145' where id = %L$$, pg_temp.id('customer')),
                'Marcus changes a customer''s contact');
select lives_ok(format($$insert into public.customer_sites (customer_id, name) values (%L, 'Marcus site')$$, pg_temp.id('customer')),
                'Marcus adds a site');
select lives_ok(format($$update public.customer_sites set street = '9 Marcus Rd' where id = %L$$, pg_temp.id('yard')),
                'Marcus changes a site');
select lives_ok(format($$insert into public.customer_equipment (site_id, name) values (%L, 'Marcus machine')$$, pg_temp.id('yard')),
                'Marcus adds a machine');
select lives_ok(format($$update public.customer_equipment set serial = 'MB-1' where id = %L$$, pg_temp.id('pump 1')),
                'Marcus changes a machine');
select lives_ok(format($$update public.customer_equipment set archived_at = now() where id = %L$$, pg_temp.id('pump 1')),
                'Marcus archives a machine');
select lives_ok(format($$select public.customers_delete('equipment', %L)$$, pg_temp.id('pump 2')), 'Marcus deletes a machine');
select is((select count(*) from public.customers_import_equipment((select rows from files where k = 'equipment'), true)
           where cardinality(problems) = 0), 1::bigint, 'Marcus imports equipment');
select is((select count(*) from public.customers_import((select rows from files where k = 'customers'), true)
           where cardinality(problems) = 0), 1::bigint, 'Marcus imports customers');
select lives_ok(format($$update public.customer_sites set archived_at = now() where id = %L$$, pg_temp.id('back lot')),
                'Marcus archives a site');
select lives_ok(format($$select public.customers_delete('site', %L)$$, pg_temp.id('back lot')), 'Marcus deletes a site');
select lives_ok(format($$update public.customers set archived_at = now() where id = %L$$, pg_temp.id('customer')),
                'Marcus archives a customer');
-- The switch is for his own business only.
select is((select count(*) from public.customers where id = pg_temp.id('other shop customer')), 0::bigint,
          'Marcus still sees none of Other Shop''s customers');
select pg_temp.sign_out();
select is((select count(*) from public.customers where name = 'Sample Farms Ltd.' and notes is not distinct from null), 1::bigint,
          'and Other Shop''s customer is untouched');
select is((select count(*) from public.customers where name in ('Marcus Customer', 'Switch Imported Ltd.')), 2::bigint,
          'Marcus''s new customers are saved');

-- A tech switched on is still a person: with the agent mark, refused.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003', true);
select throws_ok(format($$update public.customers set notes = 'agent' where id = %L$$, pg_temp.id('customer')),
                 '42501', 'A person has to do this.', 'Marcus''s agent is refused even with the switch on');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the shop's default for techs

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom, tech
select throws_ok(format($$update public.customers set notes = 'Tom' where id = %L$$, pg_temp.id('customer')),
                 '42501', 'Only an admin or office staff can change customers.', 'Tom, a tech, is refused by default');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$select public.foundation_set_role_permission('tech', 'customers', true)$$, 'Dana turns "customers" on for all techs');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select lives_ok(format($$update public.customers set notes = 'Tom was here' where id = %L$$, pg_temp.id('customer')),
                'now Tom, a tech, changes a customer');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$select public.foundation_set_role_permission('tech', 'customers', null)$$, 'Dana puts techs back to the default');
select pg_temp.sign_out();

-- Her own switch beats the shop's default: office off for everyone, Priya on.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$select public.foundation_set_role_permission('office', 'customers', false)$$, 'Dana turns "customers" off for all office people');
select lives_ok($$select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000002', 'customers', true)$$,
                'and on for Priya herself');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format($$update public.customers set notes = 'Priya''s switch wins' where id = %L$$, pg_temp.id('customer')),
                'Priya changes a customer: her own switch wins');
select pg_temp.sign_out();

-- An admin always can, even with the office default off.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok(format($$update public.customers set notes = 'Dana' where id = %L$$, pg_temp.id('customer')), 'Dana, an admin, always can');
select pg_temp.sign_out();

select * from finish();
rollback;
