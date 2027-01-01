-- Phase 4 click-through fixes (oversight/AUDIT_LOG.md X1 to X3; Derek 2026-12-18, DECISIONS.md):
--   X1: an invoice with a payment on it can't be voided ("This invoice has a payment on it, so it
--       can't be voided."), by the app or our side. Before: Invoice 2325 (paid) voided, and job
--       1333 offered Make invoice again.
--   X2: the office can't set the next invoice number at or below the highest one used ("Invoice
--       numbers already go up to N. Choose a number above N."). Before: 100 was stored after 2326.
--       Our side (the seed) is not checked.
--   X3: a payment can't be dated after the shop's today ("The payment date can't be in the
--       future."), by the app or our side. Before: 2026-12-30 was saved.
-- Everything is rolled back.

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

create temp table t (name text primary key, id uuid, n integer, d date);
grant all on t to authenticated;
insert into t (name, d) values ('today', public.foundation_client_today('d1000000-0000-4000-8000-000000000000'));
-- The seed: Invoice 2325 is Grand River's last, approved and paid in full.
insert into t (name, id, n) select 'paid', id, number from public.money_invoices
  where client_id = 'd1000000-0000-4000-8000-000000000000' and number = 2325;
insert into t (name, n) select 'top', max(number) from public.money_invoices
  where client_id = 'd1000000-0000-4000-8000-000000000000';

select is((select n from t where name = 'top'), 2325, 'seed: Grand River''s invoice numbers go up to 2325');
select ok((select paid from public.money_invoice_v1 where id = (select id from t where name = 'paid')),
          'seed: Invoice 2325 is paid');

-- ---------------------------------------------------------------- X1: no void with a payment

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office
select throws_ok($$select public.money_void((select id from t where name = 'paid'), 'Wrong customer')$$,
                 '23514', 'This invoice has a payment on it, so it can''t be voided.', 'X1: a paid invoice can''t be voided');
select is((select status from public.money_invoices where id = (select id from t where name = 'paid')), 'approved',
          'X1: it stays approved');
select is((select count(*)::int from public.money_job_invoice_v1
           where job_id = (select job_id from public.money_invoices where id = (select id from t where name = 'paid'))), 1,
          'X1: its job still shows the invoice (no Make invoice again)');
select pg_temp.sign_out();

select throws_ok($$update public.money_invoices set status = 'void', void_reason = 'x', voided_at = now()
                   where id = (select id from t where name = 'paid')$$,
                 '23514', 'This invoice has a payment on it, so it can''t be voided.', 'X1: not even our side');

-- ---------------------------------------------------------------- X2: no next number at or below the highest

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$update public.money_settings set next_invoice_number = 100
                   where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                 '23514', 'Invoice numbers already go up to 2325. Choose a number above 2325.', 'X2: 100 is refused');
select throws_ok($$update public.money_settings set next_invoice_number = 2325
                   where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                 '23514', 'Invoice numbers already go up to 2325. Choose a number above 2325.', 'X2: the highest used is refused');
select lives_ok($$update public.money_settings set next_invoice_number = 2400
                  where client_id = 'd1000000-0000-4000-8000-000000000000'$$, 'X2: a number above the highest is stored');
select lives_ok($$update public.money_settings set payment_terms_days = 20
                  where client_id = 'd1000000-0000-4000-8000-000000000000'$$, 'X2: other settings still save');
select is((select next_invoice_number from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'), 2400,
          'X2: the next number is as stored');
select pg_temp.sign_out();

-- Our side (the seed) isn't checked.
select lives_ok($$update public.money_settings set next_invoice_number = 2326
                  where client_id = 'd1000000-0000-4000-8000-000000000000'$$, 'X2: our side sets any number');

-- ---------------------------------------------------------------- X3: no payment dated in the future

insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Money phase 4 job', 'done', (select d from t where name = 'today'), 60
from public.jobs j where j.client_id = 'd1000000-0000-4000-8000-000000000000' order by j.number limit 1;
-- No add-on parts here. Manufacturing needs Inventory, so it goes off first, on or off in the seed.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into t (name, id) select 'inv', public.money_draft_from_job((select id from public.jobs where description = 'Money phase 4 job'));
select public.money_approve((select id from t where name = 'inv'));
select throws_ok($$select public.money_record_payment((select id from t where name = 'inv'), 100,
                                                      (select d + 1 from t where name = 'today'), 'cash', null)$$,
                 '23514', 'The payment date can''t be in the future.', 'X3: a payment dated tomorrow is refused');
select throws_ok($$select public.money_record_payment((select id from t where name = 'inv'), 100, date '2099-12-30', 'cash', null)$$,
                 '23514', 'The payment date can''t be in the future.', 'X3: a payment years ahead is refused');
select lives_ok($$select public.money_record_payment((select id from t where name = 'inv'), 100,
                                                     (select d from t where name = 'today'), 'cash', null)$$,
                'X3: a payment dated the shop''s today is kept');
select lives_ok($$select public.money_record_payment((select id from t where name = 'inv'), 100,
                                                     (select d - 3 from t where name = 'today'), 'cash', null)$$,
                'X3: a payment dated in the past is kept');
select pg_temp.sign_out();

select throws_ok($$insert into public.money_payments (client_id, invoice_id, amount_cents, paid_on, method)
                   values ('d1000000-0000-4000-8000-000000000000', (select id from t where name = 'inv'), 100,
                           (select d + 1 from t where name = 'today'), 'cash')$$,
                 '23514', 'The payment date can''t be in the future.', 'X3: not even our side');
select is((select count(*)::int from public.money_payments where invoice_id = (select id from t where name = 'inv')), 2,
          'X3: only the two dated today or before were kept');

select * from finish();
rollback;
