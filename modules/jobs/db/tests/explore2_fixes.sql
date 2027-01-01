-- Second exploratory pass (main e7d6189, 2026-12-31), jobs' database half. Words approved by the
-- overseer (Derek's 2026-12-31 go-ahead), mail 2026-12-31-overseer-explore2-fixes.md.
--   #5  A permit's name is at most 60 characters, in the database too: "Keep the permit name to 60
--       characters or fewer." A quoted permit line longer than that never stops Make job: the
--       name is cut to 60 and the whole line goes into the permit's notes.
--   #6  Certifications apply to our own crew only: an outside or client work order keeps no
--       certifications (none saved for it, the job type's list isn't copied onto it), and a work
--       order changed to outside or client drops the ones it had. Back to ours, the office ticks again.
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
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

-- Grand River: Priya office.
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;

create temp table t_vals (k text primary key, v uuid);
grant select, insert, update on t_vals to public;
create function pg_temp.got(k text) returns uuid language sql as $$ select v from t_vals where t_vals.k = $1 $$;
-- Certifications on a work order, counted as our side (no row rule).
create function pg_temp.certs(wo uuid) returns bigint language sql security definer as $$
  select count(*) from public.work_order_certifications c where c.work_order_id = wo $$;
grant execute on function pg_temp.certs(uuid) to public;
-- money's stand-in for the permits half of Make job.
create function pg_temp.add_permits(j uuid, permits jsonb) returns jsonb
  language plpgsql security definer as $$
begin
  return public.jobs_add_quoted_permits(j, permits);
end $$;
grant execute on function pg_temp.add_permits(uuid, jsonb) to public;

select is((select version from public.module_versions where module = 'jobs'), '0.10.13',
          'version: jobs 0.10.13 (second exploratory pass: permit name length, certifications ours only)');

-- ---------------------------------------------------------------- a job (Priya), Hydraulic pump rebuild
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Explore 2 check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild' and t.client_id = c.client_id
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', id from x;
insert into t_vals (k, v)
  select 'kind', c.kind_id from public.job_type_certifications c
  join public.jobs j on j.job_type_id = c.job_type_id where j.id = pg_temp.got('job') limit 1;
select pg_temp.sign_out();
select isnt(pg_temp.got('kind'), null, 'the job type needs a certification (so a copy would show)');

-- ================================================================ #5 the permit name
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(
  format($$select public.jobs_save_permit(null, %L, %L, null, null, null, 'needed', null, null, null, '{}')$$,
         pg_temp.got('job'), repeat('B', 61)),
  '23514', 'Keep the permit name to 60 characters or fewer.',
  '#5: a 61-character permit name is refused with the approved words');
select lives_ok(
  format($$select public.jobs_save_permit(null, %L, %L, null, null, null, 'needed', null, null, null, '{}')$$,
         pg_temp.got('job'), repeat('C', 60)),
  '#5: a 60-character permit name saves');
select is((select count(*) from public.job_permits p where p.job_id = pg_temp.got('job') and p.kind = repeat('C', 60)), 1::bigint,
          '#5: ...and is kept whole');
-- Spaces round the name don't count (the form trims; the database counts the trimmed name).
select lives_ok(
  format($$select public.jobs_save_permit(null, %L, %L, null, null, null, 'needed', null, null, null, '{}')$$,
         pg_temp.got('job'), '  ' || repeat('D', 60) || '  '),
  '#5: 60 characters with spaces round them saves');
-- Editing a permit to a long name is refused too.
select throws_ok(
  format($$select public.jobs_save_permit(p.id, %L, %L, null, null, null, 'needed', null, null, null, '{}')
           from public.job_permits p where p.job_id = %L and p.kind = %L$$,
         pg_temp.got('job'), repeat('E', 200), pg_temp.got('job'), repeat('C', 60)),
  '23514', 'Keep the permit name to 60 characters or fewer.',
  '#5: editing a permit to a 200-character name is refused');
select pg_temp.sign_out();

-- Our side writing the table straight is held to it too.
select throws_ok(
  format($$insert into public.job_permits (client_id, job_id, kind, status)
           values ('d1000000-0000-4000-8000-000000000000', %L, %L, 'needed')$$, pg_temp.got('job'), repeat('F', 61)),
  '23514', 'Keep the permit name to 60 characters or fewer.',
  '#5: a 61-character name written straight to job_permits is refused');

-- A long quoted permit line never stops Make job: the name is cut to 60, the whole line goes to notes.
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(
  format($$select pg_temp.add_permits(%L, %L::jsonb)$$, pg_temp.got('job'),
         jsonb_build_array(jsonb_build_object('description', 'Road occupancy permit ' || rtrim(repeat('for the crane on King Street ', 4)),
                                              'cost_cents', 9900))::text),
  '#5: a quoted permit line of 136 characters still makes its permit');
select is((select length(p.kind) from public.job_permits p where p.job_id = pg_temp.got('job') and p.kind like 'Road occupancy permit%'), 60,
          '#5: ...named with its first 60 characters');
select is((select p.notes from public.job_permits p where p.job_id = pg_temp.got('job') and p.kind like 'Road occupancy permit%'),
          'Road occupancy permit ' || rtrim(repeat('for the crane on King Street ', 4)),
          '#5: ...and the whole line in its notes');
select pg_temp.sign_out();

-- ================================================================ #6 certifications, ours only
select pg_temp.sign_in(pg_temp.priya());
-- A new outside work order with a tick: none saved (and the job type's list isn't copied onto it).
insert into t_vals (k, v) values ('outside', public.jobs_save_work_order_plan(null, pg_temp.got('job'), 'Crane lift', pg_temp.today() + 5,
                                  null, null, null, array[pg_temp.got('kind')], 'outside', '{}', null, null, null));
insert into t_vals (k, v) values ('client', public.jobs_save_work_order_plan(null, pg_temp.got('job'), 'Customer drains tank', pg_temp.today() + 5,
                                  null, null, null, array[pg_temp.got('kind')], 'client', '{}', null, null, null));
insert into t_vals (k, v) values ('ours', public.jobs_save_work_order_plan(null, pg_temp.got('job'), 'Rebuild', pg_temp.today() + 5,
                                  null, null, null, array[pg_temp.got('kind')], 'ours', '{}', null, null, null));
select pg_temp.sign_out();
select is(pg_temp.certs(pg_temp.got('outside')), 0::bigint, '#6: an outside work order saved with a tick keeps no certification');
select is(pg_temp.certs(pg_temp.got('client')), 0::bigint, '#6: a client work order saved with a tick keeps no certification');
select is(pg_temp.certs(pg_temp.got('ours')), 1::bigint, '#6: our own work order keeps its tick');
-- Work order 1 (made with the job, ours) got the job type's list.
select ok(pg_temp.certs((select w.id from public.work_orders w where w.job_id = pg_temp.got('job') and w.number = 1)) > 0,
          '#6: work order 1 (ours) still gets the job type''s certifications');

-- Ours changed to outside drops its ticks; changed back to ours, nothing comes back by itself.
select pg_temp.sign_in(pg_temp.priya());
select public.jobs_save_work_order_plan(pg_temp.got('ours'), pg_temp.got('job'), 'Rebuild', pg_temp.today() + 5,
                                        null, null, null, array[pg_temp.got('kind')], 'outside', '{}', null, null, null);
select pg_temp.sign_out();
select is(pg_temp.certs(pg_temp.got('ours')), 0::bigint, '#6: a work order changed to outside drops its certifications');

select pg_temp.sign_in(pg_temp.priya());
select public.jobs_save_work_order_plan(pg_temp.got('ours'), pg_temp.got('job'), 'Rebuild', pg_temp.today() + 5,
                                        null, null, null, array[pg_temp.got('kind')], 'ours', '{}', null, null, null);
select pg_temp.sign_out();
select is(pg_temp.certs(pg_temp.got('ours')), 1::bigint, '#6: changed back to ours, the office''s tick saves again');

select pg_temp.sign_in(pg_temp.priya());
select public.jobs_set_work_order_kind(pg_temp.got('ours'), 'client');
select pg_temp.sign_out();
select is(pg_temp.certs(pg_temp.got('ours')), 0::bigint, '#6: a work order changed to client (by itself) drops its certifications');

-- No outside or client work order in the database keeps a certification (the seed's included).
select is((select count(*) from public.work_order_certifications c join public.work_orders w on w.id = c.work_order_id
           where w.kind <> 'ours'), 0::bigint,
          '#6: no outside or client work order anywhere keeps a certification');

select * from finish();
rollback;
