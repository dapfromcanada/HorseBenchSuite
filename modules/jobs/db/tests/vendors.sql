-- Phase 5 slice 5.4 part 2 (Derek approved 2026-12-21; oversight/SPEC_DRAFT_5_4_planning.md and jobs
-- SPEC "Slice 5.4"): the vendor on outside work, its cost (see_cost only) and good-until date, the
-- two vendor warnings (never blocks) and the wall between businesses.
-- Everything is rolled back.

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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

-- Grand River: Dana admin, Priya office, Marcus tech. Other Shop: Olive owner.
create function pg_temp.dana() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v uuid);
grant select, insert, update on t_vals to public;
create function pg_temp.got(k text) returns uuid language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.wo(n integer) returns uuid language sql as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.got('job') and w.number = n $$;
create function pg_temp.warns(n integer) returns text[] language sql as $$
  select coalesce(array_agg(x.message order by x.position), '{}') from public.jobs_work_order_warnings_v1 x
  where x.work_order_id = pg_temp.wo(n) and x.kind = 'vendor' $$;

-- Vendors, as our side: Bayview and an archived one in Grand River, one in Other Shop.
insert into public.vendors (id, client_id, name, kind) values
  ('e1000000-0000-4000-8000-0000000000b1', 'd1000000-0000-4000-8000-000000000000', 'Bayview Concrete (test)', 'contractor'),
  ('e2000000-0000-4000-8000-0000000000b2', 'd2000000-0000-4000-8000-000000000000', 'Other Shop Cranes (test)', 'rental');
insert into public.vendors (id, client_id, name, kind, archived_at) values
  ('e1000000-0000-4000-8000-0000000000b3', 'd1000000-0000-4000-8000-000000000000', 'Old Paving (test)', 'contractor', now());
insert into t_vals values ('bayview', 'e1000000-0000-4000-8000-0000000000b1'),
                          ('theirs', 'e2000000-0000-4000-8000-0000000000b2'),
                          ('archived', 'e1000000-0000-4000-8000-0000000000b3');
insert into t_vals select 'their_wo', w.id from public.work_orders w
  where w.client_id = 'd2000000-0000-4000-8000-000000000000' and w.status in ('open', 'scheduled') limit 1;

-- The 5.4 seed's planning jobs (Grand River 1347, Other Shop 1005) have a vendor on purpose.
select is((select count(*) from public.work_orders where (vendor_id is not null or vendor_quote_good_until is not null)
                  and job_id not in (select j.id from public.jobs j where (j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347) or (j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.number = 1005))),
          0::bigint, 'no work order had a vendor before');

-- ---------------------------------------------------------------- the job (Priya)
-- WO 1 ours; WO 2 outside (Bayview, $2,400, good until yesterday); WO 3 outside, no vendor; WO 4 client.

select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Slab for the new press, vendor check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', j.id from j;

select lives_ok($$ select public.jobs_save_work_order_plan(null, pg_temp.got('job'), 'Pour slab', pg_temp.shop_today() + 3,
                   null, null, null, '{}', 'outside', '{}', pg_temp.got('bayview'), 240000, pg_temp.shop_today() - 1) $$,
                'an outside work order is saved with its vendor, cost and good-until date');
select is((select vendor_id from public.work_order_v1 where id = pg_temp.wo(2)), pg_temp.got('bayview'),
          'work_order_v1 shows the vendor');
select is((select vendor_quote_good_until from public.work_order_v1 where id = pg_temp.wo(2)), pg_temp.shop_today() - 1,
          'and the good-until date');
select is((select cost_cents from public.work_order_vendor_costs where work_order_id = pg_temp.wo(2)), 240000,
          'the office (see_cost) reads the cost');
select ok(public.jobs_caller_sees_cost(), 'jobs_caller_sees_cost: the office, yes');

select lives_ok($$ select public.jobs_save_work_order_plan(null, pg_temp.got('job'), 'Crane lift', pg_temp.shop_today() + 4,
                   null, null, null, '{}', 'outside', '{}', null, null, null) $$,
                'an outside work order with no vendor is saved (a warning, not a block)');
select lives_ok($$ select public.jobs_save_work_order_plan(null, pg_temp.got('job'), 'Customer clears the floor', pg_temp.shop_today() + 2,
                   null, null, null, '{}', 'client', '{}', null, null, null) $$,
                'a client work order is saved');

-- ---------------------------------------------------------------- the warnings, never blocks

select is(pg_temp.warns(2), array['Bayview Concrete (test)''s quote was good until '
                                   || to_char(pg_temp.shop_today() - 1, 'YYYY-MM-DD') || '.'],
          'warning: the quote was good until yesterday');
select is(pg_temp.warns(3), array['Pick the vendor for this outside work.'], 'warning: outside work with no vendor');
select is(pg_temp.warns(4), '{}'::text[], 'no vendor warning on client work');
select is(pg_temp.warns(1), '{}'::text[], 'no vendor warning on our own work');

select lives_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(2), pg_temp.got('bayview'), pg_temp.shop_today()) $$,
                'the good-until date moved to today');
select is(pg_temp.warns(2), '{}'::text[], 'good until today: the warning is gone');
select lives_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(3), pg_temp.got('bayview'), null) $$,
                'a vendor picked for WO 3');
select is(pg_temp.warns(3), '{}'::text[], 'a vendor: the warning is gone');
select lives_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(3), null, null) $$, 'the vendor taken off again');
select is(pg_temp.warns(3), array['Pick the vendor for this outside work.'], 'and the warning is back');
select is((select count(*) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.wo(3) and kind = 'vendor'),
          1::bigint, 'the view names it a vendor warning');

-- ---------------------------------------------------------------- refused: bad data

select throws_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(1), pg_temp.got('bayview'), null) $$,
                 '23514', 'Only outside work orders have a vendor.', 'our own work has no vendor');
select throws_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(4), null, pg_temp.shop_today()) $$,
                 '23514', 'Only outside work orders have a vendor.', 'nor a good-until date (client work)');
select throws_ok($$ select public.jobs_set_work_order_vendor_cost(pg_temp.wo(1), 100) $$,
                 '23514', 'Only outside work orders have a vendor.', 'nor a cost');
select throws_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(2), pg_temp.got('theirs'), null) $$,
                 '42501', 'That vendor isn''t in your business.', 'another business''s vendor is refused');
select throws_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(2), pg_temp.got('archived'), null) $$,
                 '23514', 'Old Paving (test) is archived. Bring it back first.', 'an archived vendor is refused');
select throws_ok($$ update public.work_orders set vendor_id = pg_temp.got('theirs') where id = pg_temp.wo(2) $$,
                 '42501', 'That vendor isn''t in your business.', 'also straight on the table');
select throws_ok($$ select public.jobs_set_work_order_vendor_cost(pg_temp.wo(2), -1) $$,
                 '23514', 'The cost can''t be less than 0.', 'a cost below 0 is refused');
select throws_ok($$ select public.jobs_save_work_order_plan(pg_temp.wo(1), pg_temp.got('job'), 'Inspection', null,
                   null, null, null, '{}', 'ours', null, pg_temp.got('bayview'), null, null) $$,
                 '23514', 'Only outside work orders have a vendor.', 'the form refuses a vendor on our own work');
select is((select vendor_id from public.work_orders where id = pg_temp.wo(2)), pg_temp.got('bayview'),
          'nothing changed by the refusals');

-- ---------------------------------------------------------------- the cost: see_cost only

select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is((select count(*) from public.work_order_vendor_costs), 0::bigint, 'a tech (no see_cost) reads no costs');
select ok(not public.jobs_caller_sees_cost(), 'jobs_caller_sees_cost: a tech, no');
select is((select vendor_id from public.work_order_v1 where id = pg_temp.wo(2)), pg_temp.got('bayview'),
          'a tech still sees who the vendor is');
select throws_ok($$ select public.jobs_set_work_order_vendor(pg_temp.wo(2), null, null) $$,
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t change the vendor');
select throws_ok($$ insert into public.work_order_vendor_costs (work_order_id, client_id, cost_cents)
                    values (pg_temp.wo(3), 'd1000000-0000-4000-8000-000000000000', 1) $$,
                 '42501', 'Only an admin or office staff can change jobs.', 'nor add a cost');
select pg_temp.sign_out();

-- Priya with see_cost switched off: she changes work orders, not costs.
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', pg_temp.priya(), 'see_cost', false)
on conflict (client_id, user_id, permission) do update set is_on = false;
select pg_temp.sign_in(pg_temp.priya());
select is((select count(*) from public.work_order_vendor_costs), 0::bigint, 'see_cost off: no costs read');
select throws_ok($$ select public.jobs_set_work_order_vendor_cost(pg_temp.wo(2), 1) $$,
                 '42501', 'You can''t see costs. Ask an admin to turn it on for you.', 'see_cost off: the cost can''t be changed');
select throws_ok($$ select public.jobs_save_work_order_plan(pg_temp.wo(2), pg_temp.got('job'), 'Pour slab', pg_temp.shop_today() + 3,
                   null, null, null, '{}', 'outside', null, pg_temp.got('bayview'), 5, null) $$,
                 '42501', 'You can''t see costs. Ask an admin to turn it on for you.', 'nor through the form');
select lives_ok($$ select public.jobs_save_work_order_plan(pg_temp.wo(2), pg_temp.got('job'), 'Pour slab', pg_temp.shop_today() + 3,
                   null, null, null, '{}', 'outside', null, pg_temp.got('bayview'), null, null) $$,
                'see_cost off: the form saves the rest');
select pg_temp.sign_out();
select is((select cost_cents from public.work_order_vendor_costs where work_order_id = pg_temp.wo(2)), 240000,
          'and the cost she can''t see is left as it was');

-- Kind outside -> ours by her: vendor, good-until and cost come off.
select pg_temp.sign_in(pg_temp.priya());
select lives_ok($$ select public.jobs_save_work_order_plan(pg_temp.wo(2), pg_temp.got('job'), 'Pour slab', pg_temp.shop_today() + 3,
                   null, null, null, '{}', 'ours', null, null, null, null) $$,
                'an outside work order changed to ours');
select is((select row(vendor_id, vendor_quote_good_until, kind)::text from public.work_orders where id = pg_temp.wo(2)),
          row(null::uuid, null::date, 'ours')::text, 'its vendor and good-until come off');
select pg_temp.sign_out();
select is((select count(*) from public.work_order_vendor_costs where work_order_id = pg_temp.wo(2)), 0::bigint,
          'and its cost, even by someone who can''t see it');

-- Dana (admin, see_cost): the cost set and removed.
select pg_temp.sign_in(pg_temp.dana());
select lives_ok($$ select public.jobs_save_work_order_plan(pg_temp.wo(3), pg_temp.got('job'), 'Crane lift', pg_temp.shop_today() + 4,
                   null, null, null, '{}', 'outside', null, pg_temp.got('bayview'), 90000, null) $$,
                'the admin sets a cost through the form');
select is((select cost_cents from public.work_order_vendor_costs where work_order_id = pg_temp.wo(3)), 90000, 'cost saved');
select lives_ok($$ select public.jobs_save_work_order_plan(pg_temp.wo(3), pg_temp.got('job'), 'Crane lift', pg_temp.shop_today() + 4,
                   null, null, null, '{}', 'outside', null, pg_temp.got('bayview'), null, null) $$,
                'a blank cost removes it');
select is((select count(*) from public.work_order_vendor_costs where work_order_id = pg_temp.wo(3)), 0::bigint, 'cost removed');
select lives_ok($$ select public.jobs_set_work_order_vendor_cost(pg_temp.wo(3), 75000) $$, 'cost set again');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the wall

select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.work_order_vendor_costs where work_order_id = pg_temp.wo(3)), 0::bigint,
          'another business reads none of our costs');
select is((select count(*) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.wo(3)), 0::bigint,
          'nor our warnings');
select throws_ok($$ select public.jobs_set_work_order_vendor_cost(pg_temp.wo(3), 1) $$,
                 '42501', 'This record belongs to another business.', 'nor changes our cost');
select throws_ok($$ select public.jobs_set_work_order_vendor(pg_temp.got('their_wo'), pg_temp.got('bayview'), null) $$,
                 '23514', 'Only outside work orders have a vendor.', 'their own (ours-kind) work order is still checked');
select pg_temp.sign_out();
select is((select cost_cents from public.work_order_vendor_costs where work_order_id = pg_temp.wo(3)), 75000,
          'our cost unchanged');
select ok(exists (select 1 from public.audit_log a where a.table_name = 'work_order_vendor_costs'), 'cost changes are audited');

select * from finish();
rollback;
