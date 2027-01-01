-- money's arithmetic (modules/money/SPEC.md "Tests", Arithmetic): the known-answer invoice to the
-- cent (labour 210 min x $110.00 = 38500, seal kit 6450, oil 4 x 925 = 3700; subtotal 48650;
-- HST 13% = 6324.5 -> 6325; total 54975 CAD), a half cent rounds up (a line and the tax), and
-- Other Shop's 5% GST. Totals are always worked out by the database.
--
-- Grand River has the inventory add-on on. Here it is turned off inside this test, so the draft
-- has the labour line only and the parts are typed (as money's own branch has no inventory yet);
-- the draft with parts from inventory is known-answer step 8 on the integration branch.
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

-- A done job, made as our side, in a business's own place and job type.
create function pg_temp.done_job(client uuid, minutes integer) returns uuid language plpgsql as $$
declare
  made uuid;
begin
  insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
  select client, j.customer_id, j.site_id, j.job_type_id, 'Money test job', 'done', current_date, minutes
  from public.jobs j where j.client_id = client order by j.number limit 1
  returning id into made;
  return made;
end $$;

-- Both shops' settings, from clients.json (the seed has them once shell loads it; the numbers here
-- only matter if it doesn't).
insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001),
       ('d2000000-0000-4000-8000-000000000000',  9500, 'CAD', 'GST',  5, 30, 2001)
on conflict (client_id) do nothing;
select is((select array[labour_rate_cents_per_h::numeric, tax_rate_percent] from public.money_settings
           where client_id = 'd1000000-0000-4000-8000-000000000000'), array[11000, 13]::numeric[],
          'Grand River: $110.00 an hour, 13% HST');

-- No add-on parts here. Manufacturing needs Inventory, so it goes off first, on or off in the seed.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory');
create temp table t (name text primary key, id uuid, n integer);
grant all on t to authenticated;
insert into t (name, id) values ('ka_job', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 210)),
                                ('half_job', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 100)),
                                ('os_job', pg_temp.done_job('d2000000-0000-4000-8000-000000000000', 90));
insert into t (name, n) select 'gr_next', next_invoice_number from public.money_settings
  where client_id = 'd1000000-0000-4000-8000-000000000000';

-- ---------------------------------------------------------------- the known answer (Priya, office)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into t (name, id) select 'ka', public.money_draft_from_job((select id from t where name = 'ka_job'));

select results_eq(
  $$select kind, description, qty, unit_price_cents, amount_cents from public.money_invoice_lines
    where invoice_id = (select id from t where name = 'ka') order by position$$,
  $$values ('labour'::text, 'Labour, 3.5 h'::text, 3.5::numeric, 11000, 38500)$$,
  'the draft has the labour line: Labour, 3.5 h at $110.00 = 38500');
select results_eq(
  $$select status, number, tax_name, tax_rate_percent, subtotal_cents, tax_cents, total_cents, currency
    from public.money_invoices where id = (select id from t where name = 'ka')$$,
  $$values ('draft'::text, null::integer, 'HST'::text, 13.00::numeric(5,2), 38500, 5005, 43505, 'CAD'::text)$$,
  'draft totals so far: 38500 + 13% (5005) = 43505, no number yet');

select lives_ok($$select public.money_add_line((select id from t where name = 'ka'), 'part',
                  'Seal kit, hydraulic pump SK-220', 1, 6450, 'SK-220')$$, 'seal kit typed: 1 x 6450');
select lives_ok($$select public.money_add_line((select id from t where name = 'ka'), 'part',
                  'Hydraulic oil ISO 46', 4, 925, 'HYD-OIL-46')$$, 'oil typed: 4 L x 925');

select results_eq(
  $$select amount_cents from public.money_invoice_lines where invoice_id = (select id from t where name = 'ka') order by position$$,
  $$values (38500), (6450), (3700)$$, 'lines: 38500, 6450, 3700');
select results_eq(
  $$select subtotal_cents, tax_cents, total_cents, currency from public.money_invoice_v1 where id = (select id from t where name = 'ka')$$,
  $$values (48650, 6325, 54975, 'CAD'::text)$$,
  'known answer: subtotal 48650, HST 6324.5 rounded half up = 6325, total 54975 cents CAD');

select is(public.money_approve((select id from t where name = 'ka')), (select n from t where name = 'gr_next'),
          'approved by the office: it gets Grand River''s next number');
select results_eq(
  $$select status, total_cents, balance_cents, paid, overdue from public.money_invoice_v1 where id = (select id from t where name = 'ka')$$,
  $$values ('approved'::text, 54975, 54975, false, false)$$, 'approved: 54975 owing, not paid, not overdue');
select results_eq(
  $$select job_id, status, total_cents, balance_cents from public.money_job_invoice_v1 where job_id = (select id from t where name = 'ka_job')$$,
  $$select (select id from t where name = 'ka_job'), 'approved'::text, 54975, 54975$$,
  'money_job_invoice_v1: the job shows its invoice');

select lives_ok($$select public.money_record_payment((select id from t where name = 'ka'), 50000, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cheque', null)$$,
                'a payment of 50000');
select results_eq($$select paid_cents, balance_cents, paid from public.money_invoice_v1 where id = (select id from t where name = 'ka')$$,
                  $$values (50000, 4975, false)$$, 'balance 4975, not paid yet');
select lives_ok($$select public.money_record_payment((select id from t where name = 'ka'), 4975, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'e-transfer', 'rest')$$,
                'the rest, 4975');
select results_eq($$select balance_cents, paid from public.money_invoice_v1 where id = (select id from t where name = 'ka')$$,
                  $$values (0, true)$$, 'paid in full: balance 0, paid');

-- ---------------------------------------------------------------- rounding, line by line

-- 100 minutes at $110.00 = 18333.33 -> 18333 (a third of a cent goes down).
insert into t (name, id) select 'half', public.money_draft_from_job((select id from t where name = 'half_job'));
select results_eq(
  $$select description, amount_cents from public.money_invoice_lines where invoice_id = (select id from t where name = 'half')$$,
  $$values ('Labour, 1.67 h'::text, 18333)$$, '100 min x $110.00 / 60 = 18333.33 -> 18333');
insert into t (name, id) select 'rag', public.money_add_line((select id from t where name = 'half'), 'other', 'Shop rag', 0.5, 1, null);
select is((select amount_cents from public.money_invoice_lines where id = (select id from t where name = 'rag')), 1,
          'half a cent rounds up: 0.5 x 1 cent = 1');
select lives_ok($$select public.money_add_line((select id from t where name = 'half'), 'other', 'Shims', 1.5, 3, null)$$, 'a line of 1.5 x 3');
select is((select amount_cents from public.money_invoice_lines where invoice_id = (select id from t where name = 'half') and description = 'Shims'), 5,
          '1.5 x 3 = 4.5 -> 5');
select results_eq($$select subtotal_cents, tax_cents, total_cents from public.money_invoices where id = (select id from t where name = 'half')$$,
                  $$values (18339, 2384, 20723)$$, '18339 + 13% (2384.07 -> 2384) = 20723');

select lives_ok($$select public.money_change_line((select id from t where name = 'rag'), 'other', 'Shop rags', 2, 1, null)$$,
                'a line changed: 2 x 1');
select results_eq($$select subtotal_cents, tax_cents, total_cents from public.money_invoices where id = (select id from t where name = 'half')$$,
                  $$values (18340, 2384, 20724)$$, 'totals worked out again: 18340 + 2384 (2384.2) = 20724');
select lives_ok($$select public.money_remove_line((select id from t where name = 'rag'))$$, 'a line removed');
select results_eq($$select subtotal_cents, tax_cents, total_cents from public.money_invoices where id = (select id from t where name = 'half')$$,
                  $$values (18338, 2384, 20722)$$, 'totals worked out again: 18338 + 2384 (2383.94 -> 2384) = 20722');
select pg_temp.sign_out();

-- Totals are never typed, even by our side: a typed total is replaced by the lines' sum.
update public.money_invoices set subtotal_cents = 1, tax_cents = 1, total_cents = 2 where id = (select id from t where name = 'half');
select results_eq($$select subtotal_cents, tax_cents, total_cents from public.money_invoices where id = (select id from t where name = 'half')$$,
                  $$values (18338, 2384, 20722)$$, 'a typed total (our side) is worked out again from the lines');

-- ---------------------------------------------------------------- Other Shop: 5% GST (Olive, owner)

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
insert into t (name, id) select 'os', public.money_draft_from_job((select id from t where name = 'os_job'));
select results_eq(
  $$select description, amount_cents from public.money_invoice_lines where invoice_id = (select id from t where name = 'os')$$,
  $$values ('Labour, 1.5 h'::text, 14250)$$, 'Other Shop: 90 min at $95.00 = 14250');
select results_eq($$select tax_name, tax_rate_percent, subtotal_cents, tax_cents, total_cents, currency
                    from public.money_invoice_v1 where id = (select id from t where name = 'os')$$,
                  $$values ('GST'::text, 5.00::numeric(5,2), 14250, 713, 14963, 'CAD'::text)$$,
                  'GST 5% of 14250 = 712.5 -> 713; total 14963');
select pg_temp.sign_out();

select * from finish();
rollback;
