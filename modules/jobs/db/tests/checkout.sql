-- Check-out (modules/jobs/SPEC.md Phase 2 "Tests": Check-out): Tom takes out a scheduled job he
-- is certified for on its day; someone else (Jordan, the office) is refused; an open job is
-- refused; a job whose cert lapses before its day is refused with scheduling's sentence; a second
-- check-out is refused. While out the job is frozen (edit, cancel, mark done, schedule changes);
-- recall (jobs_mark_recalled, scheduling's to call) puts it back to scheduled.
-- Dates are the shop's own (Grand River's time zone). Everything is rolled back.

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

-- People: Priya (office) ...02, Marcus (tech) ...03, Tom (tech) ...05, Jordan (tech, no certs) ...08,
-- Olive (Other Shop admin) d2...01.
create temp table t_jobs (k text primary key, id uuid);
grant select, insert on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;

-- Three Hydraulic pump rebuild jobs (Hydraulics repair + Lockout/tagout; Tom holds both, his
-- Lockout/tagout until today + 7), made as Priya: a and b scheduled for Tom, o left open.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Checkout test ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b'), ('o'), ('w')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs select right(description, 1), id from x;
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('a'),
                       'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today()), 'job a scheduled for Tom today');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('b'),
                       'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today() + 5), 'job b scheduled for Tom on today + 5');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', pg_temp.j('w'),
                       'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today() + 5), 'job w scheduled for Tom on today + 5 (slice 5.2)');
select pg_temp.sign_out();

create function pg_temp.out_sql(k text, device text) returns text language sql as $$
  select format('select public.jobs_check_out(%L, %L)', pg_temp.j(k), device)
$$;

-- ---------------------------------------------------------------- who and what may be taken out

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select throws_ok(pg_temp.out_sql('a', 'tab-1'), '42501', 'Only the person assigned to this job can take it out.',
                 'the office can''t take a job out');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000008');  -- Jordan, not assigned
select throws_ok(pg_temp.out_sql('a', 'tab-1'), '42501', 'Only the person assigned to this job can take it out.',
                 'Jordan (not assigned) can''t take it out');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop
select throws_ok(pg_temp.out_sql('a', 'tab-1'), '42501', 'This record belongs to another business.',
                 'another business can''t take it out');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
select throws_ok(pg_temp.out_sql('o', 'tab-1'), '23514', 'Only a scheduled job can be taken out.', 'an open job can''t be taken out');
select throws_ok(pg_temp.out_sql('a', '   '), '22023', 'This device has no id. Reload the app and try again.',
                 'a check-out with no device id is refused');
select pg_temp.sign_out();

-- Tom's Lockout/tagout now ends on today + 3, before job b's day (today + 5).
update public.person_certifications pc set expires_on = pg_temp.shop_today() + 3
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
-- Slice 5.2: certifications warn, never block (Derek 2026-12-19); the warning goes in the packet.
create temp table packet_w (p jsonb);
grant select, insert on packet_w to public;
select lives_ok(format('insert into packet_w select public.jobs_check_out(%L, %L)', pg_temp.j('w'), 'tab-w'),
                'a cert that lapses before the job''s day: allowed (warn, never block)');
select is((select p->'warnings' from packet_w),
          jsonb_build_array(format('Nobody on this work order holds Lockout/tagout on %s.', pg_temp.said(pg_temp.shop_today() + 5))),
          'the packet carries the warning, naming the cert and its date');
select is((select status from public.jobs where id = pg_temp.j('b')), 'scheduled', 'job b is still scheduled');

-- ---------------------------------------------------------------- Tom takes job a out

create temp table packet (p jsonb);
grant select, insert on packet to public;
select lives_ok(format('insert into packet select public.jobs_check_out(%L, %L)', pg_temp.j('a'), 'tab-1'),
                'Tom takes job a out on tab-1');
select is((select status from public.jobs where id = pg_temp.j('a')), 'checked_out', 'job a is checked_out');
select ok((select (p->>'checkout_id') is not null from packet), 'the packet has its checkout_id');
select is((select p->>'job_id' from packet), pg_temp.j('a')::text, 'the packet names the job');
select is((select p->>'work_on' from packet), pg_temp.shop_today()::text, 'the packet has the work day');
select is((select p->>'job_type' from packet), 'Hydraulic pump rebuild', 'and the job type');
select is((select p->>'customer' from packet), 'Brant Valley Pumps', 'and the customer');
select is((select p->'certifications' from packet), '["Hydraulics repair", "Lockout/tagout"]'::jsonb, 'and the certifications needed');
select results_eq(format($$select user_id, device_id, work_on, state from public.job_checkouts where job_id = %L$$, pg_temp.j('a')),
                  format($$values ('d1000000-0000-4000-8000-000000000005'::uuid, 'tab-1'::text, %L::date, 'out'::text)$$, pg_temp.shop_today()),
                  'the check-out row: Tom, tab-1, today, out');
select is((select packet from public.job_checkouts where job_id = pg_temp.j('a')), (select p from packet), 'the packet is kept as sent');
select throws_ok(pg_temp.out_sql('a', 'tab-2'), '23514', 'This job is already out on Tom Kowalczyk''s tablet.',
                 'a second check-out is refused');
select is((select count(*) from public.jobs_checkout_v1 where job_id = pg_temp.j('a')), 1::bigint, 'jobs_checkout_v1 shows job a out');
select is((select person_name from public.jobs_checkout_v1 where job_id = pg_temp.j('a')), 'Tom Kowalczyk', 'on Tom''s tablet');
select throws_ok($$insert into public.job_checkouts (job_id, user_id, device_id, work_on, packet)
                   select id, 'd1000000-0000-4000-8000-000000000005', 'x', current_date, '{}' from t_jobs where k = 'o'$$,
                 '42501', 'Field work is saved only by taking a job out and checking it in.', 'a plain insert of a check-out is refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- out means frozen

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select throws_ok(format('update public.jobs set description = %L where id = %L', 'Edited while out', pg_temp.j('a')),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'editing an out job is refused');
select throws_ok(format('select public.jobs_cancel(%L, null)', pg_temp.j('a')),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'cancelling it is refused');
select throws_ok(format('select public.jobs_mark_done(%L, %L, 60, null)', pg_temp.j('a'), pg_temp.shop_today()),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'marking it done online is refused');
select throws_ok(format('select public.jobs_mark_scheduled(%L)', pg_temp.j('a')),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'mark scheduled (a move) is refused');
select throws_ok(format('select public.jobs_mark_unscheduled(%L)', pg_temp.j('a')),
                 '23514', 'This job is out on Tom Kowalczyk''s tablet. Recall it first.', 'mark unscheduled is refused');
select throws_ok(format('update public.job_checkouts set device_id = %L where job_id = %L', 'tab-9', pg_temp.j('a')),
                 '42501', 'Field work is saved only by taking a job out and checking it in.', 'a plain change to a check-out is refused');
select is((select status from public.jobs where id = pg_temp.j('a')), 'checked_out', 'job a is still out');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- recall (scheduling's to call)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('a'), 'Mine'),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t recall');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('b'), 'Not out'),
                 '23514', 'This job isn''t out on a tablet.', 'recalling a job that isn''t out is refused');
-- Finding 57: a reason is required here too, not only in scheduling_recall (office could call this directly).
select throws_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('a'), '   '),
                 '23514', 'Say why you''re recalling it.', 'a blank reason is refused');
select throws_ok(format('select public.jobs_mark_recalled(%L, null)', pg_temp.j('a')),
                 '23514', 'Say why you''re recalling it.', 'no reason is refused');
select results_eq(format($$select c.state, j.status from public.job_checkouts c join public.jobs j on j.id = c.job_id where c.job_id = %L$$, pg_temp.j('a')),
                  $$values ('out'::text, 'checked_out'::text)$$, 'after those: the check-out is still out, the job still checked_out');
select lives_ok(format('select public.jobs_mark_recalled(%L, %L)', pg_temp.j('a'), '  Customer called  '), 'Priya recalls job a');
select is((select status from public.jobs where id = pg_temp.j('a')), 'scheduled', 'job a is scheduled again');
select results_eq(format($$select state, recall_reason, recalled_by from public.job_checkouts where job_id = %L$$, pg_temp.j('a')),
                  $$values ('recalled'::text, 'Customer called'::text, 'd1000000-0000-4000-8000-000000000002'::uuid)$$,
                  'the check-out is recalled, the reason trimmed, by Priya');
select ok((select recalled_at is not null from public.job_checkouts where job_id = pg_temp.j('a')), 'with the time');
select is((select user_id from public.scheduling_assignment_v1 where job_id = pg_temp.j('a')),
          'd1000000-0000-4000-8000-000000000005'::uuid, 'the assignment is untouched: still Tom');
select is((select count(*) from public.jobs_checkout_v1 where job_id = pg_temp.j('a')), 0::bigint, 'jobs_checkout_v1 no longer shows it');
select lives_ok(format('update public.jobs set description = %L where id = %L', 'Edited after recall', pg_temp.j('a')),
                'after the recall it can be edited again');
select pg_temp.sign_out();

-- ...and taken out again by Tom.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select lives_ok(pg_temp.out_sql('a', 'tab-2'), 'Tom takes job a out again, on tab-2');
select is((select count(*) from public.job_checkouts where job_id = pg_temp.j('a')), 2::bigint, 'two check-outs kept: the recalled one and this one');
select pg_temp.sign_out();

-- checked_out is a status now; anything else still isn't (status.sql's own check used checked_out
-- as its "odd" status: that one waits for Derek's OK to change).
select throws_ok(
  $$insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description, status)
    select c.client_id, 9004, c.id, s.id, t.id, 'Odd status', 'paused'
    from public.customers c join public.customer_sites s on s.customer_id = c.id
    join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
    where c.name = 'Cambridge Conveyor Co.'$$,
  '23514', null, 'a status that isn''t open, scheduled, checked_out, done or cancelled is refused');

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive
-- Counted as rows that aren't Other Shop's own (the seed gives Other Shop check-outs of its own).
select is((select count(*) from public.job_checkouts where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint, 'Other Shop sees none of Grand River''s check-outs');
select is((select count(*) from public.job_checkouts where job_id in (select id from t_jobs)), 0::bigint, 'nor the ones this test made');
select is((select count(*) from public.jobs_checkout_v1 where job_id not in (select id from public.jobs)), 0::bigint, 'nor in jobs_checkout_v1');
select pg_temp.sign_out();

select * from finish();
rollback;
