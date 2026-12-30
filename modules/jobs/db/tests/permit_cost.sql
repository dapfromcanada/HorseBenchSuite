-- Audit D6 (outside audit 2026-12-24): a permit's cost was readable without see_cost. Tom (tech,
-- see_cost off), on the work order a permit belongs to, read job_permits.cost_cents = 18500. Costs
-- are behind see_cost since slice 5.1, so the permit cost moves to its own table,
-- job_permit_costs, read only with see_cost, the way the vendor cost was (work_order_vendor_costs).
-- job_permits.cost_cents stays (add-only) and is always empty. Everything is rolled back.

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

-- Grand River: Dana admin, Priya office (see_cost), Tom tech (no see_cost). Other Shop: Olive owner.
create function pg_temp.dana() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.tom() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v uuid);
grant select, insert, update on t_vals to public;
create function pg_temp.got(k text) returns uuid language sql as $$ select v from t_vals where t_vals.k = $1 $$;
-- The cost as stored, read as our side (no row rule).
create function pg_temp.stored_cost(permit uuid) returns integer language sql security definer as $$
  select c.cost_cents from public.job_permit_costs c where c.permit_id = permit $$;
grant execute on function pg_temp.stored_cost(uuid) to public;
create function pg_temp.save(permit uuid, cost integer) returns uuid language sql as $$
  select public.jobs_save_permit(permit, pg_temp.got('job'), 'Building permit', 'City of Brantford', 'BP-7001',
                                 cost, 'needed', null, null, null, array[pg_temp.got('wo')]) $$;

select is((select version from public.module_versions where module = 'jobs'), '0.10.10', 'version: jobs 0.10.10 (booked before the work order it waits for ends, explore #16)');

-- ---------------------------------------------------------------- the seed
select is((select count(*) from public.job_permits where cost_cents is not null), 0::bigint,
          'no permit keeps its cost on job_permits (the seed''s included)');
select is((select c.cost_cents from public.job_permit_costs c join public.job_permits p on p.id = c.permit_id
           join public.jobs j on j.id = p.job_id
           where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347), 18500,
          'the seeded Grand River permit''s cost moved to job_permit_costs');

-- ---------------------------------------------------------------- the job (Priya), Tom on the work order
select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Permit cost check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', j.id from j;
insert into t_vals (k, v) values ('wo', public.jobs_save_work_order(null, pg_temp.got('job'), 'Pour slab',
                                  pg_temp.shop_today() + 40, '09:00', 60, null, '{}'));
select public.scheduling_set_supervisor(pg_temp.got('wo'), pg_temp.tom());
insert into t_vals (k, v) values ('permit', pg_temp.save(null, 18500));
select is(pg_temp.stored_cost(pg_temp.got('permit')), 18500, 'saved with see_cost: the cost is kept');
select is((select cost_cents from public.job_permits where id = pg_temp.got('permit')), null::integer,
          'saved: not on job_permits');
select is((select cost_cents from public.job_permit_costs where permit_id = pg_temp.got('permit')), 18500,
          'the office (see_cost) reads the cost');
select ok(public.jobs_caller_sees_cost(), 'the office sees costs');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Tom: the permit, never its cost (audit D6)
select pg_temp.sign_in(pg_temp.tom());
select is((select count(*) from public.job_permits where id = pg_temp.got('permit')), 1::bigint,
          'Tom (on the work order) reads the permit');
select is((select cost_cents from public.job_permits where id = pg_temp.got('permit')), null::integer,
          'Tom (no see_cost) reads no cost on the permit');
select is((select count(*) from public.job_permit_costs), 0::bigint, 'Tom (no see_cost) reads no permit costs');
select throws_ok($$ select pg_temp.save(pg_temp.got('permit'), 1) $$, '42501', null,
                 'Tom can''t change permits');
select pg_temp.sign_out();
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', pg_temp.tom(), 'jobs', true)
on conflict (client_id, user_id, permission) do update set is_on = true;
select pg_temp.sign_in(pg_temp.tom());
select is((select count(*) from public.job_permit_costs), 0::bigint, 'Tom with jobs on, still no see_cost: no permit costs');
select is((select count(*) from public.job_permits where cost_cents is not null), 0::bigint,
          'Tom with jobs on: no cost on any permit he reads');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- see_cost off: the rest saves, the cost stays
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', pg_temp.priya(), 'see_cost', false)
on conflict (client_id, user_id, permission) do update set is_on = false;
select pg_temp.sign_in(pg_temp.priya());
select is((select count(*) from public.job_permit_costs), 0::bigint, 'see_cost off: no permit costs read');
select throws_ok($$ select pg_temp.save(pg_temp.got('permit'), 100) $$,
                 '42501', 'You can''t see costs. Ask an admin to turn it on for you.', 'see_cost off: the cost can''t be changed');
select lives_ok($$ select pg_temp.save(pg_temp.got('permit'), null) $$, 'see_cost off: the form saves the rest');
select is(pg_temp.stored_cost(pg_temp.got('permit')), 18500, 'see_cost off: the cost is left as it was');
select throws_ok(format('update public.job_permits set cost_cents = 5 where id = %L', pg_temp.got('permit')),
                 '42501', 'You can''t see costs. Ask an admin to turn it on for you.',
                 'see_cost off: no cost put on the permit row directly');
select throws_ok(format('insert into public.job_permit_costs (permit_id, client_id, cost_cents) values (%L, %L, 5)',
                        pg_temp.got('permit'), 'd1000000-0000-4000-8000-000000000000'),
                 '42501', null, 'see_cost off: no cost row written directly');
select pg_temp.sign_out();
update public.person_permissions set is_on = true
 where user_id = pg_temp.priya() and permission = 'see_cost';

-- ---------------------------------------------------------------- see_cost: changed and removed
select pg_temp.sign_in(pg_temp.priya());
select lives_ok($$ select pg_temp.save(pg_temp.got('permit'), 20000) $$, 'see_cost: the cost is changed');
select is(pg_temp.stored_cost(pg_temp.got('permit')), 20000, 'see_cost: the new cost is kept');
select lives_ok(format('update public.job_permits set cost_cents = 21000 where id = %L', pg_temp.got('permit')),
                'see_cost: a cost put on the permit row directly...');
select is(pg_temp.stored_cost(pg_temp.got('permit')), 21000, '...goes to job_permit_costs');
select is((select cost_cents from public.job_permits where id = pg_temp.got('permit')), null::integer,
          '...and not on the permit row');
select throws_ok($$ select pg_temp.save(pg_temp.got('permit'), -1) $$, '23514', 'The cost can''t be less than 0.',
                 'a cost below 0 is refused');
select lives_ok($$ select pg_temp.save(pg_temp.got('permit'), null) $$, 'see_cost: an empty cost...');
select is(pg_temp.stored_cost(pg_temp.got('permit')), null::integer, '...removes it');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the wall
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.job_permit_costs where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'wall: Other Shop reads no Grand River permit cost');
select throws_ok(format('insert into public.job_permit_costs (permit_id, client_id, cost_cents) values (%L, %L, 5)',
                        pg_temp.got('permit'), 'd2000000-0000-4000-8000-000000000000'),
                 '42501', null, 'wall: Other Shop can''t put a cost on a Grand River permit');
select pg_temp.sign_out();
select is(pg_temp.stored_cost(pg_temp.got('permit')), null::integer, 'wall: nothing written');

-- ---------------------------------------------------------------- the permit goes, its cost goes
select pg_temp.sign_in(pg_temp.priya());
select lives_ok($$ select pg_temp.save(pg_temp.got('permit'), 9900) $$, 'a cost again');
delete from public.job_permits where id = pg_temp.got('permit');
select pg_temp.sign_out();
select is((select count(*) from public.job_permit_costs where permit_id = pg_temp.got('permit')), 0::bigint,
          'a removed permit takes its cost with it');

select * from finish();
rollback;
