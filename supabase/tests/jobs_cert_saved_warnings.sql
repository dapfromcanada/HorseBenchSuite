-- Audit D1 and D5 (Derek 2026-12-24): certification warnings warn, never block, show in every case
-- and are kept; a saved warning that names someone is kept only in job_cert_warnings, read by an
-- admin, the person named, and people with the certifications permission. Everything else keeps
-- the unnamed words. Everything is rolled back.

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
create function pg_temp.dana() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;
create function pg_temp.said(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

create temp table t_vals (k text primary key, v jsonb);
grant select, insert, update on t_vals to public;
create function pg_temp.keep(k text, v jsonb) returns void language sql as $$
  insert into t_vals values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.got(k text) returns jsonb language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.j(k text) returns uuid language sql as $$ select (v->>0)::uuid from t_vals where t_vals.k = $1 $$;
create function pg_temp.wo(k text, n integer) returns uuid language sql security definer as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.j(k) and w.number = n $$;
grant execute on function pg_temp.wo(text, integer) to public;
create function pg_temp.lockout() returns uuid language sql security definer as $$
  select id from public.certification_kinds where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Lockout/tagout' $$;
grant execute on function pg_temp.lockout() to public;
-- What a signed-in person reads of job_cert_warnings for a job.
create function pg_temp.seen(k text) returns bigint language sql as $$
  select count(*) from public.job_cert_warnings where job_id = pg_temp.j(k) $$;
-- What is kept, read as our side.
create function pg_temp.kept(k text) returns setof text language sql security definer as $$
  select source || ' | ' || coalesce(user_id::text, '-') || ' | ' || message from public.job_cert_warnings
  where job_id = pg_temp.j(k) order by created_at, source, message $$;
grant execute on function pg_temp.kept(text) to public;
create function pg_temp.body(k text, checkin uuid, done date, minutes int) returns jsonb language sql security definer as $$
  select jsonb_build_object(
    'id', checkin, 'client_id', 'd1000000-0000-4000-8000-000000000000', 'user_id', 'd1000000-0000-4000-8000-000000000005',
    'checkout_id', (select c.id from public.job_checkouts c where c.job_id = pg_temp.j(k) and c.state = 'out'), 'done_on', done,
    'time_entries', jsonb_build_array(jsonb_build_object('id', md5(checkin::text)::uuid, 'work_on', done, 'minutes', minutes)),
    'notes', '[]'::jsonb, 'photos', '[]'::jsonb) $$;
grant execute on function pg_temp.body(text, uuid, date, int) to public;

-- Priya: a, b (Hydraulic pump rebuild: Hydraulics repair and Lockout/tagout) for Tom today; c, an
-- Inspection (no certifications) whose work order 1 is given Lockout/tagout; d, an Inspection with a
-- work order 2 "Isolate" that needs Lockout/tagout.
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Saved warnings ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  cross join (values ('a', 'Hydraulic pump rebuild'), ('b', 'Hydraulic pump rebuild'), ('c', 'Inspection'),
                     ('d', 'Inspection')) g (k, type_name)
  join public.job_types t on t.client_id = c.client_id and t.name = g.type_name
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_vals (k, v) select right(description, 1), jsonb_build_array(id) from x;
select public.scheduling_assign(pg_temp.j(k), pg_temp.tom(), pg_temp.today(), null, null) from (values ('a'), ('b'), ('c'), ('d')) v (k);
select public.jobs_save_work_order(pg_temp.wo('c', 1), pg_temp.j('c'), 'Inspection', pg_temp.today(), null, null, null,
                                   array[pg_temp.lockout()]);
select public.jobs_save_work_order(null, pg_temp.j('d'), 'Isolate', pg_temp.today() + 3, null, null, null,
                                   array[pg_temp.lockout()]);
select public.jobs_save_work_order(null, pg_temp.j('d'), 'Nobody yet', pg_temp.today(), null, null, null,
                                   array[pg_temp.lockout()]);
select public.scheduling_set_supervisor(pg_temp.wo('d', 2), pg_temp.tom());
select pg_temp.sign_out();

-- Tom's Lockout/tagout ended yesterday (as our side; people's rules are people's tests).
update public.person_certifications set expires_on = pg_temp.today() - 1
where user_id = pg_temp.tom() and kind_id = pg_temp.lockout();

create temp table words as select
  format('Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.today())) as unnamed,
  format('Tom Kowalczyk can''t do this job on %s: Lockout/tagout expired on %s.', pg_temp.said(pg_temp.today()),
         pg_temp.said(pg_temp.today() - 1)) as named;
grant select on words to public;

-- ---------------------------------------------------------------- Mark done: unnamed on the job, the name kept apart
select pg_temp.sign_in(pg_temp.tom());
select lives_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('a'), pg_temp.today()),
                'mark done: allowed (warn, never block)');
select pg_temp.sign_out();
select is((select done_warnings from public.jobs where id = pg_temp.j('a')), (select array[unnamed] from words),
          'mark done: the job keeps "Nobody on this work order holds ..." and no name');
select is(array(select pg_temp.kept('a')), (select array['mark_done | ' || pg_temp.tom() || ' | ' || named] from words),
          'mark done: the name is kept in job_cert_warnings, for Tom');

-- ---------------------------------------------------------------- D1: the work order's own list
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.jobs_mark_done(%L, %L, 30, null)', pg_temp.j('c'), pg_temp.today()),
                'own list: an Inspection (no certifications in its type) is marked done');
select pg_temp.sign_out();
select is((select done_warnings from public.jobs where id = pg_temp.j('c')), (select array[unnamed] from words),
          'own list: work order 1''s own Lockout/tagout warns (the job type has none)');

-- ---------------------------------------------------------------- who reads the names
select pg_temp.sign_in(pg_temp.tom());
select is(pg_temp.seen('a'), 1::bigint, 'Tom (the person named) reads his own');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.seen('a'), 0::bigint, 'Marcus (tech, not named) reads none');
select is((select count(*) from public.job_cert_warnings), 0::bigint, 'Marcus reads no names at all');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.seen('a'), 1::bigint, 'Priya (office, certifications permission) reads it');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
select is(pg_temp.seen('a'), 1::bigint, 'Dana (admin) reads it');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.olive());
select is(pg_temp.seen('a'), 0::bigint, 'Olive (Other Shop) reads none of it');
select pg_temp.sign_out();
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', pg_temp.priya(), 'certifications', false)
on conflict (client_id, user_id, permission) do update set is_on = false;
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.seen('a'), 0::bigint, 'Priya with the certifications permission off reads none');
select is((select done_warnings from public.jobs where id = pg_temp.j('a')), (select array[unnamed] from words),
          'and still sees the unnamed warning on the job');
select pg_temp.sign_out();
update public.person_permissions set is_on = true where user_id = pg_temp.priya() and permission = 'certifications';

-- Only jobs' functions write it.
select pg_temp.sign_in(pg_temp.dana());
select throws_ok(format($$insert into public.job_cert_warnings (client_id, job_id, source, message) values (%L, %L, 'mark_done', 'Made up.')$$,
                        'd1000000-0000-4000-8000-000000000000', pg_temp.j('a')), '42501', null, 'an admin can''t add one');
select throws_ok(format($$update public.job_cert_warnings set message = 'Changed.' where job_id = %L$$, pg_temp.j('a')),
                 '42501', null, 'nor change one');
select throws_ok(format('delete from public.job_cert_warnings where job_id = %L', pg_temp.j('a')), '42501', null, 'nor remove one');
select throws_ok(format($$update public.work_orders set done_warnings = '{"Made up."}' where id = %L$$, pg_temp.wo('d', 3)),
                 '42501', 'Use Mark done or Cancel to change a work order''s status.', 'nor set a work order''s done warnings');
select pg_temp.sign_out();
select is((select count(*) from public.job_cert_warnings where job_id = pg_temp.j('a')), 1::bigint, 'still one, unchanged');
select ok(exists (select 1 from pg_trigger where tgrelid = 'public.job_cert_warnings'::regclass and tgname = 'jobs_rules_person'),
          'job_cert_warnings has the person rule (audit D3)');

-- ---------------------------------------------------------------- check-out and check-in of a job
select pg_temp.sign_in(pg_temp.tom());
select pg_temp.keep('packet', public.jobs_check_out(pg_temp.j('b'), 'tab-d5'));
select is(pg_temp.got('packet')->'warnings', (select jsonb_build_array(unnamed) from words),
          'check-out: the packet has the unnamed warning');
select is((select packet->'warnings' from public.job_checkouts where job_id = pg_temp.j('b') and state = 'out'),
          (select jsonb_build_array(unnamed) from words), 'and the kept packet too');
select pg_temp.keep('answer', public.jobs_check_in(pg_temp.body('b', 'c5000000-0000-4000-8000-0000000000b1', pg_temp.today(), 45)));
select pg_temp.sign_out();
select is(pg_temp.got('answer')->'warnings', (select jsonb_build_array(unnamed) from words),
          'check-in: the answer has the unnamed warning');
select is((select warnings from public.job_checkins where id = 'c5000000-0000-4000-8000-0000000000b1'), (select array[unnamed] from words),
          'check-in: kept unnamed with the check-in');
select is((select done_warnings from public.jobs where id = pg_temp.j('b')), (select array[unnamed] from words),
          'check-in applied: the job keeps it unnamed');
select is(array(select pg_temp.kept('b')),
          -- One test transaction: both rows have the same created_at, so they come in source order.
          (select array['check_in | ' || pg_temp.tom() || ' | ' || named, 'check_out | ' || pg_temp.tom() || ' | ' || named] from words),
          'the names are kept for the check-out and the check-in');

-- ---------------------------------------------------------------- nobody on a work order; Mark done on a work order
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo('d', 3)),
                'mark done on a work order with nobody on it: allowed');
select pg_temp.sign_out();
select is((select done_warnings from public.work_orders where id = pg_temp.wo('d', 3)),
          array[format('Warning: Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.today()))],
          'nobody on it: the warning is kept on the work order');
select is((select count(*) from public.job_cert_warnings where work_order_id = pg_temp.wo('d', 3)), 0::bigint,
          'and no name is kept (there is none)');

-- ---------------------------------------------------------------- work order 2: the day the work was done
-- Tom's Lockout/tagout now runs to tomorrow: fine today, lapsed on work order 2's day (today + 3).
update public.person_certifications set expires_on = pg_temp.today() + 1
where user_id = pg_temp.tom() and kind_id = pg_temp.lockout();
select pg_temp.sign_in(pg_temp.tom());
select pg_temp.keep('p2', public.jobs_check_out_work_order(pg_temp.wo('d', 2), 'tab-d5'));
select is(pg_temp.got('p2')->'warnings',
          jsonb_build_array(format('Warning: Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.today() + 3))),
          'work order 2 out: its day (today + 3) warns, unnamed');
select pg_temp.keep('a2', public.jobs_check_in(jsonb_build_object(
  'id', 'c5000000-0000-4000-8000-0000000000d2', 'client_id', 'd1000000-0000-4000-8000-000000000000', 'user_id', pg_temp.tom(),
  'checkout_id', pg_temp.got('p2')->>'checkout_id', 'done_on', pg_temp.today(),
  'time_entries', jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'minutes', 30)),
  'notes', '[]'::jsonb, 'photos', '[]'::jsonb, 'parts_used', '[]'::jsonb)));
select pg_temp.sign_out();
select is(pg_temp.got('a2')->>'outcome', 'applied', 'work order 2 checked in, done today: applied');
select is((select warnings from public.job_checkins where id = 'c5000000-0000-4000-8000-0000000000d2'), '{}'::text[],
          'done today, when Tom holds it: no warning (the done day counts, not the planned day)');
select is((select array[status] || done_warnings from public.work_orders where id = pg_temp.wo('d', 2)), array['done'],
          'work order 2 is done, with no warning kept');

select * from finish();
rollback;