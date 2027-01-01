-- money's setup step "Money settings" (modules/money/SPEC.md "Setup step"; docs/CONTRACTS.md §9):
-- not done for a brand-new business, with what's missing; done for both fake shops; drafting
-- blocked with the message when not done, approving blocked without invoice numbers; the tax must
-- match the business's registration. Everything is rolled back.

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

create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, 'active');
$$;

-- ---------------------------------------------------------------- registered

select is((select array[title, screen] from public.setup_steps where module = 'money'),
          array['Money settings', '/m/money/settings'], 'money''s setup step "Money settings" is registered');
select ok((select required and not add_on and after = array['foundation'] from public.setup_steps where module = 'money'),
          'required, not an add-on, after foundation (business details)');
select ok((select core from public.modules where code = 'money'), 'money is core');
select is((select version from public.module_versions where module = 'money'), '0.6.8', 'module_versions: money 0.6.8');

-- ---------------------------------------------------------------- the fake shops: done

-- The seed (shell) holds both shops' settings from clients.json. If it doesn't yet, they are put
-- in here with the same values, and the diag says so.
select diag(case when (select count(*) from public.money_settings
                       where client_id in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000')) = 2
                 then 'both shops'' money settings come from the seed'
                 else 'the seed has no money settings yet: this test puts clients.json''s in' end);
insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001),
       ('d2000000-0000-4000-8000-000000000000',  9500, 'CAD', 'GST',  5, 30, 2001)
on conflict (client_id) do nothing;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select results_eq($$select done, missing from public.money_setup_status()$$, $$values (true, '{}'::text[])$$, 'Grand River: done');
select ok((select done from public.foundation_setup_overview() where module = 'money'), 'Grand River''s setup list shows Money settings done');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select results_eq($$select done, missing from public.money_setup_status()$$, $$values (true, '{}'::text[])$$,
                  'Other Shop: done (asked by its tech, who can''t read the settings themselves)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a brand-new business

insert into public.clients (id, name, plan_code) values ('c8000000-0000-4000-8000-0000000000c8', 'Money Setup M', 'team_5');
select public.foundation_turn_module_on('c8000000-0000-4000-8000-0000000000c8', m.code) from public.modules m where m.core;
select pg_temp.make_user('c8000000-0000-4000-8000-0000000008c1', 'c8000000-0000-4000-8000-0000000000c8',
                         'owner@money-m.test', 'Mo Owner', 'owner');

select pg_temp.sign_in('c8000000-0000-4000-8000-0000000008c1');
select results_eq($$select done, missing from public.money_setup_status()$$,
                  $$values (false, array['Set up your labour rate and taxes first.', 'Set up your invoice numbers first.'])$$,
                  'a brand-new business: not done, both lines missing');
select results_eq($$select done, required from public.foundation_setup_overview() where module = 'money'$$,
                  $$values (false, true)$$, 'the setup list carries it: required, not done');
select throws_ok($$select public.money_draft_from_job(gen_random_uuid())$$, '23514', 'Set up your labour rate and taxes first.',
                 'drafting is blocked with the message');

-- A labour rate and 13%, but the business hasn't said whether it's tax registered: no guessing.
insert into public.money_settings (labour_rate_cents_per_h, tax_name, tax_rate_percent) values (8000, 'HST', 13);
select is((select currency from public.money_settings), 'CAD', 'the currency is the business''s');
select results_eq($$select done, missing from public.money_setup_status()$$,
                  $$values (false, array['Set up your labour rate and taxes first.', 'Set up your invoice numbers first.'])$$,
                  'registration not known: taxes not set up');
select pg_temp.sign_out();
update public.clients set tax_registered = true, tax_number = '111222333RT0001' where id = 'c8000000-0000-4000-8000-0000000000c8';
select pg_temp.sign_in('c8000000-0000-4000-8000-0000000008c1');
select results_eq($$select done, missing from public.money_setup_status()$$,
                  $$values (false, array['Set up your invoice numbers first.'])$$,
                  'registered, 13% HST: only the invoice numbers missing');
update public.money_settings set tax_rate_percent = 0;
select results_eq($$select done, missing from public.money_setup_status()$$,
                  $$values (false, array['Set up your labour rate and taxes first.', 'Set up your invoice numbers first.'])$$,
                  'registered but 0%: never taken as "no tax"');
select throws_ok($$select public.money_draft_from_job(gen_random_uuid())$$, '23514', 'Set up your labour rate and taxes first.',
                 'and drafting is blocked');
update public.money_settings set tax_rate_percent = 13, payment_terms_days = 15, next_invoice_number = 100;
select results_eq($$select done, missing from public.money_setup_status()$$, $$values (true, '{}'::text[])$$,
                  'labour rate, tax, terms and the next number: done');
select pg_temp.sign_out();

update public.clients set tax_registered = false, tax_number = null where id = 'c8000000-0000-4000-8000-0000000000c8';
select pg_temp.sign_in('c8000000-0000-4000-8000-0000000008c1');
select results_eq($$select done, missing from public.money_setup_status()$$,
                  $$values (false, array['Set up your labour rate and taxes first.'])$$,
                  'not registered but charging 13%: taxes not set up');
update public.money_settings set tax_name = null, tax_rate_percent = 0;
select results_eq($$select done, missing from public.money_setup_status()$$, $$values (true, '{}'::text[])$$,
                  'not registered, 0%: done');
select throws_ok($$update public.money_settings set labour_rate_cents_per_h = 0$$, '23514', null, 'a labour rate of 0 is refused');
select throws_ok($$update public.money_settings set next_invoice_number = 0$$, '23514', null, 'a next number of 0 is refused');
select throws_ok($$delete from public.money_settings$$, '42501', 'Money settings can''t be removed. Change them instead.',
                 'settings can''t be deleted from the app');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- approving needs invoice numbers

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;
-- No add-on parts here. Manufacturing needs Inventory, so it goes off first, on or off in the seed.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory');
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Money setup job', 'done', current_date, 60
from public.jobs j where j.client_id = 'd1000000-0000-4000-8000-000000000000' order by j.number limit 1;
insert into t select 'job', id from public.jobs where description = 'Money setup job';

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office
insert into t select 'inv', public.money_draft_from_job((select id from t where name = 'job'));
update public.money_settings set payment_terms_days = null;
select throws_ok($$select public.money_approve((select id from t where name = 'inv'))$$, '23514', 'Set up your invoice numbers first.',
                 'no payment terms: approving is blocked with the message');
update public.money_settings set payment_terms_days = 30, next_invoice_number = null;
select throws_ok($$select public.money_approve((select id from t where name = 'inv'))$$, '23514', 'Set up your invoice numbers first.',
                 'no next invoice number: approving is blocked with the message');
select results_eq($$select done, missing from public.money_setup_status()$$,
                  $$values (false, array['Set up your invoice numbers first.'])$$, 'and setup says so');
select pg_temp.sign_out();

select * from finish();
rollback;
