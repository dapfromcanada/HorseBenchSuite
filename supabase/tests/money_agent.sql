-- Audit D3 (Derek, 2026-12-24): "All changes AI makes need to be OK'd by us." Every money change
-- refuses a token with the agent mark, "A person has to do this.", unless it only writes a draft a
-- person approves (a quote or change order). Invoices, payments and settings: person.sql;
-- outside billing: billing_steps.sql and here. Priya (office), Marcus (tech). Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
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

create temp table t (name text primary key, id uuid, path text, n integer);
grant all on t to authenticated;

insert into public.money_settings (client_id, labour_rate_cents_per_h, currency, tax_name, tax_rate_percent,
                                   payment_terms_days, next_invoice_number)
values ('d1000000-0000-4000-8000-000000000000', 11000, 'CAD', 'HST', 13, 30, 2001)
on conflict (client_id) do nothing;

-- An accepted quote with its signed document, a draft quote, and a draft change order.
insert into public.money_quotes (client_id, title, status) values
  ('d1000000-0000-4000-8000-000000000000', 'D3 accepted', 'accepted'),
  ('d1000000-0000-4000-8000-000000000000', 'D3 draft', 'draft');
insert into t (name, id) select title, id from public.money_quotes where title like 'D3 %';
insert into public.money_change_orders (client_id, job_id, title)
select 'd1000000-0000-4000-8000-000000000000', j.id, 'D3 change' from public.jobs j
where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.status = 'open' order by j.number limit 1;
insert into t (name, id) select 'co', id from public.money_change_orders where title = 'D3 change';
insert into t (name, path)
select x, 'd1000000-0000-4000-8000-000000000000/' || (select id from t where name = 'D3 accepted') || '/' || gen_random_uuid() || '.pdf'
from unnest(array['signed', 'spare', 'upload', 'upload2']) x;
insert into storage.objects (bucket_id, name) select 'quote-documents', path from t where name in ('signed', 'spare');
insert into public.money_quote_documents (client_id, quote_id, file_name, storage_path)
select 'd1000000-0000-4000-8000-000000000000', (select id from t where name = 'D3 accepted'), 'signed.pdf', path
from t where name = 'signed';
insert into t (name, id) select 'doc', id from public.money_quote_documents where file_name = 'signed.pdf'
  and quote_id = (select id from t where name = 'D3 accepted');
insert into t (name, n) select 'next', next_quote_number from public.money_settings
  where client_id = 'd1000000-0000-4000-8000-000000000000';

-- ---------------------------------------------------------------- With the agent mark: refused

select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002');
select throws_ok($$delete from public.money_quote_documents where id = (select id from t where name = 'doc')$$,
                 '42501', 'A person has to do this.', 'agent: deleting an accepted quote''s document is refused');
select throws_ok($$update public.money_quote_documents set file_name = 'other.pdf' where id = (select id from t where name = 'doc')$$,
                 '42501', 'A person has to do this.', 'agent: renaming a document is refused');
select throws_ok($$insert into public.money_quote_documents (quote_id, file_name, storage_path)
                   select (select id from t where name = 'D3 accepted'), 'spare.pdf', path from t where name = 'spare'$$,
                 '42501', 'A person has to do this.', 'agent: adding a document is refused');
select throws_ok($$insert into storage.objects (bucket_id, name) select 'quote-documents', path from t where name = 'upload'$$,
                 '42501', null, 'agent: uploading a quote file is refused');
select throws_ok($$select public.money_take_quote_number('d1000000-0000-4000-8000-000000000000')$$,
                 '42501', 'A person has to do this.', 'agent: taking a quote number is refused');
select throws_ok($$delete from public.money_quotes where id = (select id from t where name = 'D3 draft')$$,
                 '42501', 'A person has to do this.', 'agent: deleting a draft quote is refused');
select throws_ok($$delete from public.money_change_orders where id = (select id from t where name = 'co')$$,
                 '42501', 'A person has to do this.', 'agent: deleting a draft change order is refused');
select throws_ok($$select public.money_approve_change_order((select id from t where name = 'co'))$$,
                 '42501', null, 'agent: approving a change order is refused');
select throws_ok($$select public.money_record_change_order_answer((select id from t where name = 'co'), true, 'Sam', current_date, 'signed')$$,
                 '42501', 'A person has to do this.', 'agent: recording a change order''s answer is refused');
select throws_ok($$select public.money_set_outside_billing(gen_random_uuid(), 'at_cost', null)$$,
                 '42501', 'A person has to do this.', 'agent: outside billing is refused');
select throws_ok($$select public.money_set_outside_cost(gen_random_uuid(), 100)$$,
                 '42501', 'A person has to do this.', 'agent: outside cost is refused');
select throws_ok($$select public.money_draft_progress(gen_random_uuid(), 100, null, null)$$,
                 '42501', 'A person has to do this.', 'agent: a progress invoice is refused');
select pg_temp.sign_out();

select is((select count(*)::integer from public.money_quote_documents where quote_id = (select id from t where name = 'D3 accepted')
           and file_name = 'signed.pdf'), 1, 'the accepted quote still has its one document, as it was');
select is((select next_quote_number from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'),
          (select n from t where name = 'next'), 'the agent used up no quote number');

-- ---------------------------------------------------------------- With the agent mark: a draft, for a person to approve

select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into public.money_quotes (title) values ('D3 agent draft')$$, 'agent: drafts a quote (it gets its number)');
select lives_ok($$update public.money_quotes set notes = 'By the assistant' where title = 'D3 agent draft'$$, 'agent: changes a draft');
select lives_ok($$insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents)
                  select id, 'labour', 'D3 line', 1, 100 from public.money_quotes where title = 'D3 agent draft'$$, 'agent: adds a line to a draft');
select lives_ok($$select public.money_copy_quote((select id from t where name = 'D3 accepted'))$$, 'agent: copies a quote to a new draft');
select pg_temp.sign_out();
select is((select count(*)::integer from public.money_quotes where title in ('D3 agent draft') and status <> 'draft'), 0,
          'what the agent wrote is only a draft');

-- ---------------------------------------------------------------- The same person, not an agent: as before

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into storage.objects (bucket_id, name) select 'quote-documents', path from t where name = 'upload2'$$,
                'person: uploads a quote file');
select lives_ok($$insert into public.money_quote_documents (quote_id, file_name, storage_path)
                  select (select id from t where name = 'D3 accepted'), 'spare.pdf', path from t where name = 'spare'$$,
                'person: adds a document');
select lives_ok($$update public.money_quote_documents set file_name = 'renamed.pdf' where file_name = 'spare.pdf'$$, 'person: renames a document');
select lives_ok($$delete from public.money_quote_documents where id = (select id from t where name = 'doc')$$, 'person: deletes a document');
select lives_ok($$delete from public.money_quotes where id = (select id from t where name = 'D3 draft')$$, 'person: deletes a draft quote');
select lives_ok($$delete from public.money_change_orders where id = (select id from t where name = 'co')$$, 'person: deletes a draft change order');
select pg_temp.sign_out();
select is((select count(*)::integer from public.money_quote_documents where id = (select id from t where name = 'doc'))
          + (select count(*)::integer from public.money_quotes where id = (select id from t where name = 'D3 draft'))
          + (select count(*)::integer from public.money_change_orders where id = (select id from t where name = 'co')), 0,
          'person: all three are gone');

-- Someone without `quotes` still hears that first, agent or not.
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000003');   -- Marcus, tech
select throws_ok($$select public.money_take_quote_number('d1000000-0000-4000-8000-000000000000')$$,
                 '42501', 'You can''t work on quotes. Ask an admin to turn it on for you.', 'tech''s agent: the quotes rule comes first');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Nothing new slips in unchecked
-- Every money function the app can call that may change data. A new one fails here until someone
-- decides whether it needs a person, and tests it above or in person.sql.
select set_eq($$select p.proname::text from pg_proc p
                where p.pronamespace = 'public'::regnamespace and p.proname like 'money\_%' and p.provolatile = 'v'
                  and has_function_privilege('authenticated', p.oid, 'execute')$$,
              array['money_draft_from_job', 'money_draft_deposit', 'money_draft_progress', 'money_add_line', 'money_change_line',
                    'money_remove_line', 'money_approve', 'money_void', 'money_record_payment', 'money_set_outside_billing',
                    'money_set_outside_cost', 'money_approve_quote', 'money_approve_change_order', 'money_record_quote_answer',
                    'money_record_change_order_answer', 'money_make_job', 'money_copy_quote', 'money_save_quote',
                    'money_take_quote_number'],
              'every money function the app can call that changes data is on the checked list');

select * from finish();
rollback;
