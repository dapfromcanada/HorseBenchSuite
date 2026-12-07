-- Check-in (modules/jobs/SPEC.md Phase 2 "Tests": Check-in): applied (job done, minutes summed,
-- note and photo once); the same check-in sent twice changes nothing; each needs-review case is
-- saved with the job unchanged and the reason named (done day outside the check-out, before or
-- after; a failed certification check on the done day; recalled before it arrived); a missing photo
-- refuses the whole check-in; another business's (or person's) check-in is refused; the office's
-- review never changes the job; the photo folder is behind the business wall.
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

-- Jobs a..f, Hydraulic pump rebuild (Hydraulics repair + Lockout/tagout), all scheduled for Tom
-- today, made as Priya. Tom then takes each one out on tab-1.
create temp table t_jobs (k text primary key, id uuid, checkout_id uuid);
grant select, insert, update on t_jobs to public;
create function pg_temp.j(k text) returns uuid language sql as $$ select id from t_jobs where t_jobs.k = $1 $$;
create function pg_temp.co(k text) returns uuid language sql as $$ select checkout_id from t_jobs where t_jobs.k = $1 $$;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Checkin test ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b'), ('c'), ('d'), ('e'), ('f')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(id, 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null) from t_jobs;
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
update t_jobs set checkout_id = (public.jobs_check_out(id, 'tab-1')->>'checkout_id')::uuid;
select is((select count(*) from public.jobs where id in (select id from t_jobs) and status = 'checked_out'), 6::bigint,
          'Tom has jobs a to f out');
select pg_temp.sign_out();

-- A check-in body as the tablet sends it. Ids are fixed per test so a resend is the same one.
create function pg_temp.body(k text, checkin uuid, done date, minutes int[], note text, photo uuid,
                             client uuid default 'd1000000-0000-4000-8000-000000000000',
                             person uuid default 'd1000000-0000-4000-8000-000000000005') returns jsonb
language sql as $$
  select jsonb_build_object(
    'id', checkin, 'client_id', client, 'user_id', person, 'checkout_id', pg_temp.co(k), 'done_on', done,
    'time_entries', coalesce((select jsonb_agg(jsonb_build_object(
                                 'id', md5(checkin::text || i)::uuid, 'work_on', done, 'minutes', m) order by i)
                              from unnest(minutes) with ordinality u (m, i)), '[]'),
    'notes', case when note is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object(
               'id', md5(checkin::text || 'note')::uuid, 'body', note, 'written_at', now())) end,
    'photos', case when photo is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object(
                'id', photo, 'taken_at', now(), 'caption', 'Pump, after')) end)
$$;
create function pg_temp.send(b jsonb) returns text language sql as $$
  select format('select public.jobs_check_in(%L::jsonb)', b)
$$;
create temp table answers (k text, a jsonb);
grant select, insert on answers to public;

-- The photo the tablet uploaded first (storage, own folder), as the sync does: photos, then check-in.
insert into storage.objects (bucket_id, name)
values ('job-photos', 'd1000000-0000-4000-8000-000000000000/' || pg_temp.j('a') || '/aaaaaaaa-0000-4000-8000-00000000000a.jpg');

-- ---------------------------------------------------------------- applied: job a

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select lives_ok(format('insert into answers select %L, public.jobs_check_in(%L::jsonb)', 'a',
                       pg_temp.body('a', 'c0000000-0000-4000-8000-00000000000a', pg_temp.shop_today(), array[120, 90],
                                    'Replaced the seals.', 'aaaaaaaa-0000-4000-8000-00000000000a')),
                'Tom checks job a in');
select is((select a from answers where k = 'a'),
          '{"checkin_id": "c0000000-0000-4000-8000-00000000000a", "outcome": "applied", "problems": []}'::jsonb,
          'the answer: applied, no problems');
select results_eq(format('select status, done_on, labour_minutes, done_by from public.jobs where id = %L', pg_temp.j('a')),
                  format($$values ('done'::text, %L::date, 210, 'd1000000-0000-4000-8000-000000000005'::uuid)$$, pg_temp.shop_today()),
                  'job a: done today, 120 + 90 = 210 minutes, by Tom');
select results_eq(format('select state, checked_in_at is not null from public.job_checkouts where id = %L', pg_temp.co('a')),
                  $$values ('checked_in'::text, true)$$, 'the check-out is checked_in, with the time');
select is((select count(*) from public.job_time_entries where job_id = pg_temp.j('a')), 2::bigint, 'two time entries');
select is((select count(*) from public.job_notes where job_id = pg_temp.j('a')), 1::bigint, 'one note');
select is((select body from public.job_notes where job_id = pg_temp.j('a')), 'Replaced the seals.', 'the note as written');
select is((select storage_path from public.job_photos where job_id = pg_temp.j('a')),
          'd1000000-0000-4000-8000-000000000000/' || pg_temp.j('a') || '/aaaaaaaa-0000-4000-8000-00000000000a.jpg',
          'one photo, at <client_id>/<job_id>/<id>.jpg');

-- The same check-in again (the tablet lost signal before the answer): the same answer, nothing doubled.
select is((select public.jobs_check_in(pg_temp.body('a', 'c0000000-0000-4000-8000-00000000000a', pg_temp.shop_today(),
                                                    array[120, 90], 'Replaced the seals.', 'aaaaaaaa-0000-4000-8000-00000000000a'))),
          (select a from answers where k = 'a'), 'sent twice: the same answer');
select is((select count(*) from public.job_checkins where checkout_id = pg_temp.co('a')), 1::bigint, 'one check-in');
select is((select count(*) from public.job_time_entries where job_id = pg_temp.j('a')), 2::bigint, 'still two time entries');
select is((select count(*) from public.job_notes where job_id = pg_temp.j('a')), 1::bigint, 'still one note');
select is((select count(*) from public.job_photos where job_id = pg_temp.j('a')), 1::bigint, 'still one photo');
select is((select labour_minutes from public.jobs where id = pg_temp.j('a')), 210, 'still 210 minutes');

-- ---------------------------------------------------------------- a photo that didn't upload: job b

select throws_ok(pg_temp.send(pg_temp.body('b', 'c0000000-0000-4000-8000-0000000000b1', pg_temp.shop_today(), array[60],
                                           null, 'bbbbbbbb-0000-4000-8000-00000000000b')),
                 'P0002', 'A photo didn''t upload. It will try again.', 'a missing photo refuses the whole check-in');
select is((select count(*) from public.job_checkins where checkout_id = pg_temp.co('b')), 0::bigint, 'nothing saved');
select is((select count(*) from public.job_time_entries where job_id = pg_temp.j('b')), 0::bigint, 'not even the time');

-- ---------------------------------------------------------------- needs review: done day after today (b)

select is((select public.jobs_check_in(pg_temp.body('b', 'c0000000-0000-4000-8000-0000000000b2', pg_temp.shop_today() + 1,
                                                    array[60], 'Done tomorrow?', null))),
          jsonb_build_object('checkin_id', 'c0000000-0000-4000-8000-0000000000b2', 'outcome', 'needs_review',
                             'problems', jsonb_build_array(format('The done day (%s) is outside the time this job was out.',
                                                                  pg_temp.said(pg_temp.shop_today() + 1)))),
          'a done day after today: needs review, the reason named');
select results_eq(format('select status, done_on, labour_minutes from public.jobs where id = %L', pg_temp.j('b')),
                  $$values ('checked_out'::text, null::date, null::integer)$$, 'job b unchanged: still out, not done');
select is((select state from public.job_checkouts where id = pg_temp.co('b')), 'out', 'its check-out is still out');
select is((select count(*) from public.job_time_entries where job_id = pg_temp.j('b')), 1::bigint, 'the time is kept');
select is((select count(*) from public.job_notes where job_id = pg_temp.j('b')), 1::bigint, 'the note is kept');
select is((select outcome from public.job_checkins where id = 'c0000000-0000-4000-8000-0000000000b2'), 'needs_review',
          'saved as needs_review');

-- ---------------------------------------------------------------- needs review: done day before the check-out (c)

select is((select public.jobs_check_in(pg_temp.body('c', 'c0000000-0000-4000-8000-00000000000c', pg_temp.shop_today() - 1,
                                                    array[45], null, null))->'problems'),
          jsonb_build_array(format('The done day (%s) is outside the time this job was out.', pg_temp.said(pg_temp.shop_today() - 1))),
          'a done day before the check-out day: needs review, the reason named');
select is((select status from public.jobs where id = pg_temp.j('c')), 'checked_out', 'job c unchanged');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- needs review: recalled before it arrived (e)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya recalls job e
select public.jobs_mark_recalled(pg_temp.j('e'), 'Customer called');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select public.jobs_check_in(pg_temp.body('e', 'c0000000-0000-4000-8000-00000000000e', pg_temp.shop_today(),
                                                    array[30], 'Got there anyway.', null))->'problems'),
          jsonb_build_array(format('This job was recalled on %s before this work arrived.', pg_temp.said(pg_temp.shop_today()))),
          'recalled before it arrived: needs review, the reason named');
select is((select status from public.jobs where id = pg_temp.j('e')), 'scheduled', 'job e unchanged: scheduled');
select is((select state from public.job_checkouts where id = pg_temp.co('e')), 'recalled', 'its check-out stays recalled');
select is((select count(*) from public.job_notes where job_id = pg_temp.j('e')), 1::bigint, 'the note is kept');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- needs review: not certified on the done day (d)

-- Tom's Lockout/tagout now ended yesterday.
update public.person_certifications pc set expires_on = pg_temp.shop_today() - 1
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select public.jobs_check_in(pg_temp.body('d', 'c0000000-0000-4000-8000-00000000000d', pg_temp.shop_today(),
                                                    array[100], null, null))->'problems'),
          jsonb_build_array(format('Tom Kowalczyk''s Lockout/tagout expired on %s. This job can''t be marked done for that day.',
                                   pg_temp.said(pg_temp.shop_today() - 1))),
          'not certified on the done day: needs review, with mark done''s sentence');
select results_eq(format('select status, labour_minutes from public.jobs where id = %L', pg_temp.j('d')),
                  $$values ('checked_out'::text, null::integer)$$, 'job d unchanged');

-- ---------------------------------------------------------------- someone else's work: refused

select throws_ok(pg_temp.send(pg_temp.body('f', 'c0000000-0000-4000-8000-0000000000f1', pg_temp.shop_today(), array[10], null, null,
                                           client => 'd2000000-0000-4000-8000-000000000000')),
                 '42501', 'This work belongs to someone else. It''s kept on this tablet; ask the office.',
                 'a check-in naming another business is refused');
select throws_ok(pg_temp.send(pg_temp.body('f', 'c0000000-0000-4000-8000-0000000000f2', pg_temp.shop_today(), array[10], null, null,
                                           person => 'd1000000-0000-4000-8000-000000000008')),
                 '42501', 'This work belongs to someone else. It''s kept on this tablet; ask the office.',
                 'a check-in naming another person is refused');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000008');  -- Jordan sends Tom's check-out
select throws_ok(pg_temp.send(pg_temp.body('f', 'c0000000-0000-4000-8000-0000000000f3', pg_temp.shop_today(), array[10], null, null,
                                           person => 'd1000000-0000-4000-8000-000000000008')),
                 '42501', 'This work belongs to someone else. It''s kept on this tablet; ask the office.',
                 'someone who didn''t take the job out is refused');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop
select throws_ok(pg_temp.send(pg_temp.body('f', 'c0000000-0000-4000-8000-0000000000f4', pg_temp.shop_today(), array[10], null, null)),
                 '42501', 'This work belongs to someone else. It''s kept on this tablet; ask the office.',
                 'another business''s check-in is refused');
select throws_ok(format('select public.jobs_review_field_work(%L, null)', 'c0000000-0000-4000-8000-0000000000b2'),
                 '42501', 'This record belongs to another business.', 'another business can''t review it');
-- Counted as rows that aren't Other Shop's own (the seed gives Other Shop field work of its own).
select is((select count(*) from public.job_checkins where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint, 'Other Shop sees no Grand River check-ins');
select is((select count(*) from public.job_time_entries where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint, 'nor time entries');
select is((select count(*) from public.job_notes where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint, 'nor notes');
select is((select count(*) from public.job_photos where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint, 'nor photos');
select is((select count(*) from public.jobs_field_work_v1 where job_id not in (select id from public.jobs)), 0::bigint,
          'nor field work on any job that isn''t Other Shop''s');
select is((select count(*) from public.jobs_field_work_v1 where job_id in (select id from t_jobs)), 0::bigint, 'nor on the jobs this test made');
select is((select count(*) from storage.objects where bucket_id = 'job-photos' and name not like 'd2000000-0000-4000-8000-000000000000/%'),
          0::bigint, 'nor photo files outside its own folder');
select throws_like(format($$insert into storage.objects (bucket_id, name) values ('job-photos', %L)$$,
                          'd1000000-0000-4000-8000-000000000000/' || pg_temp.j('f') || '/ffffffff-0000-4000-8000-00000000000f.jpg'),
                   '%row-level security%', 'and can''t put a file in Grand River''s folder');
select pg_temp.sign_out();
select is((select count(*) from public.job_checkins where checkout_id = pg_temp.co('f')), 0::bigint, 'nothing saved for job f');
select is((select status from public.jobs where id = pg_temp.j('f')), 'checked_out', 'job f still out');

-- ---------------------------------------------------------------- field work, as the Job page reads it

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select results_eq(format($$select kind, needs_review, minutes from public.jobs_field_work_v1 where job_id = %L order by kind, minutes desc$$, pg_temp.j('a')),
                  $$values ('note'::text, false, null::integer), ('photo', false, null), ('time', false, 120), ('time', false, 90)$$,
                  'job a''s field work: applied');
select results_eq(format($$select kind, needs_review, minutes from public.jobs_field_work_v1 where job_id = %L order by kind$$, pg_temp.j('b')),
                  $$values ('note'::text, true, null::integer), ('time', true, 60)$$,
                  'job b''s field work: kept, marked needs review');
select is((select problems from public.jobs_field_work_v1 where job_id = pg_temp.j('b') and kind = 'time'),
          array[format('The done day (%s) is outside the time this job was out.', pg_temp.said(pg_temp.shop_today() + 1))],
          'with the reasons');
select is((select count(*) from public.job_photos where storage_path like '%' || pg_temp.j('a') || '%'), 1::bigint,
          'Grand River sees its own photo row');
select is((select count(*) from storage.objects where bucket_id = 'job-photos'), 1::bigint, 'and its own photo file');

-- ---------------------------------------------------------------- the office's review never changes the job

select throws_ok($$insert into public.job_checkins (id, checkout_id, outcome, done_on) values (gen_random_uuid(), null, 'applied', current_date)$$,
                 '42501', 'Field work is saved only by taking a job out and checking it in.', 'a plain insert of a check-in is refused');
select throws_ok(format('update public.job_checkins set outcome = %L where id = %L', 'applied', 'c0000000-0000-4000-8000-0000000000b2'),
                 '42501', 'Field work is saved only by taking a job out and checking it in.', 'a plain change to a check-in is refused');
select throws_ok(format('delete from public.job_notes where job_id = %L', pg_temp.j('a')),
                 '42501', 'Field work is saved only by taking a job out and checking it in.', 'a plain delete of a note is refused');
select throws_ok(format('select public.jobs_review_field_work(%L, null)', 'c0000000-0000-4000-8000-00000000000a'),
                 '23514', 'This check-in doesn''t need review.', 'an applied check-in can''t be reviewed');
select lives_ok(format('select public.jobs_review_field_work(%L, %L)', 'c0000000-0000-4000-8000-0000000000b2', '  Rescheduled with Tom  '),
                'Priya marks job b''s check-in reviewed');
select results_eq(format('select reviewed_by, review_note, reviewed_at is not null from public.job_checkins where id = %L',
                         'c0000000-0000-4000-8000-0000000000b2'),
                  $$values ('d1000000-0000-4000-8000-000000000002'::uuid, 'Rescheduled with Tom'::text, true)$$,
                  'reviewed by Priya, the note trimmed, with the time');
select is((select status from public.jobs where id = pg_temp.j('b')), 'checked_out', 'job b is still out: review never changes the job');
select throws_ok(format('select public.jobs_review_field_work(%L, null)', 'c0000000-0000-4000-8000-0000000000b2'),
                 '23514', 'This check-in is already reviewed.', 'reviewing it twice is refused');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
select throws_ok(format('select public.jobs_review_field_work(%L, null)', 'c0000000-0000-4000-8000-00000000000c'),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t review');
select pg_temp.sign_out();

-- Audited: the check-in and job a's change to done.
select ok(exists (select 1 from public.audit_log where table_name = 'job_checkins' and row_id = 'c0000000-0000-4000-8000-00000000000a'),
          'the check-in is in the audit log');
select ok(exists (select 1 from public.audit_log where table_name = 'job_time_entries'), 'time entries are audited');

select * from finish();
rollback;
