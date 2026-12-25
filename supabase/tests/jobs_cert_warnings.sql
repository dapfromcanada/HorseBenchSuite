-- Slice 5.2 (Derek 2026-12-19 and 2026-12-20; overseer's mail "cert-warn"): certifications warn,
-- never block, in jobs_mark_scheduled, jobs_check_out and jobs_mark_done. Still refused: nobody
-- assigned, and a turned-off person. The warning is kept: saved with the job on Mark done
-- (jobs.done_warnings), in the packet on check-out ("warnings"). Everything is rolled back.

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
-- The way scheduling's words write a date: "Dec 12, 2026".
create function pg_temp.said(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

create temp table t_jobs (k text primary key, id uuid);
grant select, insert on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;

-- Priya: four Hydraulic pump rebuild jobs (Hydraulics repair and Lockout/tagout; Tom holds both,
-- his Lockout/tagout until today + 7). s, t, u for Tom today; x for Aaron's turned-off test is an
-- Inspection job (no certifications).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Cert warning ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  cross join (values ('s', 'Hydraulic pump rebuild'), ('t', 'Hydraulic pump rebuild'), ('u', 'Hydraulic pump rebuild'),
                     ('x', 'Inspection')) g (k, type_name)
  join public.job_types t on t.client_id = c.client_id and t.name = g.type_name
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null)
  from t_jobs where k in ('s', 't', 'u');
select public.scheduling_assign(pg_temp.j('x'), 'd1000000-0000-4000-8000-000000000006', pg_temp.shop_today(), null, null);
select pg_temp.sign_out();

-- ---------------------------------------------------------------- no problem: no warning

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
create temp table packets (k text, p jsonb);
grant select, insert on packets to public;
insert into packets select 'u', public.jobs_check_out(pg_temp.j('u'), 'tab-cw');
select is((select p->'warnings' from packets where k = 'u'), '[]'::jsonb, 'check-out, certified: the packet''s warnings are []');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a certification problem warns

-- Tom's Lockout/tagout ended yesterday (as our side; people's rules are people's tests).
update public.person_certifications pc set expires_on = pg_temp.shop_today() - 1
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select lives_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('s')),
                'mark scheduled: a lapsed certification no longer refuses (a move re-checks it)');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
select lives_ok(format('insert into packets select %L, public.jobs_check_out(%L, %L)', 's', pg_temp.j('s'), 'tab-cw'),
                'check-out: allowed with a lapsed certification');
select is((select p->'warnings' from packets where k = 's'),
          jsonb_build_array(format('Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.shop_today()))),
          'check-out: the packet carries the warning');
select is((select packet->'warnings' from public.job_checkouts where job_id = pg_temp.j('s') and state = 'out'),
          (select p->'warnings' from packets where k = 's'), 'and the kept packet too');
select lives_ok(format('select public.jobs_mark_done(%L, %L, 45, null)', pg_temp.j('t'), pg_temp.shop_today()),
                'mark done: allowed with a lapsed certification');
select pg_temp.sign_out();
select is((select array[status, done_by::text] from public.jobs where id = pg_temp.j('t')),
          array['done', 'd1000000-0000-4000-8000-000000000005'], 'job t is done, by Tom');
select is((select done_warnings from public.jobs where id = pg_temp.j('t')),
          array[format('Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.shop_today()))],
          'mark done: the warning is saved with the job');

-- Only Mark done writes it.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('update public.jobs set done_warnings = %L where id = %L', '{"Made up."}', pg_temp.j('x')),
                 '42501', 'Use Mark done, Schedule or Cancel to change a job''s status.', 'an app user can''t set done_warnings');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- still refused

-- A turned-off person: Aaron (assigned to x) is disabled (as our side).
update public.users set status = 'disabled' where id = 'd1000000-0000-4000-8000-000000000006';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('x')),
                 '23514', 'This job has no valid assignment, so it can''t be scheduled.', 'mark scheduled: a turned-off person still refuses');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 30, null)', pg_temp.j('x'), pg_temp.shop_today()),
                 '23514', 'Aaron Little isn''t an active member of this business. This job can''t be marked done for that day.',
                 'mark done: a turned-off person still refuses');
select is((select status from public.jobs where id = pg_temp.j('x')), 'scheduled', 'job x is still scheduled');
-- Nobody assigned.
select lives_ok(format('select public.scheduling_unassign(%L)', pg_temp.j('x')), 'x comes off the schedule');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('x')),
                 '23514', 'This job has no valid assignment, so it can''t be scheduled.', 'mark scheduled: nobody assigned still refuses');
select pg_temp.sign_out();

select * from finish();
rollback;
