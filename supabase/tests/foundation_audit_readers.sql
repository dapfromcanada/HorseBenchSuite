-- Who reads the audit log (overseer and inventory, 2026-12-10; Derek's part-price rule).
--
-- audit_log keeps the old and new values of every audited row: part costs and prices, invoice
-- totals, payments. So only admins and office read it; a tech reads no audit rows at all, and
-- nobody reads another business's. Uses the seed (Grand River: Dana admin, Priya office, Marcus
-- and Tom tech; Other Shop: Olive admin, Otto tech), whose loading wrote audit rows for both shops.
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

-- ---------------------------------------------------------------- the rows are there to hide

select ok(exists (select 1 from public.audit_log where client_id = 'd1000000-0000-4000-8000-000000000000'
                  and table_name = 'inventory_items'),
          'Grand River has audit rows for inventory_items (part costs and prices)');
select ok(exists (select 1 from public.audit_log where client_id = 'd1000000-0000-4000-8000-000000000000'
                  and table_name = 'money_invoices'),
          'Grand River has audit rows for money_invoices (invoice totals)');
select ok(exists (select 1 from public.audit_log where client_id = 'd1000000-0000-4000-8000-000000000000'
                  and table_name = 'money_payments'),
          'Grand River has audit rows for money_payments');
select ok(exists (select 1 from public.audit_log where client_id = 'd2000000-0000-4000-8000-000000000000'),
          'Other Shop has audit rows');

-- ---------------------------------------------------------------- techs read none

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.audit_log), 0::bigint, 'Tom (Grand River tech) reads no audit rows');
select is((select count(*) from public.audit_log
           where table_name in ('inventory_items', 'inventory_moves', 'money_invoices',
                                'money_invoice_lines', 'money_payments', 'money_settings')),
          0::bigint, 'Tom reads no part-price or money audit rows');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select is((select count(*) from public.audit_log), 0::bigint, 'Marcus (Grand River tech) reads no audit rows');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select is((select count(*) from public.audit_log), 0::bigint, 'Otto (Other Shop tech) reads no audit rows');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- admin and office read their own

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok((select count(*) from public.audit_log where table_name = 'inventory_items') > 0
          and (select count(*) from public.audit_log where table_name = 'money_invoices') > 0,
          'Priya (Grand River office) reads Grand River''s part and invoice audit rows');
select is((select count(*) from public.audit_log where client_id <> 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'Priya reads no other business''s audit rows');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select ok((select count(*) from public.audit_log where table_name = 'money_payments') > 0,
          'Dana (Grand River admin) reads Grand River''s audit rows');
select is((select count(*) from public.audit_log where client_id <> 'd1000000-0000-4000-8000-000000000000'),
          0::bigint, 'Dana reads no other business''s audit rows');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select ok((select count(*) from public.audit_log) > 0, 'Olive (Other Shop admin) reads her own audit rows');
select is((select count(*) from public.audit_log where client_id <> 'd2000000-0000-4000-8000-000000000000'),
          0::bigint, 'Olive reads none of Grand River''s audit rows');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the role is read from the request

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(public.foundation_current_role(), 'tech', 'foundation_current_role(): Tom is a tech');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is(public.foundation_current_role(), 'office', 'foundation_current_role(): Priya is office');
select pg_temp.sign_out();
select is(public.foundation_current_role(), null, 'foundation_current_role(): nobody signed in, no role');

select * from finish();
rollback;
