-- Quotes and change orders (Phase 5 slice 5.5; SPEC "Slice 5.5", oversight/SPEC_DRAFT_5_5_quotes.md
-- "Rules"). Each rule both ways, at the database. Grand River: Dana (admin), Priya (office), Marcus
-- (tech). Other Shop: Olive. Everything is rolled back.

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

insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001)
on conflict (client_id) do nothing;

insert into t (name, d) values ('today', public.foundation_client_today('d1000000-0000-4000-8000-000000000000'));
insert into t (name, id) select 'cust', c.id from public.customers c
  where c.client_id = 'd1000000-0000-4000-8000-000000000000' and c.archived_at is null
    and exists (select 1 from public.customer_sites s where s.customer_id = c.id and s.archived_at is null)
  order by c.name limit 1;
insert into t (name, id) select 'site', s.id from public.customer_sites s
  where s.customer_id = (select id from t where name = 'cust') and s.archived_at is null order by s.name limit 1;
insert into t (name, id) select 'jtype', x.id from public.job_types x
  where x.client_id = 'd1000000-0000-4000-8000-000000000000' and x.archived_at is null order by x.name limit 1;
insert into t (name, id) select 'ocust', c.id from public.customers c
  where c.client_id = 'd2000000-0000-4000-8000-000000000000' order by c.name limit 1;
insert into t (name, id) select 'osite', s.id from public.customer_sites s
  where s.customer_id = (select id from t where name = 'ocust') order by s.name limit 1;
insert into public.vendors (client_id, name, kind) values ('d1000000-0000-4000-8000-000000000000', 'Quote Test Concrete', 'contractor');
insert into public.vendors (client_id, name, kind) values ('d2000000-0000-4000-8000-000000000000', 'Other Shop Concrete', 'contractor');
insert into t (name, id) select 'vendor', id from public.vendors where name = 'Quote Test Concrete';
insert into t (name, id) select 'ovendor', id from public.vendors where name = 'Other Shop Concrete';
-- An open job and a done job (for change orders).
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select 'd1000000-0000-4000-8000-000000000000', (select id from t where name = 'cust'), (select id from t where name = 'site'),
       (select id from t where name = 'jtype'), 'Quote test ' || s, s,
       case when s = 'done' then (select d from t where name = 'today') end, case when s = 'done' then 60 end
from unnest(array['open', 'done']) s;
insert into t (name, id, n) select 'openjob', id, number from public.jobs where description = 'Quote test open';
insert into t (name, id, n) select 'donejob', id, number from public.jobs where description = 'Quote test done';
insert into t (name, n) select 'invtop', max(number) from public.money_invoices where client_id = 'd1000000-0000-4000-8000-000000000000';

select ok((select id from t where name = 'cust') is not null and (select id from t where name = 'site') is not null
          and (select id from t where name = 'jtype') is not null and (select id from t where name = 'ocust') is not null,
          'seed: Grand River has a customer, site and job type; Other Shop has a customer');

-- ---------------------------------------------------------------- `quotes`: an office person (on by default)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office

select lives_ok($$insert into public.money_quotes (customer_id, site_id, job_type_id, title, style)
                  values ((select id from t where name = 'cust'), (select id from t where name = 'site'),
                          (select id from t where name = 'jtype'), 'Move a lathe', 'full')$$,
                'quotes on: office writes a draft');
insert into t (name, id, n) select 'q1', id, number from public.money_quotes where title = 'Move a lathe';
select ok((select n from t where name = 'q1') >= 1001, 'the first quote number is Q-1001 or later');
select is((select status from public.money_quotes where id = (select id from t where name = 'q1')), 'draft', 'it is a draft');

-- Totals are never typed: qty x price, half up; the quote total is the sum of its lines.
select lives_ok($$insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents, amount_cents)
                  values ((select id from t where name = 'q1'), 'labour', 'Riggers', 2.5, 333, 999999)$$,
                'a line is added');
select is((select amount_cents from public.money_quote_lines where description = 'Riggers'), 833,
          'line amount is qty x price, rounded half up (2.5 x 333 = 832.5 -> 833), never typed');
insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents, vendor_id)
values ((select id from t where name = 'q1'), 'outside', 'Pour slab', 1, 1500000, (select id from t where name = 'vendor'));
select is((select total_cents from public.money_quotes where id = (select id from t where name = 'q1')), 1500833,
          'the quote total is the sum of its lines');
update public.money_quotes set total_cents = 5 where id = (select id from t where name = 'q1');
select is((select total_cents from public.money_quotes where id = (select id from t where name = 'q1')), 1500833,
          'a typed total is not kept');

select lives_ok($$insert into public.money_planned_work_orders (quote_id, title, kind, vendor_id, position)
                  values ((select id from t where name = 'q1'), 'Pour slab', 'outside', (select id from t where name = 'vendor'), 1),
                         ((select id from t where name = 'q1'), 'Rig and move', 'ours', null, 2)$$,
                'expected work orders are added');

select throws_ok($$insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
                   values ((select id from t where name = 'q1'), 'other', 'Nothing', 0, 100)$$,
                 '23514', 'Enter more than 0.', 'a line needs more than 0');
select throws_ok($$insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
                   values ((select id from t where name = 'q1'), 'other', 'Refund', 1, -100)$$,
                 '23514', 'A price can''t be below 0.', 'a price can''t be below 0');
select throws_ok($$insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
                   values ((select id from t where name = 'q1'), 'other', '  ', 1, 100)$$,
                 '23514', 'Say what this line is for.', 'a line says what it is for');

-- Own shop: customer, site, vendor.
select throws_ok($$insert into public.money_quotes (customer_id, site_id, title)
                   values ((select id from t where name = 'ocust'), (select id from t where name = 'osite'), 'x')$$,
                 '42501', 'This record belongs to another business.', 'another shop''s customer is refused');
select throws_ok($$insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents, vendor_id)
                   values ((select id from t where name = 'q1'), 'outside', 'x', 1, 100, (select id from t where name = 'ovendor'))$$,
                 '42501', 'That vendor isn''t in your business.', 'another shop''s vendor is refused');

-- Approving needs approve_quotes (office: off by default).
select throws_ok($$select public.money_approve_quote((select id from t where name = 'q1'))$$,
                 '42501', 'You can''t approve quotes. Ask an admin to turn it on for you.',
                 'approve_quotes off: office can''t approve');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a tech (quotes off by default)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');   -- Marcus, tech
select is((select count(*) from public.money_quotes), 0::bigint, 'quotes off: a tech sees no quotes');
select is((select count(*) from public.money_quote_lines), 0::bigint, 'quotes off: a tech sees no prices');
select is((select count(*) from public.money_quote_v1), 0::bigint, 'quotes off: a tech sees no quotes through the view');
select throws_ok($$insert into public.money_quotes (title) values ('Tech quote')$$,
                 '42501', 'You can''t work on quotes. Ask an admin to turn it on for you.', 'quotes off: a tech can''t write a quote');
select throws_ok($$select public.money_record_quote_answer((select id from t where name = 'q1'), true, 'Sam', current_date, 'signed')$$,
                 '42501', 'You can''t work on quotes. Ask an admin to turn it on for you.', 'quotes off: a tech can''t record an answer');
select pg_temp.sign_out();

insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000003', 'quotes', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select lives_ok($$insert into public.money_quotes (title) values ('Tech quote')$$, 'quotes on: a tech writes a draft');
select ok((select count(*) from public.money_quotes) > 0, 'quotes on: a tech sees quotes');
select pg_temp.sign_out();

-- An office person switched off.
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'quotes', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.money_quotes), 0::bigint, 'quotes off: office sees no quotes');
select throws_ok($$insert into public.money_quotes (title) values ('Off quote')$$,
                 '42501', 'You can''t work on quotes. Ask an admin to turn it on for you.', 'quotes off: office can''t write a quote');
select pg_temp.sign_out();
delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002';

-- ---------------------------------------------------------------- approving (admin)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');   -- Dana, admin
with x as (insert into public.money_quotes (customer_id, site_id, title)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), 'Empty') returning id) insert into t (name, id) select 'empty', id from x;
select throws_ok($$select public.money_approve_quote((select id from t where name = 'empty'))$$,
                 '23514', 'This quote has nothing to price.', 'no lines: nothing to price');
with x as (insert into public.money_quotes (title) values ('No customer') returning id) insert into t (name, id) select 'nocust', id from x;
insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
values ((select id from t where name = 'nocust'), 'other', 'Price', 1, 1000000);
select throws_ok($$select public.money_approve_quote((select id from t where name = 'nocust'))$$,
                 '23502', 'Choose a customer.', 'no customer: refused');
with x as (insert into public.money_quotes (customer_id, site_id, title, style)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), 'Hourly', 'time_and_materials') returning id) insert into t (name, id) select 'tm', id from x;
select throws_ok($$select public.money_approve_quote((select id from t where name = 'tm'))$$,
                 '23514', 'This quote has nothing to price.', 'time and materials with no rate: nothing to price');
update public.money_quotes set hourly_rate_cents = 9500 where id = (select id from t where name = 'tm');
select lives_ok($$select public.money_approve_quote((select id from t where name = 'tm'))$$, 'time and materials with a rate: approved');

select lives_ok($$select public.money_approve_quote((select id from t where name = 'q1'))$$, 'admin approves a priced quote');
select is((select status from public.money_quotes where id = (select id from t where name = 'q1')), 'approved', 'it is approved');
select pg_temp.sign_out();

-- approve_quotes switched on for the office.
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'approve_quotes', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (insert into public.money_quotes (customer_id, site_id, title, style)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), 'One line', 'one_line') returning id) insert into t (name, id) select 'q2', id from x;
insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
values ((select id from t where name = 'q2'), 'other', 'Price', 1, 1000000);
select lives_ok($$select public.money_approve_quote((select id from t where name = 'q2'))$$,
                'approve_quotes on: office approves');

-- ---------------------------------------------------------------- locked once approved

select throws_ok($$update public.money_quotes set title = 'Changed' where id = (select id from t where name = 'q1')$$,
                 '23514', 'This quote was approved. Make a new version instead.', 'an approved quote can''t be changed');
select throws_ok($$insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
                   values ((select id from t where name = 'q1'), 'other', 'More', 1, 100)$$,
                 '23514', 'This quote was approved. Make a new version instead.', 'no line can be added to it');
select throws_ok($$delete from public.money_quotes where id = (select id from t where name = 'q1')$$,
                 '23514', 'This quote was approved. Make a new version instead.', 'it can''t be deleted');
select throws_ok($$select public.money_approve_quote((select id from t where name = 'q1'))$$,
                 '23514', 'This quote was approved. Make a new version instead.', 'it can''t be approved twice');

-- ---------------------------------------------------------------- the customer's answer

select throws_ok($$select public.money_record_quote_answer((select id from t where name = 'empty'), true, 'Sam', current_date, 'signed')$$,
                 '23514', 'Approve this quote before recording the customer''s answer.', 'a draft gets no answer');
select throws_ok($$select public.money_record_quote_answer((select id from t where name = 'q1'), true, 'Sam',
                   (select d + 1 from t where name = 'today'), 'signed')$$,
                 '23514', 'The answer date can''t be in the future.', 'the answer date can''t be in the future');
select throws_ok($$select public.money_record_quote_answer((select id from t where name = 'q1'), true, ' ',
                   (select d from t where name = 'today'), 'signed')$$,
                 '23514', 'Say who gave the answer.', 'who answered is needed');
select throws_ok($$select public.money_record_quote_answer((select id from t where name = 'q1'), true, 'Sam',
                   (select d from t where name = 'today'), 'fax')$$,
                 '23514', 'Pick how they answered.', 'how they answered is needed');
select pg_temp.sign_out();

-- An agent drafts; a person approves and records the answer.
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into public.money_quotes (customer_id, site_id, title)
                  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), 'AI draft')$$,
                'an agent may draft a quote');
select throws_ok($$select public.money_approve_quote((select id from t where name = 'q2'))$$,
                 '42501', 'A person has to do this.', 'an agent can''t approve');
select throws_ok($$select public.money_record_quote_answer((select id from t where name = 'q1'), true, 'Sam',
                   (select d from t where name = 'today'), 'signed')$$,
                 '42501', 'A person has to do this.', 'an agent can''t record the answer');
select throws_ok($$select public.money_make_job((select id from t where name = 'q1'))$$,
                 '42501', 'A person has to do this.', 'an agent can''t make the job');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$select public.money_make_job((select id from t where name = 'q1'))$$,
                 '23514', 'Only an accepted quote can become a job.', 'an approved (not accepted) quote makes no job');
select lives_ok($$select public.money_record_quote_answer((select id from t where name = 'q1'), true, 'Sam Ortiz',
                  (select d from t where name = 'today'), 'signed')$$, 'office records accepted');
select is((select status || '/' || answer_by_name || '/' || answer_how from public.money_quotes where id = (select id from t where name = 'q1')),
          'accepted/Sam Ortiz/signed', 'the answer is kept');
select lives_ok($$select public.money_record_quote_answer((select id from t where name = 'q2'), false, 'Sam Ortiz',
                  (select d from t where name = 'today'), 'phone')$$, 'office records declined');

-- ---------------------------------------------------------------- make job

select is((select count(*)::int from public.money_planned_work_orders where quote_id = (select id from t where name = 'q1')), 2,
          'the quote expects 2 work orders');
select lives_ok($$insert into t (name, id) select 'job1', public.money_make_job((select id from t where name = 'q1'))$$,
                'an accepted quote makes a job');
select is((select job_id from public.money_quotes where id = (select id from t where name = 'q1')), (select id from t where name = 'job1'),
          'the quote points at its job');
select is((select count(*)::int from public.money_planned_work_orders
           where quote_id = (select id from t where name = 'q1') and work_order_id is not null), 2,
          'each expected work order points at the work order made');
select throws_ok($$select public.money_make_job((select id from t where name = 'q1'))$$,
                 '23514', format('Q-%s already has job %s.', (select n from t where name = 'q1'),
                                 (select number from public.jobs where id = (select id from t where name = 'job1'))),
                 'make job only once');

-- A quote with no job type.
with x as (insert into public.money_quotes (customer_id, site_id, title)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), 'No type') returning id) insert into t (name, id) select 'notype', id from x;
insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
values ((select id from t where name = 'notype'), 'other', 'Price', 1, 50000);
select public.money_approve_quote((select id from t where name = 'notype'));
select public.money_record_quote_answer((select id from t where name = 'notype'), true, 'Sam', (select d from t where name = 'today'), 'email');
select throws_ok($$select public.money_make_job((select id from t where name = 'notype'))$$,
                 '23514', 'Pick a job type for this quote before making the job.', 'no job type: no job');

-- ---------------------------------------------------------------- copy to a new draft

select lives_ok($$insert into t (name, id) select 'copy', public.money_copy_quote((select id from t where name = 'q2'))$$,
                'a declined quote is copied into a new draft');
select is((select status from public.money_quotes where id = (select id from t where name = 'copy')), 'draft', 'the copy is a draft');
select is((select total_cents from public.money_quotes where id = (select id from t where name = 'copy')), 1000000, 'the copy has the lines');
select isnt((select number from public.money_quotes where id = (select id from t where name = 'copy')), (select n from t where name = 'q2'),
            'the copy has its own number');
select is((select status from public.money_quotes where id = (select id from t where name = 'q2')), 'declined', 'the old one stays as it was');

-- ---------------------------------------------------------------- change orders

select throws_ok($$insert into public.money_change_orders (job_id, title) values ((select id from t where name = 'donejob'), 'Late')$$,
                 '23514', format('Job %s is done. A change order can''t be added.', (select n from t where name = 'donejob')),
                 'no change order on a done job');
select lives_ok($$insert into public.money_change_orders (job_id, title, reason)
                  values ((select id from t where name = 'job1'), 'Mold found', 'Walls torn out')$$, 'a change order on an open job');
insert into t (name, id, n) select 'co1', id, number from public.money_change_orders where title = 'Mold found';
select is((select n from t where name = 'co1'), 1, 'its number is CO-1');
insert into public.money_quote_lines (change_order_id, kind, description, qty, unit_price_cents)
values ((select id from t where name = 'co1'), 'outside', 'Mold removal', 1, 320000);
insert into public.money_planned_work_orders (change_order_id, title, kind, position)
values ((select id from t where name = 'co1'), 'Mold removal', 'outside', 1),
       ((select id from t where name = 'co1'), 'Rebuild wall', 'ours', 2);
select lives_ok($$select public.money_approve_change_order((select id from t where name = 'co1'))$$, 'the change order is approved');
select throws_ok($$update public.money_change_orders set title = 'x' where id = (select id from t where name = 'co1')$$,
                 '23514', 'This change order was approved. Make a new one instead.', 'an approved change order can''t be changed');
select lives_ok($$select public.money_record_change_order_answer((select id from t where name = 'co1'), true, 'Sam Ortiz',
                  (select d from t where name = 'today'), 'signed')$$, 'the change order is accepted');
select is((select count(*)::int from public.money_planned_work_orders
           where change_order_id = (select id from t where name = 'co1') and work_order_id is not null), 2,
          'accepting it adds its 2 work orders to the job');
select is((select agreed_cents from public.money_job_agreed_v1 where job_id = (select id from t where name = 'job1')), 1500833 + 320000,
          'agreed total: the quote plus accepted change orders');
select is((select words from public.money_job_agreed_v1 where job_id = (select id from t where name = 'job1')),
          'Quoted $15,008.33 + CO-1 $3,200 = $18,208.33', 'agreed total in words');
select lives_ok($$insert into public.money_change_orders (job_id, title) values ((select id from t where name = 'job1'), 'Second')$$,
                'a second change order');
select is((select number from public.money_change_orders where title = 'Second'), 2, 'its number is CO-2');

-- ---------------------------------------------------------------- warning, not block

with x as (insert into public.money_quotes (customer_id, site_id, title, good_until)
  values ((select id from t where name = 'cust'), (select id from t where name = 'site'), 'Old quote',
          (select d - 1 from t where name = 'today')) returning id) insert into t (name, id) select 'old', id from x;
select is((select warning from public.money_quote_v1 where id = (select id from t where name = 'old')),
          format('Q-%s was good until %s.', (select number from public.money_quotes where id = (select id from t where name = 'old')),
                 to_char((select d - 1 from t where name = 'today'), 'YYYY-MM-DD')),
          'past its good-until date: a warning');
select lives_ok($$update public.money_quotes set notes = 'still works' where id = (select id from t where name = 'old')$$,
                'the warning never blocks');
update public.money_quotes set good_until = (select d from t where name = 'today') where id = (select id from t where name = 'old');
select is((select warning from public.money_quote_v1 where id = (select id from t where name = 'old')), null, 'good until today: no warning');
select is((select warning from public.money_quote_v1 where id = (select id from t where name = 'q1')), null, 'an accepted quote: no warning');

-- ---------------------------------------------------------------- Quotes required (admin only)

select ok(public.money_quotes_required(), 'Quotes required is on by default');
select throws_ok($$update public.money_settings set quotes_required = false where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                 '42501', 'Only an admin can change this.', 'office can''t change Quotes required');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$update public.money_settings set quotes_required = false where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                'admin changes Quotes required');
select ok(not public.money_quotes_required(), 'Quotes required now reads off');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select ok(not public.money_quotes_required(), 'a tech reads it too');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a tech on the job sees no quote

delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000003';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is((select count(*) from public.money_change_orders), 0::bigint, 'a tech sees no change orders');
select is((select count(*) from public.money_job_agreed_v1), 0::bigint, 'a tech sees no agreed totals');
select is((select count(*) from public.money_planned_work_orders), 0::bigint, 'a tech sees no expected work orders');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- another shop sees none of it

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, Other Shop
select is((select count(*) from public.money_quotes where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'another shop sees no Grand River quotes');
select is((select count(*) from public.money_change_orders where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'another shop sees no Grand River change orders');
select throws_ok($$select public.money_approve_quote((select id from t where name = 'empty'))$$,
                 '42501', 'That quote isn''t in this business.', 'another shop can''t approve it');
select throws_ok($$insert into public.money_change_orders (job_id, title) values ((select id from t where name = 'openjob'), 'x')$$,
                 '42501', 'This record belongs to another business.', 'another shop can''t add a change order to our job');
select pg_temp.sign_out();

-- Invoices don't change.
select is((select max(number) from public.money_invoices where client_id = 'd1000000-0000-4000-8000-000000000000'),
          (select n from t where name = 'invtop'), 'no invoice number changed');

select * from finish();
rollback;
