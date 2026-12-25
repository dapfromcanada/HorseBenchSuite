-- Overseer, 2026-12-24 (DECISIONS): what Quoted vs actual needs on a time and materials job. The view
-- says whether the quote is time and materials, and its estimate with accepted change orders (the same
-- number as money_job_billing_v1), so the screen never shows $0.00 as quoted. Priya (office). Rolled back.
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

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;
create function pg_temp.facts(job text) returns table (tm boolean, estimate integer, rows bigint) language sql as $$
  select time_and_materials, estimate_cents, count(*) from public.money_quoted_vs_actual_v1
  where job_id = (select id from t where name = job) group by 1, 2 $$;

-- Made as drafts, given their lines, then accepted (a total is kept while it's a draft).
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, d, 'open'
from (select * from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1) j,
     unnest(array['TM set price', 'TM estimate', 'TM rate only', 'TM zero estimate', 'TM estimate and CO', 'TM rate and CO',
                  'TM estimate and lines']) d;
insert into t (name, id) select description, id from public.jobs where description like 'TM %';
insert into public.money_quotes (client_id, title, style, hourly_rate_cents, estimate_cents)
select 'd1000000-0000-4000-8000-000000000000', name,
       case name when 'TM set price' then 'one_line' else 'time_and_materials' end, 12000,
       case when name like 'TM estimate%' then 333300 when name = 'TM zero estimate' then 0 end from t;
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select client_id, id, 'other', 'Price', 1, 132000 from public.money_quotes where title in ('TM set price', 'TM estimate and lines');
update public.money_quotes q set status = 'accepted', job_id = t.id from t where q.title = t.name;
insert into public.money_change_orders (client_id, job_id, title)
select 'd1000000-0000-4000-8000-000000000000', id, name from t where name like '%and CO';
insert into public.money_quote_lines (client_id, change_order_id, kind, description, qty, unit_price_cents)
select client_id, id, 'other', 'Extra', 1, 50000 from public.money_change_orders where title like 'TM %and CO';
update public.money_change_orders set status = 'accepted' where title like 'TM %and CO';

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select * from pg_temp.facts('TM set price')$$, $$values (false, null::integer, 5::bigint)$$,
                  'a set price: not time and materials, no estimate');
select results_eq($$select * from pg_temp.facts('TM estimate')$$, $$values (true, 333300, 5::bigint)$$, 'the estimate, on every row');
select results_eq($$select * from pg_temp.facts('TM rate only')$$, $$values (true, null::integer, 5::bigint)$$, 'no estimate: blank');
select results_eq($$select * from pg_temp.facts('TM zero estimate')$$, $$values (true, null::integer, 5::bigint)$$,
                  'an estimate of $0 is no estimate');
select results_eq($$select * from pg_temp.facts('TM estimate and CO')$$, $$values (true, 383300, 5::bigint)$$,
                  'the estimate and an accepted change order');
select results_eq($$select * from pg_temp.facts('TM rate and CO')$$, $$values (true, null::integer, 5::bigint)$$,
                  'a change order alone makes no estimate');
select results_eq($$select * from pg_temp.facts('TM estimate and lines')$$, $$values (true, 333300, 5::bigint)$$,
                  'the estimate, even with lines');
select results_eq(
  $$select distinct v.job_id, v.estimate_cents from public.money_quoted_vs_actual_v1 v join t on t.id = v.job_id
    where t.name <> 'TM zero estimate' order by 1$$,
  $$select b.job_id, b.estimate_cents from public.money_job_billing_v1 b join t on t.id = b.job_id
    where t.name <> 'TM zero estimate' order by 1$$, 'the same estimate as the Billing tab');
select pg_temp.sign_out();

select * from finish();
rollback;