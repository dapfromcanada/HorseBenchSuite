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
