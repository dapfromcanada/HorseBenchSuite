-- Exploratory pass 2026-12-12 (oversight/AUDIT_LOG.md "Exploratory pass 2026-12-12"):
--   E2: a labour line's text follows a changed quantity ("Labour, 1.75 h" changed to qty 2.75
--       reads "Labour, 2.75 h"), so the printed invoice never says two different things. Text the
--       office typed themselves is kept.
--   E14: a next invoice number that's already used is never stored. Since X2 (Derek 2026-12-18)
--       a number at or below the highest one used is refused, rather than moved forward.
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

insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001)
on conflict (client_id) do nothing;
-- No add-on parts here. Manufacturing needs Inventory, so it goes off first, on or off in the seed.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory');

create temp table t (name text primary key, id uuid, n integer);
grant all on t to authenticated;
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Money explore job ' || g, 'done', current_date, 105
from public.jobs j, generate_series(1, 2) g
where j.id = (select id from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1);
insert into t (name, id) select 'job1', id from public.jobs where description = 'Money explore job 1';
insert into t (name, id) select 'job2', id from public.jobs where description = 'Money explore job 2';

-- ---------------------------------------------------------------- E2: the text follows the quantity

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office
insert into t (name, id) select 'inv1', public.money_draft_from_job((select id from t where name = 'job1'));
insert into t (name, id) select 'labour', id from public.money_invoice_lines
  where invoice_id = (select id from t where name = 'inv1') and kind = 'labour';
select is((select description from public.money_invoice_lines where id = (select id from t where name = 'labour')),
          'Labour, 1.75 h', 'the draft''s labour line: 105 min = Labour, 1.75 h');

-- The screen sends the text it showed, with the new quantity.
select public.money_change_line((select id from t where name = 'labour'), 'labour', 'Labour, 1.75 h', 2.75, 11000, null);
select results_eq($$select description, qty, amount_cents from public.money_invoice_lines where id = (select id from t where name = 'labour')$$,
                  $$values ('Labour, 2.75 h'::text, 2.75::numeric, 30250)$$,
                  'qty changed to 2.75: the text says Labour, 2.75 h (2.75 x $110.00 = 30250)');

select public.money_change_line((select id from t where name = 'labour'), 'labour', 'Labour, 2.75 h', 3, 11000, null);
select is((select description from public.money_invoice_lines where id = (select id from t where name = 'labour')),
          'Labour, 3 h', 'qty 3: Labour, 3 h (no trailing zeros)');

-- Text the office typed is theirs: kept as typed, whatever the quantity.
select public.money_change_line((select id from t where name = 'labour'), 'labour', 'Labour, two techs', 4, 11000, null);
select is((select description from public.money_invoice_lines where id = (select id from t where name = 'labour')),
          'Labour, two techs', 'typed text is kept');
select public.money_change_line((select id from t where name = 'labour'), 'labour', 'Labour, two techs', 5, 11000, null);
select is((select description from public.money_invoice_lines where id = (select id from t where name = 'labour')),
          'Labour, two techs', 'typed text is kept when only the quantity changes');

-- A typed line that happens to read like hours, but isn't labour: kept.
insert into t (name, id) select 'other', public.money_add_line((select id from t where name = 'inv1'), 'other', 'Labour, 1 h', 1, 500, null);
select public.money_change_line((select id from t where name = 'other'), 'other', 'Labour, 1 h', 2, 500, null);
select is((select description from public.money_invoice_lines where id = (select id from t where name = 'other')),
          'Labour, 1 h', 'an "other" line''s text is never rewritten');

-- ---------------------------------------------------------------- E14: a used next number isn't stored

select public.money_remove_line((select id from t where name = 'other'));
insert into t (name, n) select 'used', public.money_approve((select id from t where name = 'inv1'));
-- X2 (Derek 2026-12-18) replaces E14's move-forward: a number at or below the highest one used is
-- refused, naming the highest.
select throws_ok($$update public.money_settings set next_invoice_number = (select n from t where name = 'used')$$,
                 '23514', format('Invoice numbers already go up to %s. Choose a number above %s.',
                                 (select n from t where name = 'used'), (select n from t where name = 'used')),
                 'next number set to the one just used: refused');
select throws_ok($$update public.money_settings set next_invoice_number = 100$$,
                 '23514', format('Invoice numbers already go up to %s. Choose a number above %s.',
                                 (select n from t where name = 'used'), (select n from t where name = 'used')),
                 'next number set far below the used ones (100): refused');
select is((select next_invoice_number from public.money_settings), (select n + 1 from t where name = 'used'),
          'the next number is unchanged');

update public.money_settings set next_invoice_number = 777777;
select is((select next_invoice_number from public.money_settings), 777777, 'a free next number is stored as typed');

update public.money_settings set next_invoice_number = (select n + 1 from t where name = 'used');
insert into t (name, id) select 'inv2', public.money_draft_from_job((select id from t where name = 'job2'));
select is(public.money_approve((select id from t where name = 'inv2')), (select n + 1 from t where name = 'used'),
          'and the next approval gets that number, as stored');
select pg_temp.sign_out();

select * from finish();
rollback;
