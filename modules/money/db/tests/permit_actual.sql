-- Audit D6 (2026-12-24): a permit's cost only with see_cost. money_quoted_vs_actual_v1 reads it from
-- jobs' job_permit_costs, and shows the permit actual only with see_cost, like the outside one.
-- Priya (office): see_cost on, then off. Olive: Other Shop. Rolled back.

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

-- Two jobs from quotes: one quoted $100.00 of permits with three permits ($185.00, $15.00 and one
-- with no cost yet), one with no permits.
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, d, 'open'
from (select * from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1) j,
     unnest(array['D6 permits', 'D6 none']) d;
insert into t (name, id) select description, id from public.jobs where description in ('D6 permits', 'D6 none');
insert into public.money_quotes (client_id, title, status, job_id)
select 'd1000000-0000-4000-8000-000000000000', name, 'accepted', id from t;
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select q.client_id, q.id, 'permit', 'Building permit', 1, 10000 from public.money_quotes q where q.title = 'D6 permits';
insert into public.job_permits (client_id, job_id, kind, status)
select 'd1000000-0000-4000-8000-000000000000', (select id from t where name = 'D6 permits'), k, 'approved'
from unnest(array['Building', 'Crane', 'Electrical']) k;
insert into public.job_permit_costs (permit_id, client_id, cost_cents)
select p.id, p.client_id, case p.kind when 'Building' then 18500 else 1500 end from public.job_permits p
where p.job_id = (select id from t where name = 'D6 permits') and p.kind in ('Building', 'Crane');

-- see_cost on
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(public.foundation_caller_can('see_cost') and public.foundation_caller_can('quotes'), 'Priya has quotes and see_cost');
select results_eq($$select quoted_cents, actual_cents, actual_cost_cents, difference_cents from public.money_quoted_vs_actual_v1
                    where job_id = (select id from t where name = 'D6 permits') and kind = 'permit'$$,
                  $$values (10000, 20000, 20000, 10000)$$, 'see_cost on: the permit actual is the sum of the permits'' costs');
select is((select actual_cents from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'D6 none') and kind = 'permit'), 0,
          'see_cost on: a job with no permits shows 0');
select pg_temp.sign_out();

-- see_cost off
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'see_cost', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select quoted_cents, actual_cents, actual_cost_cents, difference_cents from public.money_quoted_vs_actual_v1
                    where job_id = (select id from t where name = 'D6 permits') and kind = 'permit'$$,
                  $$values (10000, null::integer, null::integer, null::integer)$$,
                  'see_cost off: the quoted price stays, no permit actual, cost or difference');
select is((select actual_cents from public.money_quoted_vs_actual_v1
           where job_id = (select id from t where name = 'D6 none') and kind = 'permit'), null,
          'see_cost off: blank too with no permits (never a 0 that looks like an answer)');
select pg_temp.sign_out();

-- Another business sees none of it.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*)::integer from public.money_quoted_vs_actual_v1 where job_id in (select id from t)), 0,
          'Other Shop sees no row of Grand River''s jobs');
select pg_temp.sign_out();

select * from finish();
rollback;
