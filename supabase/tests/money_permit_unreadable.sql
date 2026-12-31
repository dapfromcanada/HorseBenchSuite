-- Overseer, 2026-12-24 (after audit D6): jobs lets a caller read a permit with 'jobs' or 'schedule', or
-- by being on a work order the permit covers. Quoted vs actual must not show a sum of only the permits
-- the caller reads ($0.00, or part of the cost): without 'jobs' and 'schedule' the permit actual is
-- blank, as without see_cost. Priya (office) with the two switched off. Rolled back.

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
create function pg_temp.permit_row(job text)
returns table (quoted integer, actual integer, cost integer, difference integer) language sql as $$
  select quoted_cents, actual_cents, actual_cost_cents, difference_cents from public.money_quoted_vs_actual_v1
  where job_id = (select id from t where name = job) and kind = 'permit' $$;

-- Two jobs from quotes: one quoted $100.00 of permits, with a Building permit ($185.00) and a Crane
-- permit ($15.00, covering the job's work order); one with no permits.
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, d, 'open'
from (select * from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1) j,
     unnest(array['Hidden permits', 'Hidden none']) d;
insert into t (name, id) select description, id from public.jobs where description in ('Hidden permits', 'Hidden none');
insert into public.money_quotes (client_id, title, status, job_id)
select 'd1000000-0000-4000-8000-000000000000', name, 'accepted', id from t;
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select q.client_id, q.id, 'permit', 'Building permit', 1, 10000 from public.money_quotes q where q.title = 'Hidden permits';
insert into public.job_permits (client_id, job_id, kind, status)
select 'd1000000-0000-4000-8000-000000000000', (select id from t where name = 'Hidden permits'), k, 'approved'
from unnest(array['Building', 'Crane']) k;
insert into public.job_permit_costs (permit_id, client_id, cost_cents)
select p.id, p.client_id, case p.kind when 'Building' then 18500 else 1500 end from public.job_permits p
where p.job_id = (select id from t where name = 'Hidden permits');
insert into public.job_permit_work_orders (client_id, permit_id, work_order_id)
select p.client_id, p.id, w.id from public.job_permits p join public.work_orders w on w.job_id = p.job_id
where p.job_id = (select id from t where name = 'Hidden permits') and p.kind = 'Crane';

-- jobs and schedule off, quotes and see_cost on: she reads the job but none of its permits.
select pg_temp.switch('jobs', false), pg_temp.switch('schedule', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(public.foundation_caller_can('quotes') and public.foundation_caller_can('see_cost')
          and not public.foundation_caller_can('jobs') and not public.foundation_caller_can('schedule'),
          'Priya has quotes and see_cost, not jobs or schedule');
select is((select count(*)::integer from public.job_permits where job_id = (select id from t where name = 'Hidden permits')), 0,
          'she reads none of the job''s permits');
select results_eq($$select * from pg_temp.permit_row('Hidden permits')$$,
                  $$values (10000, null::integer, null::integer, null::integer)$$,
                  'permits she can''t read: the quoted price stays, the actual, cost and difference are blank, not $0.00');
select results_eq($$select * from pg_temp.permit_row('Hidden none')$$,
                  $$values (0, null::integer, null::integer, null::integer)$$,
                  'a job with no permits is blank too: she can''t know there are none');
select pg_temp.sign_out();

-- On the work order the Crane permit covers: she reads that one, so a sum would be $15.00 of $200.00.
insert into public.work_order_people (client_id, work_order_id, user_id, role)
select w.client_id, w.id, 'd1000000-0000-4000-8000-000000000002', 'crew' from public.work_orders w
where w.job_id = (select id from t where name = 'Hidden permits');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*)::integer from public.job_permits where job_id = (select id from t where name = 'Hidden permits')), 1,
          'on the work order: she reads one of the two permits');
select results_eq($$select * from pg_temp.permit_row('Hidden permits')$$,
                  $$values (10000, null::integer, null::integer, null::integer)$$,
                  'some permits she can''t read: blank, not part of the cost');
select pg_temp.sign_out();

-- Either permission alone reads every permit, so the actual shows.
select pg_temp.switch('schedule', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select * from pg_temp.permit_row('Hidden permits')$$, $$values (10000, 20000, 20000, 10000)$$,
                  'schedule alone: the whole cost');
select pg_temp.sign_out();
select pg_temp.switch('schedule', false), pg_temp.switch('jobs', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select * from pg_temp.permit_row('Hidden permits')$$, $$values (10000, 20000, 20000, 10000)$$,
                  'jobs alone: the whole cost');
select pg_temp.sign_out();

select * from finish();
rollback;
