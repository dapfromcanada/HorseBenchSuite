-- Money's billing permission (Phase 5 slice 5.1; SPEC "Phase 5, slice 5.1: roles and switches").
-- Every money table and function asks foundation_caller_can('billing') instead of "is office?",
-- both ways:
--   * Marcus Bell (Grand River's tech) with billing switched on reads invoices and payments, makes
--     a draft from a done job, adds, changes and removes lines, approves, voids, records a payment
--     and deletes a draft. Money settings stay with the office: he still can't read or change them.
--   * Priya (office) with billing switched off is refused at the database with "You can't work on
--     invoices. Ask an admin to turn it on for you." She reads no invoices or payments, and her
--     direct delete of a draft finds nothing. She still changes money settings (office check).
-- A tech with nothing switched keeps "Only the office can see invoices." (tech.sql, unchanged).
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

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;

-- Four done jobs with no invoice (our side).
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Money billing job ' || n, 'done',
       public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 60
from (select * from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1) j,
     generate_series(1, 4) n;
insert into t (name, id) select 'job' || right(description, 1), id from public.jobs where description like 'Money billing job %';

-- Priya (office, billing on by default) makes a draft for the "switched off" checks.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into t (name, id) select 'pdraft', public.money_draft_from_job((select id from t where name = 'job4'));
insert into t (name, id) select 'pline', public.money_add_line((select id from t where name = 'pdraft'),
                                                                'other', 'Shop supplies', 1, 1500, null);
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Marcus, tech, billing switched on

insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'billing', true);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');

select ok(public.foundation_caller_can('billing'), 'on: foundation says Marcus can bill');
select ok((select count(*) from public.money_invoices) > 0, 'on: a tech reads invoices');
select ok((select count(*) from public.money_invoice_v1) > 0, 'on: a tech reads invoices through the view');
select ok((select count(*) from public.money_payments) > 0, 'on: a tech reads payments');

select lives_ok($$insert into t (name, id) select 'draft', public.money_draft_from_job((select id from t where name = 'job1'))$$,
                'on: a tech makes a draft from a done job');
select lives_ok($$insert into t (name, id) select 'line', public.money_add_line((select id from t where name = 'draft'),
                                                                                'other', 'Shop supplies', 1, 1500, null)$$,
                'on: a tech adds a line');
select lives_ok($$select public.money_change_line((select id from t where name = 'line'), 'other', 'Shop supplies', 2, 1500, null)$$,
                'on: a tech changes a line');
select lives_ok($$select public.money_remove_line((select id from t where name = 'line'))$$,
                'on: a tech removes a line');
select lives_ok($$select public.money_approve((select id from t where name = 'draft'))$$,
                'on: a tech approves');
select lives_ok($$select public.money_void((select id from t where name = 'draft'), 'Wrong customer')$$,
                'on: a tech voids an invoice with no payment');

select lives_ok($$insert into t (name, id) select 'owing', public.money_draft_from_job((select id from t where name = 'job2'))$$,
                'on: a second draft');
select lives_ok($$select public.money_approve((select id from t where name = 'owing'))$$, 'on: approved');
select lives_ok($$select public.money_record_payment((select id from t where name = 'owing'), 1000,
                  public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                'on: a tech records a payment');

select lives_ok($$insert into t (name, id) select 'gone', public.money_draft_from_job((select id from t where name = 'job3'))$$,
                'on: a third draft');
select isnt_empty($$delete from public.money_invoices where id = (select id from t where name = 'gone') returning id$$,
                  'on: a tech deletes a draft');

-- Money settings stay with the office.
select is((select count(*) from public.money_settings), 0::bigint, 'on: a tech still reads no money settings');
select is_empty($$update public.money_settings set payment_terms_days = 15 returning client_id$$,
                'on: a tech still can''t change money settings');

select pg_temp.sign_out();

select is((select status from public.money_invoices where id = (select id from t where name = 'draft')), 'void',
          'on: the tech''s void was kept');
select is((select count(*)::int from public.money_payments where invoice_id = (select id from t where name = 'owing')), 1,
          'on: the tech''s payment was kept');
select is((select count(*)::int from public.money_invoices where id = (select id from t where name = 'gone')), 0,
          'on: the tech''s delete was kept');
select is((select payment_terms_days from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'), 30,
          'on: money settings unchanged');

-- ---------------------------------------------------------------- Priya, office, billing switched off

insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'billing', false);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');

select ok(not public.foundation_caller_can('billing'), 'off: foundation says Priya can''t bill');
select is((select count(*) from public.money_invoices), 0::bigint, 'off: office reads no invoices');
select is((select count(*) from public.money_invoice_v1), 0::bigint, 'off: office reads no invoices through the view');
select is((select count(*) from public.money_payments), 0::bigint, 'off: office reads no payments');

select throws_ok($$select public.money_draft_from_job((select id from t where name = 'job3'))$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'off: office can''t make a draft');
select throws_ok($$select public.money_add_line((select id from t where name = 'pdraft'), 'other', 'Rags', 1, 500, null)$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'off: office can''t add a line');
select throws_ok($$select public.money_change_line((select id from t where name = 'pline'), 'other', 'Shop supplies', 2, 1500, null)$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'off: office can''t change a line');
select throws_ok($$select public.money_remove_line((select id from t where name = 'pline'))$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'off: office can''t remove a line');
select throws_ok($$select public.money_approve((select id from t where name = 'pdraft'))$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'off: office can''t approve');
select throws_ok($$select public.money_void((select id from t where name = 'owing'), 'Wrong customer')$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'off: office can''t void');
select throws_ok($$select public.money_record_payment((select id from t where name = 'owing'), 100,
                   public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'off: office can''t record a payment');
select is_empty($$delete from public.money_invoices where id = (select id from t where name = 'pdraft') returning id$$,
                'off: office''s delete of a draft finds nothing to delete');

-- Money settings stay with the office.
select lives_ok($$update public.money_settings set payment_terms_days = 15
                  where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                'off: office still changes money settings');

select pg_temp.sign_out();

select is((select count(*)::int from public.money_invoices where id = (select id from t where name = 'pdraft')), 1,
          'off: the draft is still there');
select is((select status from public.money_invoices where id = (select id from t where name = 'owing')), 'approved',
          'off: the invoice is not void');
select is((select qty from public.money_invoice_lines where id = (select id from t where name = 'pline')), 1::numeric,
          'off: the line is unchanged');
select is((select payment_terms_days from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'), 15,
          'off: the settings change was kept');

-- Back to the default: Priya can bill again.
delete from public.person_permissions
where client_id = 'd1000000-0000-4000-8000-000000000000' and user_id = 'd1000000-0000-4000-8000-000000000002';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select public.money_add_line((select id from t where name = 'pdraft'), 'other', 'Rags', 1, 500, null)$$,
                'default: office adds a line again');
select pg_temp.sign_out();

select * from finish();
rollback;
