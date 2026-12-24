-- Audit rows follow the permissions of the table they came from (outside audit 2026-12-24, D2).
--
-- An office person with billing, quotes, see_cost, see_sale_prices and vendors turned off read all of
-- it in audit_log, which went by role. Now a row needs what its table needs, a row holding a cost or
-- a sale price needs that permission too, a table nobody has listed is for admins only, and a
-- vendor's account number is never kept or shown.
--
-- Uses the seed (Grand River: Dana admin, Priya office, Tom tech; Other Shop: Olive admin), whose
-- loading wrote audit rows for both shops. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
create function pg_temp.dana() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.gr() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000000'::uuid $$;

-- How many audit rows of these tables this person reads.
create function pg_temp.reads(uid uuid, variadic tables text[]) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.sign_in(uid);
  select count(*) into n from public.audit_log where table_name = any(tables);
  perform pg_temp.sign_out();
  return n;
end $$;
-- How many there are at Grand River.
create function pg_temp.there(variadic tables text[]) returns bigint language sql as $$
  select count(*) from public.audit_log where client_id = pg_temp.gr() and table_name = any(tables)
$$;
-- Dana sets one of Priya's switches (null: back to the default).
create function pg_temp.switch(perm text, is_on boolean) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(pg_temp.dana());
  perform public.foundation_set_person_permission(pg_temp.priya(), perm, is_on);
  perform pg_temp.sign_out();
end $$;

-- What each permission covers.
create temp table covers (perm text, tables text[]);
insert into covers values
  ('billing', array['money_invoices', 'money_invoice_lines', 'money_payments', 'money_outside_billing', 'money_outside_costs']),
  ('quotes', array['money_quotes', 'money_quote_lines', 'money_change_orders', 'money_quote_documents', 'money_planned_work_orders']),
  ('see_cost', array['inventory_items', 'work_order_vendor_costs', 'money_outside_costs', 'job_permits']),
  ('see_sale_prices', array['inventory_items']),
  ('vendors', array['vendors']),
  ('see_others_time', array['job_time_entries']);

-- ================================================================ 1. the rows are there, and read by default

select cmp_ok(pg_temp.there(variadic array[t]), '>', 0::bigint, 'Grand River has audit rows for ' || t)
from (select distinct unnest(tables) t from covers) x order by t;

select is(pg_temp.reads(pg_temp.priya(), variadic tables), pg_temp.there(variadic tables),
          'nothing switched off: Priya (office) reads every ' || perm || ' audit row')
from covers order by perm;

-- ================================================================ 2. each switch by itself

create function pg_temp.with_off(perm text, variadic tables text[]) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.switch(perm, false);
  n := pg_temp.reads(pg_temp.priya(), variadic tables);
  perform pg_temp.switch(perm, null);
  return n;
end $$;
select is(pg_temp.with_off(perm, variadic tables), 0::bigint, perm || ' off, alone: Priya reads none of its audit rows')
from covers order by perm;
select is(pg_temp.with_off('billing', 'money_quotes'), pg_temp.there('money_quotes'),
          'billing off leaves the quote audit rows');
select is(pg_temp.with_off('quotes', 'money_invoices'), pg_temp.there('money_invoices'),
          'quotes off leaves the invoice audit rows');

-- Permits and work order documents: jobs or schedule, as on the tables.
select pg_temp.switch('jobs', false);
select is(pg_temp.reads(pg_temp.priya(), 'job_permits', 'job_permit_work_orders', 'work_order_documents'),
          pg_temp.there('job_permits', 'job_permit_work_orders', 'work_order_documents'),
          'jobs off, schedule on: permits and work order documents are still read');
select pg_temp.switch('schedule', false);
select is(pg_temp.reads(pg_temp.priya(), 'job_permits', 'job_permit_work_orders', 'work_order_documents'), 0::bigint,
          'jobs and schedule off: none of them');
select pg_temp.switch('jobs', null);
select pg_temp.switch('schedule', null);

-- ================================================================ 3. the finding: all of them off

select pg_temp.switch(perm, false) from covers;
select is(pg_temp.reads(pg_temp.priya(), variadic tables), 0::bigint, 'all off: Priya reads 0 ' || perm || ' audit rows')
from covers order by perm;

select pg_temp.sign_in(pg_temp.priya());
select is((select count(*) from public.audit_log
           where changes::text ~ '"(cost_cents|actual_cost_cents|price_cents|unit_price_cents|amount_cents|total_cents)": [0-9]'),
          0::bigint, 'all off: no audit row Priya reads, of any table, holds a cost, price, amount or total');
select ok((select count(*) from public.audit_log where table_name = 'jobs') > 0
          and (select count(*) from public.audit_log where table_name = 'customers') > 0,
          'all off: Priya still reads the job and customer audit rows');
select pg_temp.sign_out();

select is(pg_temp.reads(pg_temp.dana(), variadic tables), pg_temp.there(variadic tables),
          'Dana (admin) still reads every ' || perm || ' audit row')
from covers order by perm;
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000005', variadic tables), 0::bigint,
          'Tom (tech) still reads no ' || perm || ' audit row')
from covers order by perm;
select pg_temp.switch(perm, null) from covers;

-- A tech given the switches still reads no audit rows: the log is for admins and office.
select pg_temp.sign_in(pg_temp.dana());
select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000005', 'billing', true);
select pg_temp.sign_out();
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000005', 'money_invoices'), 0::bigint,
          'Tom with billing on still reads no invoice audit rows');

-- ================================================================ 4. a vendor's account number: never

select ok(exists (select 1 from public.vendors where client_id = pg_temp.gr() and account_number is not null),
          'seed: Grand River has a vendor with an account number');
select is((select count(*) from public.audit_log a join public.vendors v on v.id::text = a.row_id
           where a.table_name = 'vendors' and v.account_number is not null
             and position(v.account_number in a.changes::text) > 0),
          0::bigint, 'no vendor audit row holds the account number');

insert into public.vendors (id, client_id, name, kind, account_number)
values ('75d20000-0000-4000-8000-000000000001', pg_temp.gr(), 'Audit Test Vendor', 'other', 'ACCT-SECRET-1');
update public.vendors set account_number = 'ACCT-SECRET-2' where id = '75d20000-0000-4000-8000-000000000001';
update public.vendors set phone = '519-555-0199' where id = '75d20000-0000-4000-8000-000000000001';
update public.vendors set account_number = null where id = '75d20000-0000-4000-8000-000000000001';
select results_eq(
  $$select action, changes -> 'old' ->> 'account_number', changes -> 'new' ->> 'account_number'
    from public.audit_log where table_name = 'vendors' and row_id = '75d20000-0000-4000-8000-000000000001' order by id$$,
  $$values ('insert', null, '(hidden)'), ('update', '(hidden)', '(hidden, changed)'),
           ('update', '(hidden)', '(hidden)'), ('update', '(hidden)', null)$$,
  'the log says an account number was set, changed or cleared, never what it is');
select is((select account_number from public.vendors where id = '75d20000-0000-4000-8000-000000000001'), null,
          'the vendor''s own row is saved as asked');

-- A row written before this rule may hold one. The log can't be changed, so no app user reads it.
insert into public.audit_log (client_id, table_name, row_id, action, changes)
values (pg_temp.gr(), 'vendors', 'old-row', 'insert', '{"old": null, "new": {"name": "Old", "account_number": "ACCT-OLD"}}'),
       (pg_temp.gr(), 'vendors', 'old-row', 'delete', '{"old": {"name": "Old", "account_number": "ACCT-OLD"}, "new": null}');
select pg_temp.sign_in(pg_temp.dana());
select is((select count(*) from public.audit_log where row_id = 'old-row'), 0::bigint,
          'an older audit row that holds an account number is read by no one, Dana included');
select is((select count(*) from public.audit_log where changes::text like '%ACCT-%'), 0::bigint,
          'Dana reads no account number anywhere in the log');
select pg_temp.sign_out();

-- ================================================================ 5. a table nobody has listed

insert into public.audit_log (client_id, table_name, row_id, action, changes)
values (pg_temp.gr(), 'zz_not_listed', '1', 'insert', '{"old": null, "new": {"id": 1}}');
select is(pg_temp.reads(pg_temp.priya(), 'zz_not_listed'), 0::bigint, 'a table with no rule: the office reads none');
select is(pg_temp.reads(pg_temp.dana(), 'zz_not_listed'), 1::bigint, 'a table with no rule: the admin reads it');

select is_empty(
  $$select c.relname from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_proc f on f.oid = t.tgfoid
    where f.proname = 'foundation_audit' and c.relnamespace = 'public'::regnamespace and not t.tgisinternal
      and public.foundation_audit_rule(c.relname) is null$$,
  'every audited table has a rule (a new one must be added to foundation_audit_rule)');

-- ================================================================ 6. the wall still holds

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from public.audit_log where client_id = pg_temp.gr()), 0::bigint,
          'Olive (Other Shop admin) reads none of Grand River''s audit rows');
select pg_temp.sign_out();

select * from finish();
rollback;
