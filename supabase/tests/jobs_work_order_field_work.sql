-- Phase 5 slice 5.3 (Derek approved 2026-12-20; oversight/SPEC_DRAFT_5_3_field_work.md and jobs
-- SPEC "Slice 5.3"): field work per work order.
-- The data fill (existing check-outs and time → work order 1), check-out by the supervisor only,
-- two work orders of one job out at once, out means frozen per work order, recall per work order,
-- check-in per work order with time per person (someone not on it → needs review), the "Time per
-- person" setting both ways, and the job done only when all its work orders are, with
-- labour_minutes the sum of all the time. jobs_check_out(job_id, device_id) still takes out work
-- order 1. Everything is rolled back.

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

-- People (Grand River): Dana admin, Priya office, Marcus, Tom, Aaron, Jordan.
create function pg_temp.dana() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;

create temp table t_vals (k text primary key, v jsonb);
grant select, insert, update on t_vals to public;
create function pg_temp.keep(k text, v jsonb) returns void language sql as $$
  insert into t_vals values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.got(k text) returns jsonb language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.job() returns uuid language sql as $$ select (v->>0)::uuid from t_vals where k = 'job' $$;
create function pg_temp.wo(n integer) returns uuid language sql as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.job() and w.number = n $$;
create function pg_temp.co(n integer) returns uuid language sql as $$
  select c.id from public.job_checkouts c where c.work_order_id = pg_temp.wo(n) order by (c.state = 'out') desc, c.checked_out_at desc, c.id limit 1 $$;
-- A check-in body for a work order's latest check-out: lines [[person or null, minutes], ...].
create function pg_temp.body(n integer, who uuid, lines jsonb, ck uuid) returns jsonb language sql as $$
  select jsonb_build_object(
    'id', ck, 'checkout_id', pg_temp.co(n), 'client_id', 'd1000000-0000-4000-8000-000000000000',
    'user_id', who, 'done_on', pg_temp.shop_today(),
    'time_entries', coalesce((select jsonb_agg(case when l->>0 is null
                                                    then jsonb_build_object('id', gen_random_uuid(), 'minutes', (l->>1)::int)
                                                    else jsonb_build_object('id', gen_random_uuid(), 'minutes', (l->>1)::int,
                                                                            'user_id', l->>0) end)
                              from jsonb_array_elements(lines) l), '[]'::jsonb),
    'notes', '[]'::jsonb, 'photos', '[]'::jsonb, 'parts_used', '[]'::jsonb) $$;

-- ---------------------------------------------------------------- the data fill and the setting

select is((select count(*) from public.job_checkouts c
           where c.work_order_id is distinct from (select w.id from public.work_orders w where w.job_id = c.job_id and w.number = 1)),
          0::bigint, 'fill: every check-out that existed is on its job''s work order 1');
select is((select count(*) from public.job_time_entries t
           where t.work_order_id is distinct from (select w.id from public.work_orders w where w.job_id = t.job_id and w.number = 1)
              or t.entered_by is distinct from t.user_id),
          0::bigint, 'fill: every time entry that existed is on work order 1, entered by its own person');
select is((select array_agg(time_per_person_on order by client_id) from public.jobs_settings
           where client_id in ('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000000')),
          array[true, true], 'setting: Time per person is on in both fake shops');

-- ---------------------------------------------------------------- the job (Priya)
-- Inspection job L. WO 1: Tom today. WO 2 "Rig and move": Aaron supervises, Jordan and Marcus crew,
-- needs Forklift. WO 3 "Set and level": Tom. WO 4 "Clean up": Aaron, tomorrow. WO 5: nobody (open).

select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Lathe move, field work check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', jsonb_build_array(j.id) from j;
select public.scheduling_assign(pg_temp.job(), pg_temp.tom(), pg_temp.shop_today(), '08:00', 60);
select public.jobs_save_work_order(null, pg_temp.job(), 'Rig and move', pg_temp.shop_today(), '07:00', 240, null,
                                   array(select id from public.people_certification_kind_v1 where name = 'Forklift'));
select public.jobs_save_work_order(null, pg_temp.job(), 'Set and level', pg_temp.shop_today(), null, null, null, null);
select public.jobs_save_work_order(null, pg_temp.job(), 'Clean up', pg_temp.shop_today() + 1, null, null, null, null);
select public.jobs_save_work_order(null, pg_temp.job(), 'Paint', null, null, null, null, null);
select public.scheduling_set_supervisor(pg_temp.wo(2), pg_temp.aaron());
select public.scheduling_add_crew(pg_temp.wo(2), pg_temp.jordan());
select public.scheduling_add_crew(pg_temp.wo(2), pg_temp.marcus());
select public.scheduling_set_supervisor(pg_temp.wo(3), pg_temp.tom());
select public.scheduling_set_supervisor(pg_temp.wo(4), pg_temp.aaron());
select pg_temp.keep('wo2_warnings', to_jsonb(public.scheduling_work_order_warnings(pg_temp.wo(2))));
select pg_temp.sign_out();

select is((select array_agg(w.status order by w.number) from public.work_orders w where w.job_id = pg_temp.job()),
          array['scheduled', 'scheduled', 'scheduled', 'scheduled', 'open'], 'setup: work orders 1 to 4 scheduled, 5 open');

-- ---------------------------------------------------------------- check-out: the supervisor only

select pg_temp.sign_in(pg_temp.marcus());
select throws_ok(format('select public.jobs_check_out_work_order(%L, %L)', pg_temp.wo(2), 'tablet-M'),
                 '42501', 'Only the supervisor of this work order can take it out.', 'check-out: crew can''t take it out');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format('select public.jobs_check_out_work_order(%L, %L)', pg_temp.wo(2), 'tablet-P'),
                 '42501', 'Only the supervisor of this work order can take it out.', 'check-out: nor the office');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.aaron());
select throws_ok(format('select public.jobs_check_out_work_order(%L, %L)', pg_temp.wo(5), 'tablet-A'),
                 '23514', 'Only a scheduled work order can be taken out.', 'check-out: not an open work order');
select throws_ok(format('select public.jobs_check_out_work_order(%L, %L)', pg_temp.wo(2), '  '),
                 '22023', 'This device has no id. Reload the app and try again.', 'check-out: a device id is needed');
select throws_ok(format('select public.jobs_check_out_work_order(%L, %L)',
                        (select w.id from public.work_orders w where w.client_id = 'd2000000-0000-4000-8000-000000000000' limit 1), 'tablet-A'),
                 '42501', 'This record belongs to another business.', 'check-out: not another business''s work order');
select pg_temp.keep('p2', public.jobs_check_out_work_order(pg_temp.wo(2), 'tablet-A'));
select is((select array[v->>'work_order_id', v->>'work_order_number', v->>'work_order_title', v->>'person_name',
                        v->>'user_id', v->>'device_id', v->>'work_on', v->>'time_per_person']
           from t_vals where k = 'p2'),
          array[pg_temp.wo(2)::text, '2', 'Rig and move', 'Aaron Little', pg_temp.aaron()::text, 'tablet-A',
                pg_temp.shop_today()::text, 'true'],
          'check-out: Aaron takes out work order 2; the packet names it, him and the day');
select is((select jsonb_agg(c->>'name' order by c->>'name') from jsonb_array_elements(pg_temp.got('p2')->'crew') c),
          '["Jordan Price", "Marcus Bell"]'::jsonb, 'packet: the crew, names only');
select is((select jsonb_agg(c->>'user_id' order by c->>'name') is not null
                  and bool_and(c ? 'name' and c ? 'user_id' and c ? 'role' and not c ? 'phone' and not c ? 'email')
           from jsonb_array_elements(pg_temp.got('p2')->'crew') c), true, 'packet: crew rows carry id, name and role only');
select is(pg_temp.got('p2')->'certifications', '["Forklift"]'::jsonb, 'packet: what this work order needs');
select is(pg_temp.got('p2')->'warnings', pg_temp.got('wo2_warnings'), 'packet: the work order''s warnings, as scheduling words them');
select is((select status from public.jobs where id = pg_temp.job()), 'scheduled', 'check-out: the job itself stays scheduled');
select throws_ok(format('select public.jobs_check_out_work_order(%L, %L)', pg_temp.wo(2), 'tablet-A'),
                 '23514', 'This work order is already out on Aaron Little''s tablet.', 'check-out: not twice');
select pg_temp.sign_out();

-- Two work orders of one job out at once; work order 1 still through jobs_check_out.
select pg_temp.sign_in(pg_temp.tom());
select lives_ok(format('select public.jobs_check_out_work_order(%L, %L)', pg_temp.wo(3), 'tablet-T'),
                'check-out: Tom takes out work order 3 while 2 is out');
select lives_ok(format('select public.jobs_check_out(%L, %L)', pg_temp.job(), 'tablet-T'),
                'check-out: and work order 1 the old way (jobs_check_out)');
select is((select status from public.jobs where id = pg_temp.job()), 'checked_out', 'check-out: work order 1 out = the job is out, as today');
select is((select work_order_id from public.job_checkouts where id = pg_temp.co(1)), pg_temp.wo(1), 'check-out: the old way saves work order 1');
select is((select array_agg(number order by number) from public.jobs_work_order_checkout_v1 where job_id = pg_temp.job()),
          array[1, 3], 'view: Tom sees only his own check-outs (1 and 3)');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.priya());
select is((select array_agg(number || ' ' || person_name order by number) from public.jobs_work_order_checkout_v1 where job_id = pg_temp.job()),
          array['1 Tom Kowalczyk', '2 Aaron Little', '3 Tom Kowalczyk'], 'view: the office sees all three out');
select is((select count(*) from public.jobs_checkout_v1 where job_id = pg_temp.job()), 1::bigint,
          'view: jobs_checkout_v1 still shows the job out once (work order 1)');

-- ---------------------------------------------------------------- out means frozen, per work order

select throws_ok(format($$select public.jobs_save_work_order(%L, null, 'Rig and move', %L, null, 240, null, null)$$,
                        pg_temp.wo(2), pg_temp.shop_today() + 1),
                 '23514', 'This work order is out on Aaron Little''s tablet. Recall it first.', 'frozen: no moving work order 2 while it''s out');
select throws_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo(2)),
                 '23514', 'This work order is out on Aaron Little''s tablet. Recall it first.', 'frozen: no marking it done by hand');
select lives_ok(format($$select public.jobs_save_work_order(%L, null, 'Clean up well', %L, null, null, null, null)$$,
                       pg_temp.wo(4), pg_temp.shop_today() + 1), 'frozen: work order 4 (not out) still changes');

-- ---------------------------------------------------------------- recall, per work order

select throws_ok(format('select public.jobs_mark_work_order_recalled(%L, %L)', pg_temp.wo(3), '  '),
                 '23514', 'Say why you''re recalling it.', 'recall: a reason is needed');
select lives_ok(format('select public.jobs_mark_work_order_recalled(%L, %L)', pg_temp.wo(3), 'Wrong tablet'),
                'recall: Priya recalls work order 3');
select is((select state from public.job_checkouts where id = pg_temp.co(3)), 'recalled', 'recall: its check-out is recalled');
select is((select status from public.jobs where id = pg_temp.job()), 'checked_out', 'recall: work order 1 is still out, so is the job');
select is((select count(*) from public.jobs_work_order_checkout_v1 where work_order_id = pg_temp.wo(2)), 1::bigint,
          'recall: work order 2 is still out');
select throws_ok(format('select public.jobs_mark_work_order_recalled(%L, %L)', pg_temp.wo(3), 'Again'),
                 '23514', 'This work order isn''t out on a tablet.', 'recall: not twice');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.tom());
select throws_ok(format('select public.jobs_mark_work_order_recalled(%L, %L)', pg_temp.wo(2), 'Mine now'),
                 '42501', 'Only an admin or office staff can change jobs.', 'recall: not by a tech');
select is((select array[state, recall_reason, work_order_id::text] from public.jobs_my_work_order_checkout_state_v1 where checkout_id = pg_temp.co(3)),
          array['recalled', 'Wrong tablet', pg_temp.wo(3)::text], 'recall: Tom''s tablet sees work order 3 recalled');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- check-in: time per person

select pg_temp.sign_in(pg_temp.aaron());
select pg_temp.keep('ci2', public.jobs_check_in(pg_temp.body(2, pg_temp.aaron(),
         jsonb_build_array(jsonb_build_array(pg_temp.aaron(), 120), jsonb_build_array(pg_temp.jordan(), 90),
                           jsonb_build_array(pg_temp.marcus(), 60)),
         'c5300000-0000-4000-8000-000000000002')));
select is(pg_temp.got('ci2'), jsonb_build_object('checkin_id', 'c5300000-0000-4000-8000-000000000002', 'outcome', 'applied', 'problems', '[]'::jsonb),
          'check-in: work order 2, time for three people, applied');
select is(public.jobs_check_in(pg_temp.body(2, pg_temp.aaron(), '[]', 'c5300000-0000-4000-8000-000000000002')), pg_temp.got('ci2'),
          'check-in: sent again, the same answer (exactly once)');
select is((select count(*) from public.job_time_entries t where t.checkin_id = 'c5300000-0000-4000-8000-000000000002'), 1::bigint,
          'own time: Aaron (a tech) reads only his own line of it');
select pg_temp.sign_out();
select is((select array_agg(u.full_name || ' ' || t.minutes order by u.full_name)
           from public.job_time_entries t join public.users u on u.id = t.user_id
           where t.checkin_id = 'c5300000-0000-4000-8000-000000000002'
             and t.work_order_id = pg_temp.wo(2) and t.entered_by = pg_temp.aaron()),
          array['Aaron Little 120', 'Jordan Price 90', 'Marcus Bell 60'],
          'check-in: one line per person, on work order 2, entered by Aaron');
select is((select status from public.work_orders where id = pg_temp.wo(2)), 'done', 'check-in: work order 2 is done');
select is((select state from public.job_checkouts where id = pg_temp.co(2)), 'checked_in', 'check-in: its check-out is checked in');
select is((select array[status, coalesce(labour_minutes::text, '-')] from public.jobs where id = pg_temp.job()),
          array['checked_out', '-'], 'check-in: the job waits for its other work orders');

-- Someone not on the work order: kept, needs review, the office sees the line.
select pg_temp.sign_in(pg_temp.tom());
select pg_temp.keep('p3b', public.jobs_check_out_work_order(pg_temp.wo(3), 'tablet-T'));
select is(public.jobs_check_in(pg_temp.body(3, pg_temp.tom(),
            jsonb_build_array(jsonb_build_array(pg_temp.tom(), 30), jsonb_build_array(pg_temp.jordan(), 45)),
            'c5300000-0000-4000-8000-000000000003')),
          jsonb_build_object('checkin_id', 'c5300000-0000-4000-8000-000000000003', 'outcome', 'needs_review',
                             'problems', '["Jordan Price isn''t on this work order."]'::jsonb),
          'check-in: time for someone not on the work order needs review');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select is((select array_agg(u.full_name || ' ' || f.minutes || ' ' || f.needs_review order by u.full_name)
           from public.jobs_field_work_v1 f join public.users u on u.id = f.user_id
           where f.checkin_id = 'c5300000-0000-4000-8000-000000000003' and f.kind = 'time' and f.work_order_id = pg_temp.wo(3)),
          array['Jordan Price 45 true', 'Tom Kowalczyk 30 true'], 'needs review: the office sees each line, on work order 3');
select pg_temp.sign_out();
select is((select status from public.work_orders where id = pg_temp.wo(3)), 'scheduled', 'needs review: work order 3 isn''t done');

-- ---------------------------------------------------------------- "Time per person" off

select pg_temp.sign_in(pg_temp.priya());
select throws_ok('select public.jobs_set_time_per_person_on(false)',
                 '42501', 'You can''t change the time per person setting. Only an admin can.', 'setting: only an admin changes it');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
select lives_ok('select public.jobs_set_time_per_person_on(false)', 'setting: Dana turns Time per person off');
select is(public.jobs_time_per_person_on(), false, 'setting: off');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.aaron());
select pg_temp.keep('p4', public.jobs_check_out_work_order(pg_temp.wo(4), 'tablet-A'));
select is(pg_temp.got('p4')->>'time_per_person', 'false', 'setting off: the packet says one total');
select is(public.jobs_check_in(pg_temp.body(4, pg_temp.aaron(), jsonb_build_array(jsonb_build_array(null, 200)),
                                            'c5300000-0000-4000-8000-000000000004'))->>'outcome',
          'applied', 'setting off: one total, applied');
select pg_temp.sign_out();
select is((select array_agg(t.user_id::text || ' ' || t.minutes) from public.job_time_entries t
           where t.checkin_id = 'c5300000-0000-4000-8000-000000000004'),
          array[pg_temp.aaron()::text || ' 200'], 'setting off: the total is under the supervisor');
select pg_temp.sign_in(pg_temp.dana());
select public.jobs_set_time_per_person_on(true);
select is(public.jobs_time_per_person_on(), true, 'setting: back on');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the job is done when all are

-- Work order 1 checked in (the old tablet sends no person: Tom's own time).
select pg_temp.sign_in(pg_temp.tom());
select is(public.jobs_check_in(pg_temp.body(1, pg_temp.tom(), jsonb_build_array(jsonb_build_array(null, 60)),
                                            'c5300000-0000-4000-8000-000000000001'))->>'outcome',
          'applied', 'check-in: work order 1, applied');
select pg_temp.sign_out();
select is((select array_agg(w.status order by w.number) from public.work_orders w where w.job_id = pg_temp.job()),
          array['done', 'done', 'scheduled', 'done', 'open'], 'work order 1 done; 3 and 5 aren''t');
select is((select status from public.jobs where id = pg_temp.job()), 'scheduled', 'the job isn''t done yet, nor out');

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.jobs_cancel_work_order(%L)', pg_temp.wo(5)), 'Priya cancels work order 5');
select lives_ok(format('select public.jobs_mark_work_order_recalled(%L, %L)', pg_temp.wo(3), 'Redo the time'),
                'Priya recalls work order 3 (its check-in needed review)');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select pg_temp.keep('p3c', public.jobs_check_out_work_order(pg_temp.wo(3), 'tablet-T'));
select is(public.jobs_check_in(pg_temp.body(3, pg_temp.tom(), jsonb_build_array(jsonb_build_array(pg_temp.tom(), 45)),
                                            'c5300000-0000-4000-8000-000000000005'))->>'outcome',
          'applied', 'check-in: work order 3, the last one, applied');
select pg_temp.sign_out();
select is((select array[status, done_on::text, done_by::text] from public.jobs where id = pg_temp.job()),
          array['done', pg_temp.shop_today()::text, pg_temp.tom()::text], 'the last work order in: the job is done');
select pg_temp.sign_in(pg_temp.priya());
select is((select labour_minutes from public.jobs_job_v1 where id = pg_temp.job()), 120 + 90 + 60 + 200 + 60 + 45,
          'labour_minutes: every work order''s applied time (needs-review time left out)');
select pg_temp.sign_out();

select * from finish();
rollback;
