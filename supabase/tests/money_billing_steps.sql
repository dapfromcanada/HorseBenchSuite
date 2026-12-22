-- Billing in steps (Phase 5 slice 5.6; SPEC "Slice 5.6", oversight/SPEC_DRAFT_5_6_billing.md "Rules").
-- Deposit, progress and final invoices from a quote job; outside work billing; the two views. Each
-- permission both ways. Grand River: Dana (admin), Priya (office), Marcus (tech). Other Shop: Olive.
-- Job "K" follows the known answer (Q-2031 / job 1050): $17,950 quoted, CO-1 $3,200, 13% tax.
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

create function pg_temp.sign_in_agent(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create temp table t (name text primary key, id uuid, n integer, d date);
grant all on t to authenticated;

-- ---------------------------------------------------------------- the fake shop (our side)

select is((select count(*)::int from public.money_invoices where kind <> 'job'), 0,
          'every invoice made before 5.6 is a job invoice');

insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001)
on conflict (client_id) do nothing;
update public.money_settings set tax_rate_percent = 13, tax_name = 'HST'
where client_id = 'd1000000-0000-4000-8000-000000000000';

insert into t (name, d) values ('today', public.foundation_client_today('d1000000-0000-4000-8000-000000000000'));
insert into t (name, id) select 'cust', c.id from public.customers c
  where c.client_id = 'd1000000-0000-4000-8000-000000000000' and c.archived_at is null
    and exists (select 1 from public.customer_sites s where s.customer_id = c.id and s.archived_at is null)
  order by c.name limit 1;
insert into t (name, id) select 'site', s.id from public.customer_sites s
  where s.customer_id = (select id from t where name = 'cust') and s.archived_at is null order by s.name limit 1;
insert into t (name, id) select 'jtype', x.id from public.job_types x
  where x.client_id = 'd1000000-0000-4000-8000-000000000000' and x.archived_at is null order by x.name limit 1;
insert into public.vendors (client_id, name, kind) values ('d1000000-0000-4000-8000-000000000000', 'Billing Test Concrete', 'contractor');
insert into t (name, id) select 'vendor', id from public.vendors where name = 'Billing Test Concrete';
-- A done job with no quote: billed exactly as today.
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
values ('d1000000-0000-4000-8000-000000000000', (select id from t where name = 'cust'), (select id from t where name = 'site'),
        (select id from t where name = 'jtype'), 'Billing test no quote', 'done', (select d from t where name = 'today'), 60);
insert into t (name, id, n) select 'plain', id, number from public.jobs where description = 'Billing test no quote';

-- ---------------------------------------------------------------- quotes and their jobs (Dana)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');   -- Dana, admin

-- K: set price (full), $17,950.00.
with x as (insert into public.money_quotes (customer_id, site_id, job_type_id, title, style)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), (select id from t where name = 'jtype'),
          'Move a CNC lathe to Bay 4', 'full') returning id, number) insert into t (name, id, n) select 'kq', id, number from x;
insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
values ((select id from t where name = 'kq'), 'labour', 'Riggers', 10, 15000),
       ((select id from t where name = 'kq'), 'other', 'Move and level', 1, 1645000);
insert into public.money_planned_work_orders (quote_id, title, kind, position)
values ((select id from t where name = 'kq'), 'Rig and move', 'ours', 1);
select public.money_approve_quote((select id from t where name = 'kq'));
select public.money_record_quote_answer((select id from t where name = 'kq'), true, 'Sam Ortiz', (select d from t where name = 'today'), 'signed');
insert into t (name, id) select 'kjob', public.money_make_job((select id from t where name = 'kq'));
update t set n = (select number from public.jobs where id = t.id) where name = 'kjob';

-- T: time and materials, $120/h, estimate $3,333.33; work order 1 is outside (a vendor).
with x as (insert into public.money_quotes (customer_id, site_id, job_type_id, title, style, hourly_rate_cents, estimate_cents)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), (select id from t where name = 'jtype'),
          'Pour and set', 'time_and_materials', 12000, 333333) returning id, number) insert into t (name, id, n) select 'tq', id, number from x;
insert into public.money_planned_work_orders (quote_id, title, kind, vendor_id, position)
values ((select id from t where name = 'tq'), 'Pour slab', 'outside', (select id from t where name = 'vendor'), 1),
       ((select id from t where name = 'tq'), 'Set machine', 'ours', null, 2);
select public.money_approve_quote((select id from t where name = 'tq'));
select public.money_record_quote_answer((select id from t where name = 'tq'), true, 'Sam Ortiz', (select d from t where name = 'today'), 'email');
insert into t (name, id) select 'tjob', public.money_make_job((select id from t where name = 'tq'));
update t set n = (select number from public.jobs where id = t.id) where name = 'tjob';

-- C: a quote job that gets cancelled.
with x as (insert into public.money_quotes (customer_id, site_id, job_type_id, title, style)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), (select id from t where name = 'jtype'),
          'Cancelled one', 'one_line') returning id) insert into t (name, id) select 'cq', id from x;
insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
values ((select id from t where name = 'cq'), 'other', 'Price', 1, 100000);
select public.money_approve_quote((select id from t where name = 'cq'));
select public.money_record_quote_answer((select id from t where name = 'cq'), true, 'Sam Ortiz', (select d from t where name = 'today'), 'phone');
insert into t (name, id) select 'cjob', public.money_make_job((select id from t where name = 'cq'));
update t set n = (select number from public.jobs where id = t.id) where name = 'cjob';
select pg_temp.sign_out();

update public.jobs set status = 'cancelled' where id = (select id from t where name = 'cjob');
insert into t (name, id) select 'pour', w.id from public.work_orders w where w.job_id = (select id from t where name = 'tjob') and w.number = 1;
insert into t (name, id) select 'setwo', w.id from public.work_orders w where w.job_id = (select id from t where name = 'tjob') and w.number = 2;

select ok((select id from t where name = 'kjob') is not null and (select id from t where name = 'tjob') is not null
          and (select id from t where name = 'cjob') is not null,
          'setup: three jobs made from accepted quotes');
select is((select kind || ' ' || title from public.work_order_v1 where id = (select id from t where name = 'pour')),
          'outside Pour slab', 'setup: T''s work order 1 is the outside "Pour slab"');

-- ---------------------------------------------------------------- who: billing, both ways

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');   -- Marcus, tech (billing off)
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), null, 30, null)$$,
                 '42501', 'Only the office can see invoices.', 'billing off: a tech can''t make a deposit');
select is((select count(*)::int from public.money_job_billing_v1), 0, 'billing off: a tech sees no job billing');
select is((select count(*)::int from public.money_quoted_vs_actual_v1), 0, 'quotes off: a tech sees no quoted vs actual');
select throws_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'at_cost', null)$$,
                 '42501', 'Only the office can see invoices.', 'billing off: a tech can''t choose outside billing');
select pg_temp.sign_out();

insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'billing', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office, billing switched off
select throws_ok($$select public.money_draft_progress((select id from t where name = 'kjob'), 10000, null, null)$$,
                 '42501', 'You can''t work on invoices. Ask an admin to turn it on for you.',
                 'billing off: office can''t make a progress invoice');
select pg_temp.sign_out();
delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002' and permission = 'billing';

-- An agent: drafting needs a person (as today); approving: "A person has to approve this invoice."
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), null, 30, null)$$,
                 '42501', 'A person has to do this.', 'an agent can''t make a deposit');
select pg_temp.sign_out();

-- Another shop.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, Other Shop admin
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), null, 30, null)$$,
                 '42501', 'That job isn''t in this business.', 'another shop''s job: no deposit');
select throws_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'at_cost', null)$$,
                 '42501', 'This record belongs to another business.', 'another shop''s work order: no outside choice');
select throws_ok($$select public.money_set_outside_cost((select id from t where name = 'pour'), 100)$$,
                 '42501', 'This record belongs to another business.', 'another shop''s work order: no actual cost');
select is((select count(*)::int from public.money_job_billing_v1 where job_id = (select id from t where name = 'kjob')), 0,
          'another shop sees none of the job''s billing');
select is((select count(*)::int from public.money_quoted_vs_actual_v1 where job_id = (select id from t where name = 'kjob')), 0,
          'another shop sees none of the job''s quoted vs actual');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- deposit (Priya, office)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');

select throws_ok($$select public.money_draft_deposit((select id from t where name = 'plain'), 10000, null, null)$$,
                 '23514', format('Job %s has no quote, so it can''t have a deposit or progress invoice.', (select n from t where name = 'plain')),
                 'a job with no quote: no deposit');
select throws_ok($$select public.money_draft_progress((select id from t where name = 'cjob'), 10000, null, null)$$,
                 '23514', format('Job %s is cancelled.', (select n from t where name = 'cjob')),
                 'a cancelled job: no progress invoice');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), 0, null, null)$$,
                 '23514', 'Enter more than 0. For no deposit, don''t make one.', 'a deposit of $0 is refused');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), null, 0, null)$$,
                 '23514', 'Enter a percent from 0.01 to 100.', 'a deposit of 0% is refused');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), null, 101, null)$$,
                 '23514', 'Enter a percent from 0.01 to 100.', 'a deposit above 100% is refused');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), 1000, 10, null)$$,
                 '23514', 'Enter an amount or a percent, not both.', 'amount and percent together are refused');

-- 14d: 30% of $17,950.00 (before CO-1) = $5,385.00 + $700.05 tax = $6,085.05.
select lives_ok($$insert into t (name, id) select 'dep', public.money_draft_deposit((select id from t where name = 'kjob'), null, 30, 'On signing')$$,
                'a deposit of 30% is drafted');
select is((select kind || ' ' || percent || ' ' || subtotal_cents || ' ' || tax_cents || ' ' || total_cents || ' ' || coalesce(note, '')
           from public.money_invoices where id = (select id from t where name = 'dep')),
          'deposit 30.00 538500 70005 608505 On signing', '14d: deposit $5,385.00 + $700.05 = $6,085.05');
select is((select string_agg(kind || ': ' || description || ' ' || amount_cents, '; ') from public.money_invoice_lines
           where invoice_id = (select id from t where name = 'dep')),
          'quoted: Deposit, 30% of $17,950.00 538500', 'the deposit line says what it is');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), 10000, null, null)$$,
                 '23505', format('Job %s already has a draft deposit invoice.', (select n from t where name = 'kjob')),
                 'one deposit per job (a draft counts)');
select throws_ok($$select public.money_add_line((select id from t where name = 'dep'), 'other', 'Extra', 1, 100, null)$$,
                 '23514', 'A deposit or progress invoice can''t be changed. Delete it and make a new one.',
                 'no line is added to a deposit');
select throws_ok($$select public.money_remove_line((select id from public.money_invoice_lines where invoice_id = (select id from t where name = 'dep')))$$,
                 '23514', 'A deposit or progress invoice can''t be changed. Delete it and make a new one.',
                 'its line can''t be removed');
select is((select count(*)::int from public.money_job_invoice_v1 where job_id = (select id from t where name = 'kjob')), 0,
          'a deposit is not the job''s invoice (Make invoice is still offered)');
select pg_temp.sign_out();

select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002');
select throws_ok($$select public.money_approve((select id from t where name = 'dep'))$$,
                 '42501', 'A person has to approve this invoice.', 'an agent can''t approve a deposit');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$update t set n = public.money_approve(id) where name = 'dep'$$, 'a person approves the deposit');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), 10000, null, null)$$,
                 '23505', format('Job %s already has deposit invoice %s.', (select n from t where name = 'kjob'), (select n from t where name = 'dep')),
                 'one deposit per job');
select is((select kind || '/' || coalesce(sequence::text, '-') from public.money_invoice_v1 where id = (select id from t where name = 'dep')),
          'deposit/-', 'the invoice view shows the kind');
select pg_temp.sign_out();

select throws_ok($$update public.money_invoices set kind = 'job' where id = (select id from t where name = 'dep')$$,
                 '23514', 'An approved invoice can''t be changed. Void it and make a new one.',
                 'an approved deposit''s kind can''t change (our side too)');

-- CO-1, $3,200.00, accepted (Dana): agreed $21,150.00.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
with x as (insert into public.money_change_orders (job_id, title, reason)
  values ((select id from t where name = 'kjob'), 'Mold found', 'Walls torn out') returning id) insert into t (name, id) select 'co1', id from x;
insert into public.money_quote_lines (change_order_id, kind, description, qty, unit_price_cents)
values ((select id from t where name = 'co1'), 'outside', 'Mold removal', 1, 320000);
select public.money_approve_change_order((select id from t where name = 'co1'));
select public.money_record_change_order_answer((select id from t where name = 'co1'), true, 'Sam Ortiz', (select d from t where name = 'today'), 'signed');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- progress (Priya)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
-- 14e: 40% of $21,150.00 = $8,460.00 + $1,099.80 = $9,559.80.
select lives_ok($$insert into t (name, id) select 'prog', public.money_draft_progress((select id from t where name = 'kjob'), null, 40, null)$$,
                'progress 1 of 40% is drafted');
select is((select kind || ' ' || sequence || ' ' || subtotal_cents || ' ' || tax_cents || ' ' || total_cents
           from public.money_invoices where id = (select id from t where name = 'prog')),
          'progress 1 846000 109980 955980', '14e: progress 1 $8,460.00 + $1,099.80 = $9,559.80');
select is((select description from public.money_invoice_lines where invoice_id = (select id from t where name = 'prog')),
          'Progress 1, 40% of $21,150.00', 'the progress line says what it is');
select lives_ok($$update t set n = public.money_approve(id) where name = 'prog'$$, 'progress 1 is approved');

select is((select agreed_cents || ' ' || billed_cents || ' ' || left_cents from public.money_job_billing_v1
           where job_id = (select id from t where name = 'kjob')),
          '2115000 1384500 730500', 'job billing: agreed, billed (approved, before tax), left');
select is((select words from public.money_job_billing_v1 where job_id = (select id from t where name = 'kjob')),
          'Agreed $21,150.00 · Billed $13,845.00 · Left $7,305.00', 'job billing in words');

-- Set price: never past the agreed total.
select throws_ok($$select public.money_draft_progress((select id from t where name = 'kjob'), 800000, null, null)$$,
                 '23514', 'That would bill $695.00 more than the agreed $21,150.00.', 'a second progress of $8,000.00 is refused');
select throws_ok($$select public.money_draft_progress((select id from t where name = 'kjob'), 0, null, null)$$,
                 '23514', 'Enter more than 0.', 'a progress invoice of $0 is refused');
select lives_ok($$select public.money_draft_progress((select id from t where name = 'kjob'), 730500, null, null)$$,
                'exactly the agreed total is allowed');
insert into t (name, id) select 'prog2', id from public.money_invoices where job_id = (select id from t where name = 'kjob') and sequence = 2;
select is((select description from public.money_invoice_lines where invoice_id = (select id from t where name = 'prog2')),
          'Progress 2', 'by amount: "Progress 2"');
select throws_ok($$select public.money_draft_progress((select id from t where name = 'kjob'), 1, null, null)$$,
                 '23514', 'That would bill $0.01 more than the agreed $21,150.00.', 'a draft counts toward the agreed total');

-- Final: waits for the job, then for open drafts.
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'kjob'))$$,
                 '23514', format('Job %s isn''t done yet.', (select n from t where name = 'kjob')), 'no final before the job is done');
select pg_temp.sign_out();

update public.jobs set status = 'done', done_on = (select d from t where name = 'today'), labour_minutes = 600
where id = (select id from t where name = 'kjob');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'kjob'))$$,
                 '23514', format('Progress invoice 2 draft for job %s is still open. Approve or delete it first.', (select n from t where name = 'kjob')),
                 'the final waits until no draft is open');
select lives_ok($$delete from public.money_invoices where id = (select id from t where name = 'prog2')$$, 'the open draft is deleted');

-- 14f: $17,950.00 + $3,200.00 - $5,385.00 - $8,460.00 = $7,305.00 + $949.65 = $8,254.65.
select lives_ok($$insert into t (name, id) select 'fin', public.money_draft_from_job((select id from t where name = 'kjob'))$$,
                'the final invoice is drafted');
select is((select string_agg(kind || ': ' || description || ' ' || amount_cents, '; ' order by position)
           from public.money_invoice_lines where invoice_id = (select id from t where name = 'fin')),
          format('quoted: Q-%s: Move a CNC lathe to Bay 4 1795000; change_order: CO-1: Mold found 320000; '
                 'less_billed: Less deposit invoice %s -538500; less_billed: Less progress invoice %s -846000',
                 (select n from t where name = 'kq'), (select n from t where name = 'dep'), (select n from t where name = 'prog')),
          'set price final: the quote, each accepted change order, one Less line per earlier invoice');
select is((select kind || ' ' || subtotal_cents || ' ' || tax_cents || ' ' || total_cents from public.money_invoices
           where id = (select id from t where name = 'fin')),
          'job 730500 94965 825465', '14f: final $7,305.00 + $949.65 = $8,254.65');
select is((select sum(total_cents)::int from public.money_invoices where id in (select id from t where name in ('dep', 'prog', 'fin'))),
          2389950, 'all three add up to exactly $21,150.00 + 13% = $23,899.50');
select is((select billed_invoice_id from public.money_invoice_lines
           where invoice_id = (select id from t where name = 'fin') and description like 'Less deposit%'),
          (select id from t where name = 'dep'), 'a Less line points at the earlier invoice');

select throws_ok($$select public.money_change_line((select id from public.money_invoice_lines where invoice_id = (select id from t where name = 'fin') and kind = 'quoted'),
                   'quoted', 'Cheaper', 1, 100, null)$$,
                 '23514', 'This line is worked out for you. To change it, delete the draft and make it again.', 'the quote line can''t be changed');
select throws_ok($$select public.money_remove_line((select id from public.money_invoice_lines where invoice_id = (select id from t where name = 'fin') and kind = 'less_billed' limit 1))$$,
                 '23514', 'This line is worked out for you. To change it, delete the draft and make it again.', 'a Less line can''t be removed');
select throws_ok($$select public.money_add_line((select id from t where name = 'fin'), 'less_billed', 'Less', 1, 100, null)$$,
                 '23514', 'This line is worked out for you. To change it, delete the draft and make it again.', 'a Less line can''t be typed');
select lives_ok($$select public.money_add_line((select id from t where name = 'fin'), 'other', 'Disposal fee', 1, 5000, null)$$,
                'a typed line can still be added to the final');
select lives_ok($$select public.money_remove_line((select id from public.money_invoice_lines where invoice_id = (select id from t where name = 'fin') and description = 'Disposal fee'))$$,
                'and removed');
select throws_ok($$select public.money_draft_deposit((select id from t where name = 'kjob'), 1000, null, null)$$,
                 '23514', format('Job %s already has its final invoice.', (select n from t where name = 'kjob')),
                 'no deposit or progress once the final is made (a draft counts)');
select is((select count(*)::int from public.money_job_invoice_v1 where job_id = (select id from t where name = 'kjob')), 1,
          'the final is the job''s invoice');
select lives_ok($$update t set n = public.money_approve(id) where name = 'fin'$$, 'the final is approved');
select is((select billed_cents || ' ' || left_cents || ' ' || final_made from public.money_job_billing_v1
           where job_id = (select id from t where name = 'kjob')),
          '2115000 0 true', 'after the final: everything billed, nothing left');
select throws_ok($$select public.money_void((select id from t where name = 'dep'), 'Wrong')$$,
                 '23514', format('Invoice %s subtracts this one. Void invoice %s first.', (select n from t where name = 'fin'), (select n from t where name = 'fin')),
                 'a deposit an approved final subtracts can''t be voided first');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- time and materials (Priya)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
-- Percent of the estimate, rounded half up: 50% of $3,333.33 = $1,666.665 -> $1,666.67.
select lives_ok($$insert into t (name, id) select 'tdep', public.money_draft_deposit((select id from t where name = 'tjob'), null, 50, null)$$,
                'time and materials: a deposit of 50% of the estimate');
select is((select subtotal_cents from public.money_invoices where id = (select id from t where name = 'tdep')), 166667,
          'percent rounded half up ($1,666.665 -> $1,666.67), stored');
update t set n = public.money_approve(id) where name = 'tdep';
-- Void it: it no longer counts, and a new deposit can be made.
select lives_ok($$select public.money_void((select id from t where name = 'tdep'), 'Wrong amount')$$, 'a deposit is voided as today');
select is((select billed_cents from public.money_job_billing_v1 where job_id = (select id from t where name = 'tjob')), 0,
          'a void deposit no longer counts as billed');
select lives_ok($$insert into t (name, id) select 'tdep2', public.money_draft_deposit((select id from t where name = 'tjob'), 100000, null, null)$$,
                'after the void, a new deposit');
update t set n = public.money_approve(id) where name = 'tdep2';
-- No limit past the estimate, only a warning.
select lives_ok($$insert into t (name, id) select 'tprog', public.money_draft_progress((select id from t where name = 'tjob'), 400000, null, null)$$,
                'time and materials: past the estimate is allowed');
update t set n = public.money_approve(id) where name = 'tprog';
select is((select warning from public.money_job_billing_v1 where job_id = (select id from t where name = 'tjob')),
          'Billed so far is past the $3,333.33 estimate.', 'past the estimate: a warning');
select is((select agreed_cents from public.money_job_billing_v1 where job_id = (select id from t where name = 'tjob')), null,
          'time and materials has no agreed total');
select pg_temp.sign_out();

-- A tech with billing switched on may make one (and delete it).
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'billing', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select lives_ok($$insert into t (name, id) select 'techprog', public.money_draft_progress((select id from t where name = 'tjob'), 1000, null, null)$$,
                'billing on: a tech makes a progress invoice');
select lives_ok($$delete from public.money_invoices where id = (select id from t where name = 'techprog')$$, 'and deletes the draft');
select pg_temp.sign_out();
delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000003' and permission = 'billing';

update public.work_orders set status = 'done' where id = (select id from t where name = 'setwo');
update public.jobs set status = 'done', done_on = (select d from t where name = 'today'), labour_minutes = 90
where id = (select id from t where name = 'tjob');

-- ---------------------------------------------------------------- outside work orders (Priya)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'tjob'))$$,
                 '23514', 'Choose how to bill outside work order 1: Pour slab.', 'time and materials final: every outside work order needs its choice');
select throws_ok($$select public.money_set_outside_billing((select id from t where name = 'setwo'), 'at_cost', null)$$,
                 '23514', 'Only outside work orders have a vendor.', 'only outside work orders get a choice');
select throws_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'markup', null)$$,
                 '23514', 'Enter the markup percent.', 'a markup needs its percent');
select throws_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'markup', -1)$$,
                 '23514', 'The markup can''t be less than 0.', 'a markup can''t be below 0');
select throws_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'later', null)$$,
                 '23514', 'Pick how to bill it.', 'the choice is one of the three');
select throws_ok($$insert into public.money_outside_billing (work_order_id, how) values ((select id from t where name = 'pour'), 'at_cost')$$,
                 '42501', 'Change outside billing on the work order page.', 'no direct writes');

-- Customer pays: no line; then the final would be below $0.
select lives_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'customer_pays', 10)$$,
                'customer pays directly');
select is((select how || '/' || coalesce(markup_percent::text, '-') from public.money_outside_billing
           where work_order_id = (select id from t where name = 'pour')), 'customer_pays/-', 'no markup kept unless it is a markup');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'tjob'))$$,
                 '23514', 'Earlier invoices already bill more than this job''s total. Void one first.', 'a final below $0 is refused');

-- At cost: needs the actual cost (none yet: no vendor cost either).
select lives_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'at_cost', null)$$, 'at cost');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'tjob'))$$,
                 '23514', 'Enter the actual cost of outside work order 1: Pour slab.', 'at cost needs a cost');
select throws_ok($$select public.money_set_outside_cost((select id from t where name = 'pour'), -1)$$,
                 '23514', 'The cost can''t be less than 0.', 'a cost can''t be below 0');
select lives_ok($$select public.money_set_outside_cost((select id from t where name = 'pour'), 800000)$$, 'the actual cost is recorded');
select lives_ok($$insert into t (name, id) select 'tfin1', public.money_draft_from_job((select id from t where name = 'tjob'))$$,
                'at cost: the final is drafted');
select is((select string_agg(kind || ': ' || description || ' ' || amount_cents, '; ' order by position)
           from public.money_invoice_lines where invoice_id = (select id from t where name = 'tfin1')),
          format('labour: Labour, 1.5 h 18000; outside: Pour slab (outside) 800000; '
                 'less_billed: Less deposit invoice %s -100000; less_billed: Less progress invoice %s -400000',
                 (select n from t where name = 'tdep2'), (select n from t where name = 'tprog')),
          'time and materials final: labour at the quote''s rate, outside at cost, Less lines');
select lives_ok($$delete from public.money_invoices where id = (select id from t where name = 'tfin1')$$, 'that draft is deleted');

-- Markup 10%: $8,000.00 x 1.10 = $8,800.00, one line.
select lives_ok($$select public.money_set_outside_billing((select id from t where name = 'pour'), 'markup', 10)$$, 'markup 10%');
insert into t (name, id) select 'tfin', public.money_draft_from_job((select id from t where name = 'tjob'));
select is((select description || ' ' || amount_cents from public.money_invoice_lines
           where invoice_id = (select id from t where name = 'tfin') and kind = 'outside'),
          'Pour slab (outside), cost $8,000.00 + 10% 880000', 'a markup line: cost x (1 + percent), one line');
select is((select subtotal_cents from public.money_invoices where id = (select id from t where name = 'tfin')),
          18000 + 880000 - 100000 - 400000, 'the final subtracts what was billed');
select pg_temp.sign_out();

-- see_cost off: no cost read or written.
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'see_cost', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$select public.money_set_outside_cost((select id from t where name = 'pour'), 1)$$,
                 '42501', 'You can''t see costs. Ask an admin to turn it on for you.', 'see_cost off: no actual cost');
select is((select count(*)::int from public.money_outside_costs), 0, 'see_cost off: no cost row is seen');
select is((select how from public.money_outside_billing where work_order_id = (select id from t where name = 'pour')), 'markup',
          'see_cost off: the choice is still seen');
select is((select actual_cents from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'tjob') and kind = 'outside'), null,
          'see_cost off: no outside actual cost in quoted vs actual');
select pg_temp.sign_out();
delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002' and permission = 'see_cost';

-- A voided earlier invoice: the final can't be approved with its Less line.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$select public.money_void((select id from t where name = 'tprog'), 'Billed twice')$$, 'progress 1 is voided while the final is a draft');
select throws_ok($$select public.money_approve((select id from t where name = 'tfin'))$$,
                 '23514', format('Invoice %s was voided. Delete this draft and make it again.', (select n from t where name = 'tprog')),
                 'a final can''t subtract a void invoice');

-- ---------------------------------------------------------------- quoted vs actual

select is((select string_agg(kind, ',' order by position) from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'kjob')),
          'labour,material,outside,permit,other', 'quoted vs actual: one row per kind, in order');
select is((select quoted_cents || ' ' || quoted_hours || ' ' || actual_hours || ' ' || actual_cents from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'kjob') and kind = 'labour'),
          '150000 10 10 150000', 'labour: hours and dollars at the quote''s rate');
select is((select quoted_cents from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'kjob') and kind = 'outside'),
          320000, 'outside quoted includes accepted change orders');
select is((select quoted_cents || ' ' || actual_cents || ' ' || difference_cents from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'tjob') and kind = 'outside'),
          '0 800000 800000', 'outside actual: the actual vendor cost (with see_cost)');
select is((select actual_cents from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'tjob') and kind = 'labour'),
          18000, 'time and materials labour: 1.5 h at $120');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a job with no quote, and settings

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into t (name, id) select 'plaininv', public.money_draft_from_job((select id from t where name = 'plain'))$$,
                'a job with no quote: Make invoice as today');
select is((select string_agg(kind || ': ' || description || ' ' || unit_price_cents, '; ') from public.money_invoice_lines
           where invoice_id = (select id from t where name = 'plaininv')),
          'labour: Labour, 1 h ' || (select labour_rate_cents_per_h from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'),
          'labour at the shop''s rate, as today');
select is((select kind from public.money_invoices where id = (select id from t where name = 'plaininv')), 'job', 'it is a job invoice');
select is((select count(*)::int from public.money_job_billing_v1 where job_id = (select id from t where name = 'plain')), 0,
          'no billing steps for a job with no quote');

select lives_ok($$update public.money_settings set default_markup_percent = 12.5 where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                'office sets a default markup');
select throws_ok($$update public.money_settings set default_markup_percent = -1 where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                 '23514', 'The markup can''t be less than 0.', 'the default markup can''t be below 0');
select pg_temp.sign_out();

select * from finish();
rollback;
