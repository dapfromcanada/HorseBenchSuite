-- A person makes every money change (outside audit C2; Derek 2026-12-12; foundation SPEC
-- "A person approves"; contract §5). For each change in money's row (settings, draft, lines,
-- delete draft, approve, void, payments): Priya (office) with the agent mark (hbs_agent, top level
-- or in app_metadata) is refused with "A person has to do this."; without it, it works as today.
-- Approving keeps its own refusal, "A person has to approve this invoice." (rules.sql).
-- Reading stays allowed with the mark. A tech's agent still gets the office refusal first.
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

-- The same person, carrying the agent mark: where = 'top' (hbs_agent: true) or 'app_metadata'.
create function pg_temp.sign_in_agent(uid uuid, mark text default 'top') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     (case when mark = 'top'
                           then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
                           else json_build_object('sub', uid, 'role', 'authenticated',
                                                  'app_metadata', json_build_object('hbs_agent', true)) end)::text,
                     true);
  execute 'set local role authenticated';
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
  select client, j.customer_id, j.site_id, j.job_type_id, 'Money person job', 'done', current_date, minutes
  from public.jobs j where j.client_id = client order by j.number limit 1
  returning id into made;
  return made;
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
insert into t (name, id) values
  ('j1', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 60)),
  ('j2', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 90)),
  ('j3', pg_temp.done_job('d1000000-0000-4000-8000-000000000000', 30));

-- Priya, as a person, drafts from j1 and adds a line: the things the agent will try to change.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into t (name, id) select 'draft', public.money_draft_from_job((select id from t where name = 'j1'));
insert into t (name, id) select 'line', public.money_add_line((select id from t where name = 'draft'),
                                                               'other', 'Shop supplies', 1, 1500, null);
select pg_temp.sign_out();

-- An approved invoice with something still owing (approved by Priya, a person).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
insert into t (name, id) select 'owing', public.money_draft_from_job((select id from t where name = 'j2'));
select public.money_approve((select id from t where name = 'owing'));
select pg_temp.sign_out();

-- ---------------------------------------------------------------- With the agent mark: refused

select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002');   -- Priya's token, marked

select throws_ok($$select public.money_draft_from_job((select id from t where name = 'j3'))$$,
                 '42501', 'A person has to do this.', 'agent: drafting from a job is refused');
select throws_ok($$select public.money_add_line((select id from t where name = 'draft'), 'other', 'Rags', 1, 500, null)$$,
                 '42501', 'A person has to do this.', 'agent: adding a line is refused');
select throws_ok($$select public.money_change_line((select id from t where name = 'line'), 'other', 'Shop supplies', 2, 1500, null)$$,
                 '42501', 'A person has to do this.', 'agent: changing a line is refused');
select throws_ok($$select public.money_remove_line((select id from t where name = 'line'))$$,
                 '42501', 'A person has to do this.', 'agent: removing a line is refused');
select throws_ok($$delete from public.money_invoices where id = (select id from t where name = 'draft')$$,
                 '42501', 'A person has to do this.', 'agent: deleting a draft is refused');
select throws_ok($$update public.money_settings set payment_terms_days = 15
                   where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                 '42501', 'A person has to do this.', 'agent: changing money settings is refused');
select throws_ok($$insert into public.money_settings (client_id, labour_rate_cents_per_h)
                   values ('d1000000-0000-4000-8000-000000000000', 1)$$,
                 '42501', 'A person has to do this.', 'agent: adding money settings is refused');
select throws_ok($$select public.money_approve((select id from t where name = 'draft'))$$,
                 '42501', 'A person has to approve this invoice.', 'agent: approving is refused');
select throws_ok($$select public.money_record_payment((select id from t where name = 'owing'), 1000, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '42501', 'A person has to do this.', 'agent: recording a payment is refused');
select throws_ok($$select public.money_void((select id from t where name = 'owing'), 'Wrong customer')$$,
                 '42501', 'A person has to do this.', 'agent: voiding is refused');

-- Reading is still allowed.
select is((select count(*) from public.money_invoice_v1 where id = (select id from t where name = 'draft')), 1::bigint,
          'agent: still reads the draft');

select pg_temp.sign_out();

-- The mark in app_metadata counts the same.
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000002', 'app_metadata');
select throws_ok($$select public.money_add_line((select id from t where name = 'draft'), 'other', 'Rags', 1, 500, null)$$,
                 '42501', 'A person has to do this.', 'agent (app_metadata): adding a line is refused');
select throws_ok($$select public.money_record_payment((select id from t where name = 'owing'), 1000, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                 '42501', 'A person has to do this.', 'agent (app_metadata): recording a payment is refused');
select throws_ok($$update public.money_settings set payment_terms_days = 15
                   where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                 '42501', 'A person has to do this.', 'agent (app_metadata): changing money settings is refused');
select pg_temp.sign_out();

-- Dana (Admin) with the mark: refused too.
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select public.money_void((select id from t where name = 'owing'), 'Wrong customer')$$,
                 '42501', 'A person has to do this.', 'Admin''s agent: voiding is refused');
select pg_temp.sign_out();

-- A tech's agent is told the office rule first, as before.
select pg_temp.sign_in_agent('d1000000-0000-4000-8000-000000000003');   -- Marcus, tech
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'j3'))$$,
                 '42501', 'Only the office can see invoices.', 'tech''s agent: the office rule comes first');
select pg_temp.sign_out();

-- Nothing the agent tried was kept.
select is((select count(*) from public.money_invoices where job_id = (select id from t where name = 'j3')), 0::bigint,
          'no draft was made for j3');
select is((select qty from public.money_invoice_lines where id = (select id from t where name = 'line')), 1::numeric,
          'the line is unchanged');
select is((select count(*) from public.money_payments where invoice_id = (select id from t where name = 'owing')), 0::bigint,
          'no payment was recorded');
select is((select status from public.money_invoices where id = (select id from t where name = 'owing')), 'approved',
          'the invoice was not voided');

-- ---------------------------------------------------------------- Without the mark: works as today

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, a person

select lives_ok($$select public.money_add_line((select id from t where name = 'draft'), 'other', 'Rags', 1, 500, null)$$,
                'person: adds a line');
select lives_ok($$select public.money_change_line((select id from t where name = 'line'), 'other', 'Shop supplies', 2, 1500, null)$$,
                'person: changes a line');
select lives_ok($$select public.money_remove_line((select id from t where name = 'line'))$$,
                'person: removes a line');
select lives_ok($$update public.money_settings set payment_terms_days = 15
                  where client_id = 'd1000000-0000-4000-8000-000000000000'$$,
                'person: changes money settings');
select is((select payment_terms_days from public.money_settings where client_id = 'd1000000-0000-4000-8000-000000000000'), 15,
          'person: the settings change was kept');
select lives_ok($$select public.money_record_payment((select id from t where name = 'owing'), 1000, public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'cash', null)$$,
                'person: records a payment');
select lives_ok($$select public.money_approve((select id from t where name = 'draft'))$$,
                'person: approves a draft');
-- X1 (Derek 2026-12-18): 'owing' now has a payment, so the person voids the unpaid one.
select lives_ok($$select public.money_void((select id from t where name = 'draft'), 'Wrong customer')$$,
                'person: voids an invoice');
select lives_ok($$insert into t (name, id) select 'draft3', public.money_draft_from_job((select id from t where name = 'j3'))$$,
                'person: drafts from a job');
select lives_ok($$delete from public.money_invoices where id = (select id from t where name = 'draft3')$$,
                'person: deletes a draft');
select is((select count(*) from public.money_invoices where id = (select id from t where name = 'draft3')), 0::bigint,
          'person: the draft is gone');

select pg_temp.sign_out();

select * from finish();
rollback;
