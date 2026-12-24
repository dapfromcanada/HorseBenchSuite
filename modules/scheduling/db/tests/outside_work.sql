-- Slice 5.4 (Derek approved 2026-12-21; SPEC "Slice 5.4", oversight/SPEC_DRAFT_5_4_planning.md):
-- outside and client work orders have no supervisor and no crew ("Outside and client work orders
-- aren't done on our tablets. Mark it done here."), for the writers, work order 1's assignment and
-- our side alike; ours work orders of the same job stay free; the schedule's view shows each work
-- order's kind and jobs' other warnings (jobs_work_order_warnings_v1), and they go away when the
-- cause is fixed. Planning warns, never blocks. Dates are the shop's own. Rolled back.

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
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.row(wo uuid) returns public.scheduling_work_order_v1 language sql as $$
  select * from public.scheduling_work_order_v1 where work_order_id = wo $$;

create function pg_temp.msg() returns text language sql as $$
  select 'Outside and client work orders aren''t done on our tablets. Mark it done here.'::text $$;

-- A job: WO 1 outside (not on the schedule), WO 2 outside, WO 3 client, WO 4 ours (Tom).
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Outside work test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.client_id = c.client_id and ty.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
insert into t select 'wo1', w.id from public.work_orders w where w.job_id = pg_temp.v('job') and w.number = 1;
select public.jobs_save_work_order(pg_temp.v('wo1'), pg_temp.v('job'), 'Cut, dig out, pour slab', pg_temp.today() + 2,
                                   null, null, null, '{}');
insert into t select 'wo2', public.jobs_save_work_order(null, pg_temp.v('job'), 'Inspect slab', pg_temp.today() + 3, null, null, null, '{}');
insert into t select 'wo3', public.jobs_save_work_order(null, pg_temp.v('job'), 'Disconnect power', pg_temp.today() + 3, null, null, null, '{}');
insert into t select 'wo4', public.jobs_save_work_order(null, pg_temp.v('job'), 'Rig and move', pg_temp.today() + 4, null, null, null, '{}');
select public.jobs_set_work_order_kind(pg_temp.v('wo1'), 'outside');
select public.jobs_set_work_order_kind(pg_temp.v('wo2'), 'outside');
select public.jobs_set_work_order_kind(pg_temp.v('wo3'), 'client');

-- ---------------------------------------------------------------- no people on outside or client work

select throws_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo2'), pg_temp.tom()),
                 '23514', pg_temp.msg(), 'outside: no supervisor');
select throws_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('wo2'), pg_temp.tom()),
                 '23514', pg_temp.msg(), 'outside: no crew');
select throws_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo3'), pg_temp.tom()),
                 '23514', pg_temp.msg(), 'client: no supervisor');
select throws_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('wo3'), pg_temp.marcus()),
                 '23514', pg_temp.msg(), 'client: no crew');
-- Work order 1 outside: the job can't be assigned (its person would be work order 1's supervisor).
select throws_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.aaron(), pg_temp.today() + 2),
                 '23514', pg_temp.msg(), 'outside work order 1: the job can''t be assigned to a person');
select throws_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo1'), pg_temp.aaron()),
                 '23514', null, 'outside work order 1: no supervisor');
select is((select count(*) from public.scheduling_assignment_v1 where job_id = pg_temp.v('job')), 0::bigint,
          'outside work order 1: nothing was saved');
select is((select count(*) from public.scheduling_work_order_people_v1 p
           where p.work_order_id in (pg_temp.v('wo1'), pg_temp.v('wo2'), pg_temp.v('wo3'))), 0::bigint,
          'outside and client: nobody on them');

-- The ours work order of the same job stays free.
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo4'), pg_temp.tom()),
                'ours: a supervisor, as today');
select lives_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('wo4'), pg_temp.marcus()),
                'ours: crew, as today');
select pg_temp.sign_out();

-- Our side too (the seed, any function): the table refuses it.
select throws_ok(format($q$insert into public.work_order_people (client_id, work_order_id, user_id, role)
                          values ('d1000000-0000-4000-8000-000000000000', %L, %L, 'crew')$q$, pg_temp.v('wo2'), pg_temp.tom()),
                 '23514', pg_temp.msg(), 'outside: our side can''t put anyone on it either');

-- Back to ours: people may stand on it again.
select pg_temp.sign_in(pg_temp.priya());
select public.jobs_set_work_order_kind(pg_temp.v('wo3'), 'ours');
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.v('wo3'), pg_temp.tom()),
                'ours again: a supervisor is fine');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the schedule's view

select pg_temp.sign_in(pg_temp.priya());
select is((pg_temp.row(pg_temp.v('wo1'))).kind, 'outside', 'view: work order 1 is outside');
select is((pg_temp.row(pg_temp.v('wo2'))).kind, 'outside', 'view: work order 2 is outside');
select is((pg_temp.row(pg_temp.v('wo3'))).kind, 'ours', 'view: work order 3 is ours again');
select is((pg_temp.row(pg_temp.v('wo4'))).kind, 'ours', 'view: work order 4 is ours');
select is((pg_temp.row(pg_temp.v('wo1'))).work_on, pg_temp.today() + 2, 'view: outside work order 1 keeps its own day');
select is((pg_temp.row(pg_temp.v('wo2'))).planning_warnings, array['Pick the vendor for this outside work.'],
          'view: outside work with no vendor warns, in jobs'' words');
select is((pg_temp.row(pg_temp.v('wo2'))).vendor_name, null, 'view: no vendor yet');

-- Bayview Concrete (the seed's) does work order 2; its quote is good until a day after today.
select public.jobs_set_work_order_vendor(pg_temp.v('wo2'),
         (select id from public.customers_vendor_v1 where name = 'Bayview Concrete'), pg_temp.today() + 10);
select is((pg_temp.row(pg_temp.v('wo2'))).vendor_name, 'Bayview Concrete', 'view: the vendor''s name, for the Person column');
select is((pg_temp.row(pg_temp.v('wo2'))).vendor_id, (select id from public.customers_vendor_v1 where name = 'Bayview Concrete'),
          'view: and its id');
select is((pg_temp.row(pg_temp.v('wo2'))).planning_warnings, '{}'::text[], 'view: with a vendor, no planning warnings yet');
select is((pg_temp.row(pg_temp.v('wo3'))).vendor_name, null, 'view: ours work has no vendor');

-- A building permit for work order 2, not approved: the warning shows, as jobs words it.
insert into t select 'permit', public.jobs_save_permit(null, pg_temp.v('job'), 'Building permit', 'City of Brantford', null,
                                                       null, 'applied', null, null, null, array[pg_temp.v('wo2')]);
select is((pg_temp.row(pg_temp.v('wo2'))).planning_warnings, array['Building permit isn''t approved yet.'],
          'view: work order 2 warns, the permit isn''t approved');
select is((pg_temp.row(pg_temp.v('wo2'))).planning_warnings,
          (select array_agg(x.message order by x.position) from public.jobs_work_order_warnings_v1 x
           where x.work_order_id = pg_temp.v('wo2') and x.kind <> 'certification'),
          'view: the same list as jobs_work_order_warnings_v1');
select is((pg_temp.row(pg_temp.v('wo2'))).warnings, '{}'::text[], 'view: no certification warnings on outside work');
select is((pg_temp.row(pg_temp.v('wo4'))).planning_warnings, '{}'::text[], 'view: work order 4 doesn''t need the permit');

-- Approved, and valid on the day: the warning goes away by itself.
select public.jobs_save_permit(pg_temp.v('permit'), pg_temp.v('job'), 'Building permit', 'City of Brantford', null,
                               null, 'approved', pg_temp.today(), pg_temp.today() + 30, null, array[pg_temp.v('wo2')]);
select is((pg_temp.row(pg_temp.v('wo2'))).planning_warnings, '{}'::text[], 'view: approved, the warning is gone');
select pg_temp.sign_out();

-- A tech sees the vendor's name too (everyone in the shop reads vendor names), never the cost.
select pg_temp.sign_in(pg_temp.marcus());
select is((pg_temp.row(pg_temp.v('wo2'))).vendor_name, 'Bayview Concrete', 'view: a tech sees the vendor''s name');
select pg_temp.sign_out();

-- Another business sees none of it.
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.scheduling_work_order_v1 where job_id = pg_temp.v('job')), 0::bigint,
          'isolation: Other Shop doesn''t see these work orders');
select throws_ok(format('select public.scheduling_add_crew(%L, %L)', pg_temp.v('wo4'), pg_temp.olive()),
                 '42501', null, 'isolation: Other Shop can''t change them');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'scheduling'), '0.9.0', 'version: scheduling 0.9.0');

select * from finish();
rollback;
