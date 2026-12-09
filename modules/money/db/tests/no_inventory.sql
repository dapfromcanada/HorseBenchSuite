-- money without the inventory add-on (modules/money/SPEC.md "Tests", Without inventory): Other
-- Shop (inventory off in the seed) drafts from a done job and gets the labour line only; typed
-- part lines work, and the invoice is approved. Everything is rolled back.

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
values ('d2000000-0000-4000-8000-000000000000', 9500, 'CAD', 'GST', 5, 30, 2001)
on conflict (client_id) do nothing;

create temp table t (name text primary key, id uuid, n integer);
grant all on t to authenticated;
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Money no-inventory job', 'done', current_date, 150
from public.jobs j where j.client_id = 'd2000000-0000-4000-8000-000000000000' order by j.number limit 1;
insert into t (name, id) select 'job', id from public.jobs where description = 'Money no-inventory job';

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, owner of Other Shop
select ok(not public.foundation_module_is_on('inventory'), 'Other Shop has the inventory add-on off');

insert into t (name, id) select 'inv', public.money_draft_from_job((select id from t where name = 'job'));
select results_eq(
  $$select kind, description, amount_cents from public.money_invoice_lines where invoice_id = (select id from t where name = 'inv')$$,
  $$values ('labour'::text, 'Labour, 2.5 h'::text, 23750)$$,
  'the draft has the labour line only: 150 min at $95.00 = 23750');

select lives_ok($$select public.money_add_line((select id from t where name = 'inv'), 'part', 'V-belt B42', 2, 1895, 'VB-B42')$$,
                'a typed part line: 2 x 1895');
select lives_ok($$select public.money_add_line((select id from t where name = 'inv'), 'other', 'Shop supplies', 1, 500, null)$$,
                'a typed other line: 500');
select results_eq(
  $$select kind, part_number, amount_cents from public.money_invoice_lines where invoice_id = (select id from t where name = 'inv') order by position$$,
  $$values ('labour'::text, null::text, 23750), ('part', 'VB-B42', 3790), ('other', null, 500)$$,
  'lines in order: labour, the typed part (with its number), the other line');
-- 23750 + 3790 + 500 = 28040; GST 5% = 1402; total 29442.
select results_eq($$select subtotal_cents, tax_cents, total_cents from public.money_invoice_v1 where id = (select id from t where name = 'inv')$$,
                  $$values (28040, 1402, 29442)$$, 'totals: 28040 + GST 1402 = 29442');
select ok(public.money_approve((select id from t where name = 'inv')) > 0, 'Olive approves it');
select is((select status from public.money_invoice_v1 where id = (select id from t where name = 'inv')), 'approved', 'approved');
select pg_temp.sign_out();

select * from finish();
rollback;
