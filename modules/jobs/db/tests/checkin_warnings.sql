-- Slice 5.2, check-in (overseer's mail 2026-12-20 "checkin"): a certification problem never stops
-- a check-in or sends it to review on its own; it's kept as a warning with the check-in
-- (job_checkins.warnings) and, when applied, with the job (jobs.done_warnings). The answer has
-- "warnings" only when there is one. Other needs-review reasons still apply, with the warning kept.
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
create function pg_temp.said(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

-- Jobs p, q, r: Hydraulic pump rebuild (Hydraulics repair + Lockout/tagout) for Tom today, out on tab-1.
create temp table t_jobs (k text primary key, id uuid, checkout_id uuid);
grant select, insert, update on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;
create function pg_temp.co(k text) returns uuid language sql as $$ select checkout_id from t_jobs where t_jobs.k = $1 $$;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Checkin warning ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('p'), ('q'), ('r')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null) from t_jobs;
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
update t_jobs set checkout_id = (public.jobs_check_out(id, 'tab-1')->>'checkout_id')::uuid;
select pg_temp.sign_out();

create function pg_temp.body(k text, checkin uuid, done date, minutes int) returns jsonb language sql as $$
  select jsonb_build_object(
    'id', checkin, 'client_id', 'd1000000-0000-4000-8000-000000000000', 'user_id', 'd1000000-0000-4000-8000-000000000005',
    'checkout_id', pg_temp.co(k), 'done_on', done,
    'time_entries', jsonb_build_array(jsonb_build_object('id', md5(checkin::text)::uuid, 'work_on', done, 'minutes', minutes)),
    'notes', '[]'::jsonb, 'photos', '[]'::jsonb)
$$;
create temp table answers (k text, a jsonb);
grant select, insert on answers to public;

-- ---------------------------------------------------------------- certified: no warning

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
insert into answers select 'r', public.jobs_check_in(pg_temp.body('r', 'c3000000-0000-4000-8000-00000000000a', pg_temp.shop_today(), 30));
select pg_temp.sign_out();
select is((select a from answers where k = 'r'),
          jsonb_build_object('checkin_id', 'c3000000-0000-4000-8000-00000000000a', 'outcome', 'applied', 'problems', '[]'::jsonb),
          'certified: applied, and the answer has no warnings key');
select is((select warnings from public.job_checkins where id = 'c3000000-0000-4000-8000-00000000000a'), '{}'::text[],
          'the check-in keeps no warning');
select is((select done_warnings from public.jobs where id = pg_temp.j('r')), '{}'::text[], 'nor the job');

-- ---------------------------------------------------------------- a lapsed certification: applied, warned

update public.person_certifications pc set expires_on = pg_temp.shop_today() - 1
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
create temp table expect as
  select format('Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.shop_today())) as w;
grant select on expect to public;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
insert into answers select 'p', public.jobs_check_in(pg_temp.body('p', 'c3000000-0000-4000-8000-00000000000b', pg_temp.shop_today(), 75));
select is((select a->>'outcome' from answers where k = 'p'), 'applied', 'a lapsed certification alone: applied');
select is((select a->'problems' from answers where k = 'p'), '[]'::jsonb, 'with no problems');
select is((select a->'warnings' from answers where k = 'p'), (select jsonb_build_array(w) from expect), 'and the warning in the answer');
select is((select public.jobs_check_in(pg_temp.body('p', 'c3000000-0000-4000-8000-00000000000b', pg_temp.shop_today(), 75))),
          (select a from answers where k = 'p'), 'sent twice: the same answer, warning included');
select pg_temp.sign_out();
select is((select warnings from public.job_checkins where id = 'c3000000-0000-4000-8000-00000000000b'),
          (select array[w] from expect), 'the check-in keeps the warning');
select results_eq(format('select status, labour_minutes, done_warnings from public.jobs where id = %L', pg_temp.j('p')),
                  format('select %L::text, 75, array[%L]::text[]', 'done', (select w from expect)),
                  'the job is done, 75 minutes, and keeps the warning');

-- ---------------------------------------------------------------- another reason: needs review, the warning still kept

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
insert into answers select 'q', public.jobs_check_in(pg_temp.body('q', 'c3000000-0000-4000-8000-00000000000c', pg_temp.shop_today() + 1, 20));
select pg_temp.sign_out();
select is((select a->>'outcome' from answers where k = 'q'), 'needs_review', 'a done day after today: needs review');
select is((select a->'problems' from answers where k = 'q'),
          jsonb_build_array(format('The done day (%s) is outside the time this job was out.', pg_temp.said(pg_temp.shop_today() + 1))),
          'only the done day is a problem (the certification isn''t, on the day after either)');
select is((select warnings from public.job_checkins where id = 'c3000000-0000-4000-8000-00000000000c'),
          array[format('Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.shop_today() + 1))],
          'the warning is kept with the check-in');
select results_eq(format('select status, done_warnings from public.jobs where id = %L', pg_temp.j('q')),
                  $$values ('checked_out'::text, '{}'::text[])$$, 'the job is unchanged: still out, no warning on it');

-- ---------------------------------------------------------------- only check-in writes it

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select throws_ok(format('update public.job_checkins set warnings = %L where id = %L', '{}', 'c3000000-0000-4000-8000-00000000000b'),
                 '42501', 'Field work is saved only by taking a job out and checking it in.', 'an app user can''t change a check-in''s warnings');
select is((select warnings from public.job_checkins where id = 'c3000000-0000-4000-8000-00000000000b'),
          (select array[w] from expect), 'Priya reads the warning');
select pg_temp.sign_out();

select * from finish();
rollback;
