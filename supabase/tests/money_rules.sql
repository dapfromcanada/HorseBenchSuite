-- money's rules (modules/money/SPEC.md "Rules to enforce"): each refuses with its message;
-- approval numbers are next in order and never repeat; a void number is never reused.
-- "No guessing" (no settings) is in setup.sql. Two approvals at the very same moment can't be run
-- from one test session: money_approve locks the business's settings row first (the second waits,
-- then reads the moved number) and unique (client_id, number) refuses a repeat; the repeat refusal
-- is tested below. Everything is rolled back.
--
-- People: Dana Whitfield (owner) and Priya Raman (office) of Grand River; Marcus Bell (tech);
-- Olive Other (owner of Other Shop). Grand River's inventory add-on is turned off here (labour
-- lines only; parts from inventory are tested on the integration branch).

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_in_claims(claims jsonb) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', claims::text, true);
  execute format('set local role %I', claims ->> 'role');
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function pg_temp.done_job(client uuid, minutes integer) returns uuid language plpgsql as $$
declare
  made uuid;
begin
  insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
  select client, j.customer_id, j.site_id, j.job_type_id, 'Money rules job', 'done', current_date, minutes
  from public.jobs j where j.client_id = client order by j.number limit 1
  returning id into made;
  return made;
end $$;

insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001),
       ('d2000000-0000-4000-8000-000000000000',  9500, 'CAD', 'GST',  5, 30, 2001)
on conflict (client_id) do nothing;
-- No add-on parts here. Manufacturing needs Inventory, so it goes off first, on or off in the seed.
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory');

create temp table t (name text primary key, id uuid, n integer);
grant all on t to authenticated, service_role;
insert into t (name, id) values
  ('j1', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 60)),
  ('j2', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 120)),
  ('j3', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 30)),
  ('j4', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 45)),
  ('os_job', pg_temp.done_job('d2000000-0000-4000-8000-000000000000', 60));
insert into t (name, id, n)
  select 'open_job', j.id, j.number from public.jobs j
  where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.status = 'open' order by j.number limit 1;
update t set n = j.number from public.jobs j where j.id = t.id and t.name in ('j1', 'j2', 'j3', 'j4');
insert into t (name, n) select 'next', next_invoice_number from public.money_settings
  where client_id = 'd1000000-0000-4000-8000-000000000000';

-- ---------------------------------------------------------------- Only finished work

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'open_job'))$$, '23514',
                 format('Job %s isn''t done yet.', (select n from t where name = 'open_job')),
                 'drafting from a job that isn''t done is refused');

-- ---------------------------------------------------------------- One invoice per job

insert into t (name, id) select 'i1', public.money_draft_from_job((select id from t where name = 'j1'));
select is((select status from public.money_invoices where id = (select id from t where name = 'i1')), 'draft',
          'the office drafts from a done job');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'j1'))$$, '23505',
                 format('Job %s already has a draft invoice.', (select n from t where name = 'j1')),
                 'a second draft for the same job is refused');

-- ---------------------------------------------------------------- Real lines

select throws_ok($$select public.money_add_line((select id from t where name = 'i1'), 'part', 'Bolt', 0, 100, null)$$,
                 '23514', 'Enter more than 0.', 'qty 0 is refused');
select throws_ok($$select public.money_add_line((select id from t where name = 'i1'), 'part', 'Bolt', -1, 100, null)$$,
                 '23514', 'Enter more than 0.', 'qty below 0 is refused');
select throws_ok($$select public.money_add_line((select id from t where name = 'i1'), 'part', 'Bolt', 1, -1, null)$$,
                 '23514', 'A price can''t be below 0.', 'a negative price is refused');
select throws_ok($$select public.money_add_line((select id from t where name = 'i1'), 'other', '   ', 1, 100, null)$$,
                 '23514', 'Say what this line is for.', 'an empty description is refused');
insert into t (name, id) select 'bolt', public.money_add_line((select id from t where name = 'i1'), 'part', ' Bolt ', 2, 150, ' B-10 ');
select results_eq($$select description, part_number, amount_cents from public.money_invoice_lines where id = (select id from t where name = 'bolt')$$,
                  $$values ('Bolt'::text, 'B-10'::text, 300)$$, 'a real line is saved, trimmed: 2 x 150 = 300');
select throws_ok($$select public.money_change_line((select id from t where name = 'bolt'), 'part', 'Bolt', 0, 150, null)$$,
                 '23514', 'Enter more than 0.', 'changing a line to qty 0 is refused');

-- ---------------------------------------------------------------- Office only

select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');   -- Marcus, tech
select is((select count(*)::int from public.money_invoices), 0, 'a tech sees no invoices');
select is((select count(*)::int from public.money_invoice_lines), 0, 'a tech sees no invoice lines');
select is((select count(*)::int from public.money_settings), 0, 'a tech sees no money settings');
select is((select count(*)::int from public.money_invoice_v1), 0, 'a tech sees nothing in money_invoice_v1');
select is((select count(*)::int from public.money_job_invoice_v1), 0, 'a tech sees nothing in money_job_invoice_v1');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'j2'))$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t draft');
select throws_ok($$select public.money_add_line((select id from t where name = 'i1'), 'part', 'Bolt', 1, 100, null)$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t add a line');
select throws_ok($$select public.money_approve((select id from t where name = 'i1'))$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t approve');
select throws_ok($$select public.money_record_payment((select id from t where name = 'i1'), 100, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t record a payment');
select throws_ok($$select public.money_void((select id from t where name = 'i1'), 'x')$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t void');
select throws_ok($$insert into public.money_settings (labour_rate_cents_per_h, currency) values (1, 'CAD')$$,
                 '42501', 'Only the office can see invoices.', 'a tech can''t save money settings');
update public.money_settings set labour_rate_cents_per_h = 1;
select pg_temp.sign_out();
select is((select labour_rate_cents_per_h from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'), 11000,
          'a tech''s settings change touched nothing');

-- ---------------------------------------------------------------- Own business only (Olive, Other Shop)

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*)::int from public.money_invoices where client_id = 'd1000000-0000-4000-8000-000000000000'), 0,
          'Other Shop sees none of Grand River''s invoices');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'j2'))$$,
                 '42501', 'That job isn''t in this business.', 'another business''s job can''t be drafted');
select throws_ok($$select public.money_add_line((select id from t where name = 'i1'), 'part', 'Bolt', 1, 100, null)$$,
                 '42501', 'That invoice isn''t in this business.', 'another business''s invoice: no line added');
select throws_ok($$select public.money_change_line((select id from t where name = 'bolt'), 'part', 'Bolt', 1, 1, null)$$,
                 '42501', 'That invoice isn''t in this business.', 'another business''s line can''t be changed');
select throws_ok($$select public.money_remove_line((select id from t where name = 'bolt'))$$,
                 '42501', 'That invoice isn''t in this business.', 'another business''s line can''t be removed');
select throws_ok($$select public.money_approve((select id from t where name = 'i1'))$$,
                 '42501', 'That invoice isn''t in this business.', 'another business''s invoice can''t be approved');
select throws_ok($$select public.money_void((select id from t where name = 'i1'), 'x')$$,
                 '42501', 'That invoice isn''t in this business.', 'another business''s invoice can''t be voided');
select throws_ok($$select public.money_record_payment((select id from t where name = 'i1'), 100, current_date, 'cash', null)$$,
                 '42501', 'That invoice isn''t in this business.', 'no payment on another business''s invoice');
delete from public.money_invoices where id = (select id from t where name = 'i1');
select pg_temp.sign_out();
select ok(exists (select 1 from public.money_invoices where id = (select id from t where name = 'i1')),
          'Olive''s delete of Grand River''s draft touched nothing');

-- An Other Shop invoice can't name Grand River's customer (our side, too).
select throws_ok($$insert into public.money_invoices (client_id, customer_id)
                   select 'd2000000-0000-4000-8000-000000000000', customer_id from public.jobs where id = (select id from t where name = 'j1')$$,
                 '42501', 'That invoice isn''t in this business.', 'an invoice for another business''s customer is refused');

-- ---------------------------------------------------------------- A person approves

select throws_ok($$select public.money_approve((select id from t where name = 'i1'))$$,
                 '42501', 'A person has to approve this invoice.', 'our side''s scripts (postgres, no token) can''t approve');
select pg_temp.sign_in_claims('{"role": "service_role"}');
select throws_ok($$select public.money_approve((select id from t where name = 'i1'))$$,
                 '42501', 'A person has to approve this invoice.', 'the service key can''t approve');
select pg_temp.sign_out();
select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "hbs_agent": true}');
select throws_ok($$select public.money_approve((select id from t where name = 'i1'))$$,
                 '42501', 'A person has to approve this invoice.', 'an agent''s token (hbs_agent) can''t approve');
select pg_temp.sign_out();
select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "app_metadata": {"hbs_agent": true}}');
select throws_ok($$select public.money_approve((select id from t where name = 'i1'))$$,
                 '42501', 'A person has to approve this invoice.', 'an agent''s token (app_metadata.hbs_agent) can''t approve');
select is((select status from public.money_invoices where id = (select id from t where name = 'i1')), 'draft',
          'still a draft after every refused approval');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Numbers: next in order, never repeated

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya
select is(public.money_approve((select id from t where name = 'i1')), (select n from t where name = 'next'),
          'the office approves: the next number');
select results_eq($$select approved_by, issued_on, due_on - issued_on from public.money_invoices where id = (select id from t where name = 'i1')$$,
                  $$values ('d1000000-0000-4000-8000-000000000002'::uuid, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 30)$$,
                  'approved by Priya, issued on the shop''s today, due 30 days later');
select is((select next_invoice_number from public.money_settings), (select n + 1 from t where name = 'next'),
          'the next invoice number moved on by one');
select ok(exists (select 1 from public.audit_log where table_name = 'money_invoices' and row_id = (select id::text from t where name = 'i1')
                  and action = 'update' and actor_user_id = 'd1000000-0000-4000-8000-000000000002'),
          'the approval is in the audit log, by Priya');

insert into t (name, id) select 'i2', public.money_draft_from_job((select id from t where name = 'j2'));
select is(public.money_approve((select id from t where name = 'i2')), (select n + 1 from t where name = 'next'),
          'a second approval: the number after');

-- ---------------------------------------------------------------- Approved means locked

select throws_ok($$select public.money_approve((select id from t where name = 'i1'))$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'approving twice is refused');
select throws_ok($$select public.money_add_line((select id from t where name = 'i1'), 'part', 'Bolt', 1, 100, null)$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'no line added to an approved invoice');
select throws_ok($$select public.money_change_line((select id from t where name = 'bolt'), 'part', 'Bolt', 9, 100, null)$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'no line changed on an approved invoice');
select throws_ok($$select public.money_remove_line((select id from t where name = 'bolt'))$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'no line removed from an approved invoice');
select throws_ok($$delete from public.money_invoices where id = (select id from t where name = 'i1')$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'an approved invoice can''t be deleted');
select throws_ok($$update public.money_invoices set total_cents = 1 where id = (select id from t where name = 'i1')$$,
                 '42501', 'Invoices are changed only through the invoice page.', 'the office can''t change an invoice directly');
select throws_ok($$insert into public.money_invoice_lines (invoice_id, kind, description, qty, unit_price_cents)
                   values ((select id from t where name = 'i1'), 'other', 'x', 1, 1)$$,
                 '42501', 'Invoices are changed only through the invoice page.', 'the office can''t add a line directly');
select throws_ok($$insert into public.money_payments (invoice_id, amount_cents, paid_on, method)
                   values ((select id from t where name = 'i1'), 1, current_date, 'cash')$$,
                 '42501', 'Invoices are changed only through the invoice page.', 'the office can''t add a payment directly');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'j1'))$$, '23505',
                 format('Job %s already has invoice %s.', (select n from t where name = 'j1'), (select n from t where name = 'next')),
                 'a job with an approved invoice can''t get another');
select pg_temp.sign_out();
select throws_ok($$update public.money_invoices set number = number + 100 where id = (select id from t where name = 'i1')$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'not even our side changes an approved invoice');
select throws_ok($$delete from public.money_invoice_lines where id = (select id from t where name = 'bolt')$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'not even our side removes its lines');
select throws_ok($$update public.money_invoices set number = (select n from t where name = 'next')
                   where id = (select id from t where name = 'i2')$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'a number can''t be moved onto another');

-- ---------------------------------------------------------------- Something to bill

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into t (name, id) select 'i3', public.money_draft_from_job((select id from t where name = 'j3'));
select public.money_remove_line(id) from public.money_invoice_lines where invoice_id = (select id from t where name = 'i3');
select throws_ok($$select public.money_approve((select id from t where name = 'i3'))$$,
                 '23514', 'This invoice has nothing to bill.', 'a draft with no lines can''t be approved');
select lives_ok($$select public.money_add_line((select id from t where name = 'i3'), 'other', 'No charge', 1, 0, null)$$,
                'a free line (price 0) is allowed');
select throws_ok($$select public.money_approve((select id from t where name = 'i3'))$$,
                 '23514', 'This invoice has nothing to bill.', 'a draft with a total of 0 can''t be approved');

-- A draft can be deleted (the office), its lines with it.
select lives_ok($$delete from public.money_invoices where id = (select id from t where name = 'i3')$$, 'the office deletes a draft');
select is((select count(*)::int from public.money_invoice_lines where invoice_id = (select id from t where name = 'i3')), 0,
          'its lines went with it');

-- ---------------------------------------------------------------- A reason to void

insert into t (name, id) select 'i4', public.money_draft_from_job((select id from t where name = 'j4'));
select throws_ok($$select public.money_void((select id from t where name = 'i4'), 'wrong job')$$,
                 '23514', 'Drafts can be deleted instead.', 'a draft can''t be voided');
select throws_ok($$select public.money_void((select id from t where name = 'i2'), '  ')$$,
                 '23514', 'Say why you''re voiding it.', 'a void needs a reason');
select throws_ok($$select public.money_void((select id from t where name = 'i2'), null)$$,
                 '23514', 'Say why you''re voiding it.', 'a void needs a reason (none sent)');

-- ---------------------------------------------------------------- Pay only what's owed

select throws_ok($$select public.money_record_payment((select id from t where name = 'i4'), 100, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '23514', 'Approve the invoice before recording a payment.', 'no payment on a draft');
select throws_ok($$select public.money_record_payment((select id from t where name = 'i2'), 0, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '23514', 'Enter more than 0.', 'a payment of 0 is refused');
select throws_ok($$select public.money_record_payment((select id from t where name = 'i2'), -5, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '23514', 'Enter more than 0.', 'a payment below 0 is refused');
-- i2: 120 min at $110.00 = 22000 + 13% (2860) = 24860.
select is((select total_cents from public.money_invoices where id = (select id from t where name = 'i2')), 24860, 'i2 totals 24860');
select lives_ok($$select public.money_record_payment((select id from t where name = 'i2'), 19385, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$, 'a part payment');
select throws_ok($$select public.money_record_payment((select id from t where name = 'i2'), 5476, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '23514', 'That''s more than the $54.75 still owing.', 'more than the balance is refused, with what''s owing');

-- ---------------------------------------------------------------- Void: number kept, never reused
-- X1 (Derek 2026-12-18): an invoice with a payment on it can't be voided. i2 has a part payment;
-- i1 (approved, nothing paid) is the one voided below.

select throws_ok($$select public.money_void((select id from t where name = 'i2'), 'Billed to the wrong customer')$$,
                 '23514', 'This invoice has a payment on it, so it can''t be voided.', 'an invoice with a payment can''t be voided');
select is((select status from public.money_invoices where id = (select id from t where name = 'i2')), 'approved', 'it stays approved');

select lives_ok($$select public.money_void((select id from t where name = 'i1'), 'Billed to the wrong customer')$$, 'an approved invoice is voided');
select results_eq($$select status, number, void_reason, voided_by from public.money_invoices where id = (select id from t where name = 'i1')$$,
                  $$select 'void'::text, (select n from t where name = 'next'), 'Billed to the wrong customer'::text,
                           'd1000000-0000-4000-8000-000000000002'::uuid$$,
                  'void: it keeps its number, the reason and who');
select throws_ok($$select public.money_record_payment((select id from t where name = 'i1'), 100, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '23514', 'Approve the invoice before recording a payment.', 'no payment on a void invoice');
select throws_ok($$select public.money_void((select id from t where name = 'i1'), 'again')$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.', 'a void invoice can''t be voided again');
select is((select count(*)::int from public.money_job_invoice_v1 where job_id = (select id from t where name = 'j1')), 0,
          'its job shows no invoice now');

insert into t (name, id) select 'i1b', public.money_draft_from_job((select id from t where name = 'j1'));
select ok((select id from t where name = 'i1b') is not null, 'the job of a void invoice can be invoiced again');
select is(public.money_approve((select id from t where name = 'i1b')), (select n + 2 from t where name = 'next'),
          'the new invoice gets a new number, not the void one''s');

-- X2 (Derek 2026-12-18, replacing the set-back check): the office can't set the next number back
-- onto used numbers; the refusal names the highest number used.
select throws_ok($$update public.money_settings set next_invoice_number = (select n from t where name = 'next')$$,
                 '23514', format('Invoice numbers already go up to %s. Choose a number above %s.',
                                 (select n + 2 from t where name = 'next'), (select n + 2 from t where name = 'next')),
                 'next number set back onto used numbers: refused');
select is(public.money_approve((select id from t where name = 'i4')), (select n + 3 from t where name = 'next'),
          'the next approval still gets the next free number');
select pg_temp.sign_out();

select throws_ok($$insert into public.money_invoices (client_id, customer_id, status, number)
                   select 'd1000000-0000-4000-8000-000000000000', customer_id, 'approved', 1 from public.jobs where id = (select id from t where name = 'j1')$$,
                 '23514', 'An invoice starts as a draft.', 'an invoice can''t start approved (our side)');
-- Our side giving a used number by hand (as the seed gives numbers): refused by the database.
insert into public.money_invoices (id, client_id, customer_id)
select 'aa000000-0000-4000-8000-0000000000d1', 'd1000000-0000-4000-8000-000000000000', customer_id
from public.jobs where id = (select id from t where name = 'j1');
insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents)
values ('d1000000-0000-4000-8000-000000000000', 'aa000000-0000-4000-8000-0000000000d1', 'other', 'Test line', 1, 100);
select throws_ok(format($$update public.money_invoices set status = 'approved', number = %s, issued_on = current_date,
                          due_on = current_date where id = 'aa000000-0000-4000-8000-0000000000d1'$$, (select n from t where name = 'next')),
                 '23505', null, 'a number already given (a void one) can''t be given again, even by our side');
select lives_ok($$update public.money_invoices set status = 'approved', number = 9000, issued_on = current_date,
                  due_on = current_date where id = 'aa000000-0000-4000-8000-0000000000d1'$$,
                'our side (the seed) approves with its own number');
select is((select next_invoice_number from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'), 9001,
          'the next number moved past the seed''s number');

select * from finish();
rollback;
