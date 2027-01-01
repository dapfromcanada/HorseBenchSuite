-- Check-in (modules/jobs/SPEC.md Phase 2 "Tests": Check-in): applied (job done, minutes summed,
-- note and photo once); the same check-in sent twice changes nothing; each needs-review case is
-- saved with the job unchanged and the reason named (done day outside the check-out, before or
-- after; recalled before it arrived; a certification problem is a warning, slice 5.2); a missing photo
-- refuses the whole check-in; another business's (or person's) check-in is refused; the office's
-- review never changes the job; the photo folder is behind the business wall.
-- Phase 3 (slice k): parts in the packet (inventory on only) and parts used landing once with the
-- check-in; a refused part line makes it needs review, named, nothing lost.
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

-- ---------------------------------------------------------------- not certified on the done day (d): a warning
-- Slice 5.2: certifications warn, never block (Derek 2026-12-19; overseer 2026-12-20): applied,
-- the warning kept with the check-in and the job.

-- Tom's Lockout/tagout now ended yesterday.
update public.person_certifications pc set expires_on = pg_temp.shop_today() - 1
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select public.jobs_check_in(pg_temp.body('d', 'c0000000-0000-4000-8000-00000000000d', pg_temp.shop_today(),
                                                    array[100], null, null))),
          jsonb_build_object('checkin_id', 'c0000000-0000-4000-8000-00000000000d', 'outcome', 'applied', 'problems', '[]'::jsonb,
                             'warnings', jsonb_build_array(format('Nobody on this work order holds Lockout/tagout on %s.',
                                                                  pg_temp.said(pg_temp.shop_today())))),
          'not certified on the done day: applied, with the warning (warn, never block)');
select results_eq(format('select status, labour_minutes from public.jobs where id = %L', pg_temp.j('d')),
                  $$values ('done'::text, 100)$$, 'job d done, 100 minutes');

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
-- Job a's folder only: the seed may put other Grand River photo files in the bucket (2026-12-31).
select is((select count(*) from storage.objects where bucket_id = 'job-photos'
             and name like 'd1000000-0000-4000-8000-000000000000/' || pg_temp.j('a') || '/%'), 1::bigint, 'and its own photo file');
select is((select count(*) from storage.objects where bucket_id = 'job-photos' and name not like 'd1000000-0000-4000-8000-000000000000/%'),
          0::bigint, 'and no photo file outside Grand River''s folder');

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

-- ---------------------------------------------------------------- Phase 3: parts (slice k)
-- jobs SPEC "Phase 3: parts on the tablet", Tests "Check-in with parts". The seam agreed with
-- inventory 2026-12-09: the packet's `parts` only with the add-on on; parts_used passed to
-- inventory_apply_checkin inside this one transaction; a refused line (42501) makes the check-in
-- needs review, naming it, with the lines kept on job_checkins.parts_used. The seed's SK-220
-- (6450 each) and HYD-OIL-46 (925 a litre) in Grand River's "Shop".
-- Jobs g (both parts used), h (a part that isn't this business's), i (nothing used: the
-- allocation goes back), k (inventory off): Hydraulic pump rebuild for Tom today.

create temp table parts_ref as
  select (select id from public.inventory_items where client_id = 'd1000000-0000-4000-8000-000000000000' and part_number = 'SK-220') as sk,
         (select id from public.inventory_items where client_id = 'd1000000-0000-4000-8000-000000000000' and part_number = 'HYD-OIL-46') as oil,
         (select id from public.inventory_locations where client_id = 'd1000000-0000-4000-8000-000000000000' and name = 'Shop') as shop;
grant select on parts_ref to public;
-- Tom's Lockout/tagout was ended yesterday for job d above: valid again for these jobs.
update public.person_certifications pc set expires_on = pg_temp.shop_today() + 30
from public.certification_kinds k
where k.id = pc.kind_id and k.name = 'Lockout/tagout' and pc.user_id = 'd1000000-0000-4000-8000-000000000005';
select ok((select sk is not null and oil is not null and shop is not null from parts_ref), 'the seed has SK-220 and HYD-OIL-46 in Shop');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Checkin test ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('g'), ('h'), ('i'), ('k')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into t_jobs (k, id) select right(description, 1), id from x;
select public.scheduling_assign(pg_temp.j(k), 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null)
from (values ('g'), ('h'), ('i'), ('k')) v (k);
select public.inventory_allocate(pg_temp.j('g'), (select sk from parts_ref), 1, (select shop from parts_ref));
select public.inventory_allocate(pg_temp.j('g'), (select oil from parts_ref), 4, (select shop from parts_ref));
select public.inventory_allocate(pg_temp.j('i'), (select sk from parts_ref), 1, (select shop from parts_ref));
select pg_temp.sign_out();

create temp table parts_packets (k text, p jsonb);
grant select, insert on parts_packets to public;
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
insert into parts_packets select k, public.jobs_check_out(pg_temp.j(k), 'tab-1') from (values ('g'), ('h'), ('i')) v (k);
update t_jobs t set checkout_id = (p.p->>'checkout_id')::uuid from parts_packets p where p.k = t.k;
select pg_temp.sign_out();

-- The packet.
select ok((select p ? 'parts' from parts_packets where k = 'g'), 'with inventory on, the packet has parts');
select results_eq($$select a->>'part_number', (a->>'qty')::numeric, a->>'unit'
                    from parts_packets, jsonb_array_elements(p->'parts'->'allocated') a where k = 'g' order by 1$$,
                  $$values ('HYD-OIL-46'::text, 4::numeric, 'L'::text), ('SK-220', 1, 'each')$$,
                  'the packet carries the parts on the job: SK-220 x 1, HYD-OIL-46 x 4 L');
select ok((select jsonb_array_length(p->'parts'->'list') > 0 from parts_packets where k = 'g'), 'and the parts list');
select ok((select not exists (select 1 from jsonb_array_elements(p->'parts'->'list') l where l ? 'cost_cents' or l ? 'price_cents')
           from parts_packets where k = 'g'), 'with no costs or prices');
select is((select p->'parts'->'allocated' from parts_packets where k = 'h'), '[]'::jsonb, 'a job with no parts: allocated is [], not null');
select ok((select packet ? 'parts' from public.job_checkouts where id = pg_temp.co('g')), 'the kept packet has them too');

-- A body with parts lines (ids fixed per line, as the tablet makes them).
create function pg_temp.with_parts(b jsonb, lines jsonb) returns jsonb language sql as $$
  select b || jsonb_build_object('parts_used', lines)
$$;
create temp table g_lines as select jsonb_build_array(
  jsonb_build_object('id', 'e0000000-0000-4000-8000-0000000000a1', 'item_id', (select sk from parts_ref), 'qty', 1),
  jsonb_build_object('id', 'e0000000-0000-4000-8000-0000000000a2', 'item_id', (select oil from parts_ref), 'qty', 4)) as l;
grant select on g_lines to public;

-- Applied: both parts land on job g once, at the price that day.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
insert into answers select 'g', public.jobs_check_in(pg_temp.with_parts(
  pg_temp.body('g', 'c0000000-0000-4000-8000-0000000000a7', pg_temp.shop_today(), '{90}', null, null), (select l from g_lines)));
select pg_temp.sign_out();
select is((select a from answers where k = 'g'),
          jsonb_build_object('checkin_id', 'c0000000-0000-4000-8000-0000000000a7', 'outcome', 'applied', 'problems', '[]'::jsonb),
          'job g''s check-in with parts is applied');
select is((select status from public.jobs where id = pg_temp.j('g')), 'done', 'job g is done');
select is((select parts_used from public.job_checkins where id = 'c0000000-0000-4000-8000-0000000000a7'), (select l from g_lines),
          'the parts lines are kept on the check-in as sent');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya reads what landed
select results_eq(format($$select part_number, qty, price_cents, checkin_id from public.inventory_job_parts_v1
                           where job_id = %L and kind = 'use' order by part_number$$, pg_temp.j('g')),
                  $$values ('HYD-OIL-46'::text, 4::numeric, 925, 'c0000000-0000-4000-8000-0000000000a7'::uuid),
                           ('SK-220', 1, 6450, 'c0000000-0000-4000-8000-0000000000a7')$$,
                  'used on job g: SK-220 x 1 at 6450 and HYD-OIL-46 x 4 at 925, from this check-in');
select is((select count(*) from public.inventory_job_parts_v1 where job_id = pg_temp.j('g') and kind = 'return'), 0::bigint,
          'everything allocated was used: nothing returned');
select pg_temp.sign_out();

-- The same check-in twice: the first answer, nothing doubled.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(public.jobs_check_in(pg_temp.with_parts(
            pg_temp.body('g', 'c0000000-0000-4000-8000-0000000000a7', pg_temp.shop_today(), '{90}', null, null), (select l from g_lines))),
          (select a from answers where k = 'g'), 'the same check-in again: the first answer');
-- The same lines under a new check-in id (a tablet retrying): saved as needs review, no part twice.
select is(public.jobs_check_in(pg_temp.with_parts(
            pg_temp.body('g', 'c0000000-0000-4000-8000-0000000000a8', pg_temp.shop_today(), '{}', null, null), (select l from g_lines)))->>'outcome',
          'needs_review', 'the same lines under a new check-in id: needs review (already checked in)');
select pg_temp.sign_out();
select is((select count(*) from public.inventory_moves where id in ('e0000000-0000-4000-8000-0000000000a1', 'e0000000-0000-4000-8000-0000000000a2')),
          2::bigint, 'each tablet line is one move, however often it is sent');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select sum(qty) from public.inventory_job_parts_v1 where job_id = pg_temp.j('g') and kind = 'use'), 5::numeric,
          'job g still has 5 used in all (1 + 4): nothing doubled');
select pg_temp.sign_out();

-- A refused line: a part that isn't this business's. The check-in is kept as needs review, naming it.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(public.jobs_check_in(pg_temp.with_parts(
            pg_temp.body('h', 'c0000000-0000-4000-8000-0000000000a9', pg_temp.shop_today(), '{60}', 'Fitted a seal', null),
            jsonb_build_array(jsonb_build_object('id', 'e0000000-0000-4000-8000-0000000000a3', 'item_id', (select sk from parts_ref), 'qty', 1),
                              jsonb_build_object('id', 'e0000000-0000-4000-8000-0000000000a4', 'item_id', 'f9999999-0000-4000-8000-000000000001', 'qty', 1)))),
          jsonb_build_object('checkin_id', 'c0000000-0000-4000-8000-0000000000a9', 'outcome', 'needs_review',
                             'problems', jsonb_build_array('A part on this check-in isn''t in this business.')),
          'a part that isn''t in this business: needs review, named');
select pg_temp.sign_out();
select is((select status from public.jobs where id = pg_temp.j('h')), 'checked_out', 'job h is not done: still out');
select is((select jsonb_array_length(parts_used) from public.job_checkins where id = 'c0000000-0000-4000-8000-0000000000a9'), 2,
          'both lines are kept on the check-in: nothing lost');
select is((select count(*) from public.job_time_entries where checkin_id = 'c0000000-0000-4000-8000-0000000000a9'), 1::bigint,
          'and the time');
select is((select count(*) from public.job_notes where checkin_id = 'c0000000-0000-4000-8000-0000000000a9'), 1::bigint,
          'and the note');
select is((select count(*) from public.inventory_moves where id in ('e0000000-0000-4000-8000-0000000000a3', 'e0000000-0000-4000-8000-0000000000a4')),
          0::bigint, 'inventory saved neither line (no partial saves)');

-- Nothing used: an applied check-in with no lines still returns the job's parts to the shelf.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(public.jobs_check_in(pg_temp.body('i', 'c0000000-0000-4000-8000-0000000000aa', pg_temp.shop_today(), '{30}', null, null))->>'outcome',
          'applied', 'job i, no parts used: applied');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq(format($$select part_number, qty from public.inventory_job_parts_v1 where job_id = %L and kind = 'return'$$, pg_temp.j('i')),
                  $$values ('SK-220'::text, 1::numeric)$$, 'job i''s unused SK-220 went back on the shelf');
select pg_temp.sign_out();

-- Inventory off (Grand River's add-on turned off, here only): no parts in the packet; parts lines
-- that arrive anyway make the check-in needs review, named, kept.
-- Manufacturing needs inventory, so it goes off first and back as it was after, whatever the seed has.
create temp table t_mfg_was as select is_on from public.client_modules
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'manufacturing';
update public.client_modules set is_on = false
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'manufacturing';
update public.client_modules set is_on = false
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'inventory';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
insert into parts_packets select 'k', public.jobs_check_out(pg_temp.j('k'), 'tab-1');
update t_jobs t set checkout_id = (p.p->>'checkout_id')::uuid from parts_packets p where p.k = 'k' and t.k = 'k';
select ok((select not (p ? 'parts') from parts_packets where k = 'k'), 'with inventory off, the packet has no parts key');
select is(public.jobs_check_in(pg_temp.with_parts(
            pg_temp.body('k', 'c0000000-0000-4000-8000-0000000000ab', pg_temp.shop_today(), '{45}', null, null),
            jsonb_build_array(jsonb_build_object('id', 'e0000000-0000-4000-8000-0000000000a5', 'item_id', (select sk from parts_ref), 'qty', 1)))),
          jsonb_build_object('checkin_id', 'c0000000-0000-4000-8000-0000000000ab', 'outcome', 'needs_review',
                             'problems', jsonb_build_array('A part on this check-in isn''t in this business.')),
          'parts lines with inventory off: needs review, named');
select pg_temp.sign_out();
select is((select jsonb_array_length(parts_used) from public.job_checkins where id = 'c0000000-0000-4000-8000-0000000000ab'), 1,
          'the line is kept on the check-in');
update public.client_modules set is_on = true
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'inventory';
update public.client_modules c set is_on = w.is_on from t_mfg_was w
where c.client_id = 'd1000000-0000-4000-8000-000000000000' and c.module = 'manufacturing';

-- A body the app never sends: inventory's refusal refuses the whole check-in (nothing saved).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Checkin test m' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_jobs (k, id) select 'm', id from x;
select public.scheduling_assign(pg_temp.j('m'), 'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today(), null, null);
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
update t_jobs set checkout_id = (public.jobs_check_out(id, 'tab-1')->>'checkout_id')::uuid where k = 'm';
select throws_ok(pg_temp.send(pg_temp.with_parts(
                   pg_temp.body('m', 'c0000000-0000-4000-8000-0000000000ac', pg_temp.shop_today(), '{30}', null, null),
                   jsonb_build_array(jsonb_build_object('id', 'e0000000-0000-4000-8000-0000000000a6', 'item_id', (select sk from parts_ref), 'qty', 0)))),
                 '23514', 'Enter more than 0.', 'a part line of 0: the whole check-in is refused');
select pg_temp.sign_out();
select is((select count(*) from public.job_checkins where id = 'c0000000-0000-4000-8000-0000000000ac'), 0::bigint,
          'nothing saved: the work stays on the tablet');
select is((select status from public.jobs where id = pg_temp.j('m')), 'checked_out', 'job m is still out');
select * from finish();
rollback;
