-- A tech and money (Phase 4 fix batch, T9; SPEC "Rules to enforce": office only). Marcus Bell,
-- Grand River's tech, reads no payments and no invoices, and can't change a line, remove a line or
-- delete a draft: the functions refuse with "Only the office can see invoices.", and a direct
-- delete finds no row he may see, so nothing goes. Everything is rolled back.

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

insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001)
on conflict (client_id) do nothing;
-- No add-on parts here. Manufacturing needs Inventory, so it goes off first, on or off in the seed.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory');

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;

insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Money tech job', 'done', current_date, 60
from public.jobs j where j.client_id = 'd1000000-0000-4000-8000-000000000000' order by j.number limit 1;
insert into t (name, id) select 'job', id from public.jobs where description = 'Money tech job';

-- Priya (office) drafts and adds a line; a seeded paid invoice has a payment.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into t (name, id) select 'draft', public.money_draft_from_job((select id from t where name = 'job'));
insert into t (name, id) select 'line', public.money_add_line((select id from t where name = 'draft'),
                                                               'other', 'Shop supplies', 1, 1500, null);
select pg_temp.sign_out();

select ok((select count(*) from public.money_payments where client_id = 'd1000000-0000-4000-8000-000000000000') > 0,
          'Grand River has payments (seed)');

-- ---------------------------------------------------------------- Marcus, tech

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');

select is((select count(*) from public.money_payments), 0::bigint, 'a tech reads no payments');
select is((select count(*) from public.money_invoices), 0::bigint, 'a tech reads no invoices');
select is((select count(*) from public.money_invoice_v1), 0::bigint, 'a tech reads no invoices through the view');

select throws_ok($$select public.money_change_line((select id from t where name = 'line'), 'other', 'Shop supplies', 2, 1500, null)$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t change a line');
select throws_ok($$select public.money_remove_line((select id from t where name = 'line'))$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t remove a line');
select is_empty($$delete from public.money_invoices where id = (select id from t where name = 'draft') returning id$$,
                'a tech''s delete of a draft finds nothing to delete');

select pg_temp.sign_out();

select is((select count(*) from public.money_invoices where id = (select id from t where name = 'draft')), 1::bigint,
          'the draft is still there');
select is((select qty from public.money_invoice_lines where id = (select id from t where name = 'line')), 1::numeric,
          'the line is unchanged');

select * from finish();
rollback;
