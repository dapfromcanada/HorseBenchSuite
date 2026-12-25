-- Overseer, 2026-12-24: Quoted vs actual never shows $0.00 for material whose prices the person can't
-- read. inventory leaves a used part's price blank without see_sale_prices, and the view made that 0.
-- Without it the material actual and difference are blank; the parts' cost follows see_cost, as before.
-- Priya (office). Rolled back.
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
create function pg_temp.switch(what text, turned_on boolean) returns void language plpgsql as $$
begin
  delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002' and permission = what;
  insert into public.person_permissions (client_id, user_id, permission, is_on)
  values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', what, turned_on);
end $$;

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;
create function pg_temp.qva(job text, row_kind text)
returns table (quoted integer, actual integer, cost integer, difference integer, hours numeric) language sql as $$
  select quoted_cents, actual_cents, actual_cost_cents, difference_cents, actual_hours from public.money_quoted_vs_actual_v1
  where job_id = (select id from t where name = job) and kind = row_kind $$;
-- A job quoted $250.00 of material, with 2 brackets used at $150.00 each (they cost $100.00 each).
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Hidden material', 'open'
from public.jobs j where j.client_id = 'd1000000-0000-4000-8000-000000000000' order by j.number limit 1;
insert into t (name, id) select 'job', id from public.jobs where description = 'Hidden material';
insert into public.money_quotes (client_id, title, status, job_id)
select 'd1000000-0000-4000-8000-000000000000', 'Hidden material', 'accepted', id from t where name = 'job';
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select q.client_id, q.id, 'material', 'Brackets', 1, 25000 from public.money_quotes q where q.title = 'Hidden material';
insert into public.inventory_items (client_id, part_number, name, cost_cents, price_cents)
values ('d1000000-0000-4000-8000-000000000000', 'QVA-BRACKET', 'Test bracket', 10000, 15000);
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, price_cents)
select i.client_id, i.id, 'use', 2, (select l.id from public.inventory_locations l where l.client_id = i.client_id and not l.archived order by l.name limit 1),
       (select id from t where name = 'job'), 15000
from public.inventory_items i where i.part_number = 'QVA-BRACKET';

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select quoted, actual, cost, difference from pg_temp.qva('job', 'material')$$,
                  $$values (25000, 30000, 20000, 5000)$$, 'see_sale_prices on: the parts at their prices, and their cost');
select pg_temp.sign_out();

select pg_temp.switch('see_sale_prices', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(public.foundation_caller_can('quotes') and public.foundation_caller_can('see_cost')
          and not public.foundation_caller_can('see_sale_prices'), 'Priya has quotes and see_cost, not see_sale_prices');
select results_eq($$select quoted, actual, cost, difference from pg_temp.qva('job', 'material')$$,
                  $$values (25000, null::integer, 20000, null::integer)$$,
                  'see_sale_prices off: the actual and difference are blank, not $0.00; the quoted price and the cost stay');
select pg_temp.sign_out();

select * from finish();
rollback;
