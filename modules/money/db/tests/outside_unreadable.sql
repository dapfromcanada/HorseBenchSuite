-- Overseer, 2026-12-24: Quoted vs actual never shows the vendor's cost in place of a saved actual the
-- person can't read. money_outside_costs (the actual) needs 'billing' and see_cost; without 'billing' the
-- outside actual, cost and difference are blank ($2,400.00 showed for a saved $999.00). With 'billing',
-- the vendor's cost still stands in until an actual is saved. Priya (office). Rolled back.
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
-- The seed's outside work order (vendor's cost $2,400.00), its job quoted $1,000.00 of outside work,
-- and an actual cost of $999.00 saved in billing.
insert into t (name, id) select 'pour', w.id from public.work_orders w
  join public.work_order_vendor_costs c on c.work_order_id = w.id
  where w.client_id = 'd1000000-0000-4000-8000-000000000000' and w.kind = 'outside' and w.status <> 'cancelled'
  order by w.id limit 1;
insert into t (name, id) select 'job', job_id from public.work_orders where id = (select id from t where name = 'pour');
update public.work_order_vendor_costs set cost_cents = 240000 where work_order_id = (select id from t where name = 'pour');
insert into public.money_quotes (client_id, title, status, job_id)
values ('d1000000-0000-4000-8000-000000000000', 'Hidden outside', 'accepted', (select id from t where name = 'job'));
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select q.client_id, q.id, 'outside', 'Pour slab', 1, 100000 from public.money_quotes q where q.title = 'Hidden outside';
insert into public.money_outside_costs (client_id, work_order_id, actual_cost_cents)
values ('d1000000-0000-4000-8000-000000000000', (select id from t where name = 'pour'), 99900)
on conflict (work_order_id) do update set actual_cost_cents = excluded.actual_cost_cents;
select is((select count(*)::integer from public.work_orders where job_id = (select id from t where name = 'job')
           and kind = 'outside' and status <> 'cancelled'), 1, 'setup: one outside work order on the job');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select quoted, actual, cost, difference from pg_temp.qva('job', 'outside')$$,
                  $$values (100000, 99900, 99900, -100)$$, 'billing and see_cost: the saved actual');
select pg_temp.sign_out();

select pg_temp.switch('billing', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(public.foundation_caller_can('quotes') and public.foundation_caller_can('see_cost')
          and not public.foundation_caller_can('billing'), 'Priya has quotes and see_cost, not billing');
select is((select count(*)::integer from public.money_outside_costs), 0, 'she reads no saved actual');
select results_eq($$select quoted, actual, cost, difference from pg_temp.qva('job', 'outside')$$,
                  $$values (100000, null::integer, null::integer, null::integer)$$,
                  'billing off: blank, not the vendor''s cost');
select pg_temp.sign_out();

-- No actual saved: she can't know that, so it stays blank. With billing the vendor's cost stands in.
delete from public.money_outside_costs where work_order_id = (select id from t where name = 'pour');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select quoted, actual, cost, difference from pg_temp.qva('job', 'outside')$$,
                  $$values (100000, null::integer, null::integer, null::integer)$$,
                  'billing off, no actual saved: blank too');
select pg_temp.sign_out();
select pg_temp.switch('billing', true);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select quoted, actual, cost, difference from pg_temp.qva('job', 'outside')$$,
                  $$values (100000, 240000, 240000, 140000)$$, 'billing on, no actual saved: the vendor''s cost, as before');
select pg_temp.sign_out();

select * from finish();
rollback;
