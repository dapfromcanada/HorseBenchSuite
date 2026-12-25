-- Overseer, 2026-12-24: the Job page's agreed total never says "Quoted $0" for a time and materials
-- quote. It needs only an hourly rate, so with no lines its total is 0 and nothing was quoted at $0.
-- Then the words give the estimate, or "Time and materials" with none. Priya (office). Rolled back.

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
create function pg_temp.agreed(job text) returns table (cents integer, words text) language sql as $$
  select agreed_cents, words from public.money_job_agreed_v1 where job_id = (select id from t where name = job) $$;

-- Five jobs from quotes: made as drafts, given their lines, then accepted (a total is kept while it's a draft).
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, d, 'open'
from (select * from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1) j,
     unnest(array['Words set price', 'Words estimate', 'Words rate only', 'Words estimate and CO', 'Words rate and CO']) d;
insert into t (name, id) select description, id from public.jobs where description like 'Words %';
insert into public.money_quotes (client_id, title, style, hourly_rate_cents, estimate_cents)
select 'd1000000-0000-4000-8000-000000000000', name,
       case name when 'Words set price' then 'one_line' else 'time_and_materials' end, 12000,
       case when name like 'Words estimate%' then 333300 end from t;
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select client_id, id, 'other', 'Price', 1, 132000 from public.money_quotes where title = 'Words set price';
update public.money_quotes q set status = 'accepted', job_id = t.id from t where q.title = t.name;
insert into public.money_change_orders (client_id, job_id, title)
select 'd1000000-0000-4000-8000-000000000000', id, name from t where name like '%and CO';
insert into public.money_quote_lines (client_id, change_order_id, kind, description, qty, unit_price_cents)
select client_id, id, 'other', 'Extra', 1, 50000 from public.money_change_orders where title like 'Words %and CO';
update public.money_change_orders set status = 'accepted' where title like 'Words %and CO';

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select * from pg_temp.agreed('Words set price')$$, $$values (132000, 'Quoted $1,320')$$,
                  'a set price: as before');
select results_eq($$select * from pg_temp.agreed('Words estimate')$$, $$values (null::integer, 'Estimate $3,333')$$,
                  'time and materials: the estimate, not "Quoted $0"');
select results_eq($$select * from pg_temp.agreed('Words rate only')$$, $$values (null::integer, 'Time and materials')$$,
                  'time and materials with no estimate: no dollars at all');
select results_eq($$select * from pg_temp.agreed('Words estimate and CO')$$,
                  $$values (null::integer, 'Estimate $3,333 + CO-1 $500 = $3,833')$$, 'the estimate and a change order');
select results_eq($$select * from pg_temp.agreed('Words rate and CO')$$,
                  $$values (null::integer, 'Time and materials + CO-1 $500')$$, 'no estimate and a change order: no sum');
select pg_temp.sign_out();

select * from finish();
rollback;
