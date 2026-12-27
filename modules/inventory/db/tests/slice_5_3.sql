-- Slice 5.3: parts per work order (SPEC "Slice 5.3", oversight/SPEC_DRAFT_5_3_field_work.md, Derek
-- 2026-12-20). inventory_moves carries work_order_id; allocating names a work order of the job; the
-- packet carries that work order's parts only; check-in uses and returns per work order, exactly
-- once. The job-level functions keep today's answers, for work order 1. inventory_job_parts_v1 still
-- covers the whole job. Putting parts on a work order needs 'stock'. Everything is rolled back.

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
-- As jobs' security definer functions call inventory: our side, with the person signed in.
create function pg_temp.as_jobs(uid uuid) returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
end $$;

-- Slice 5.8: run a save that takes a location below zero, read what it left (on hand there, the
-- flag, the screens' sentence), then undo it, so the lines after see the same stock as before.
create function pg_temp.short(stmt text, item uuid, loc uuid) returns text[] language plpgsql as $f$
declare r text[];
begin
  begin
    execute stmt;
    r := array[(select v.on_hand::text from public.inventory_item_v1 v where v.id = item and v.location_id = loc),
               (select v.warning from public.inventory_item_v1 v where v.id = item and v.location_id = loc),
               public.inventory_shelf_words(item, loc)];
    raise exception 'undo' using errcode = 'HB001';
  exception when sqlstate 'HB001' then
    null;
  end;
  return r;
end $f$;
create temp table k (name text primary key, id uuid);
grant select, insert on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
grant execute on function pg_temp.k(text) to public;
-- Still on a work order (allocated - used - returned), from the moves.
create function pg_temp.held(wo uuid) returns numeric language sql as $$
  select coalesce(sum(case kind when 'allocate' then qty else -qty end), 0)
  from public.inventory_moves where work_order_id = wo and not needs_review and kind in ('allocate', 'use', 'return')
$$;
create function pg_temp.on_hand() returns numeric language sql as $$
  select coalesce(sum(case kind when 'allocate' then -qty when 'use' then 0 else qty end), 0)
  from public.inventory_moves where item_id = pg_temp.k('part') and not needs_review
$$;
create function pg_temp.line(lid text, q numeric) returns jsonb language sql as $$
  select jsonb_build_object('id', lid::uuid, 'item_id', pg_temp.k('part'), 'qty', q)
$$;

-- ---------------------------------------------------------------- the column and existing rows

select has_column('public', 'inventory_moves', 'work_order_id', 'inventory_moves has work_order_id');
select is((select count(*) from public.inventory_moves m where m.job_id is not null and m.work_order_id is null),
  0::bigint, 'every existing job move has a work order');
select is((select count(*) from public.inventory_moves m
           join public.work_order_v1 w on w.id = m.work_order_id
           where m.job_id is not null and (w.job_id <> m.job_id or w.number <> 1)),
  0::bigint, 'existing job moves went to their own job''s work order 1');
select is((select count(*) from public.inventory_moves m where m.job_id is null and m.work_order_id is not null),
  0::bigint, 'receive and count moves have no work order');

-- ---------------------------------------------------------------- setup (Priya, office)

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (insert into public.inventory_locations (name) values ('WO shelf') returning id) insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, price_cents)
  values ('WO-SK', 'Skate (test)', 'each', 4000) returning id) insert into k select 'part', id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id) values (pg_temp.k('part'), 'receive', 20, pg_temp.k('shelf'));
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Lathe move (WO test)' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job', id from x;
insert into k select 'wo1', w.id from public.work_order_v1 w where w.job_id = pg_temp.k('job') and w.number = 1;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'Rig and move') returning id) insert into k select 'wo2', id from x;
with x as (insert into public.work_orders (job_id, title) values (pg_temp.k('job'), 'Set, level, anchor') returning id) insert into k select 'wo3', id from x;
-- Another job (same business) and its work order 1.
with x as (insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Other job (WO test)' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id) insert into k select 'job2', id from x;
select pg_temp.sign_out();
insert into k select 'other_wo', w.id from public.work_orders w where w.client_id = 'd2000000-0000-4000-8000-000000000000' limit 1;

-- ---------------------------------------------------------------- allocating names a work order

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format($$ select public.inventory_allocate(%L, %L, 2, %L) $$, pg_temp.k('job'), pg_temp.k('part'), pg_temp.k('shelf')),
  'the job-level allocate still works');
select is(pg_temp.held(pg_temp.k('wo1')), 2::numeric, 'the job-level allocate goes on work order 1');
with x as (select public.inventory_allocate_work_order(pg_temp.k('wo2'), pg_temp.k('part'), 3, pg_temp.k('shelf')) as id)
  insert into k select 'move2', id from x;
select is((select row(m.job_id, m.work_order_id, m.kind, m.qty)::text from public.inventory_moves m where m.id = pg_temp.k('move2')),
  row(pg_temp.k('job'), pg_temp.k('wo2'), 'allocate', 3::numeric)::text, 'allocating to work order 2: its job and work order');
select lives_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, null) $$, pg_temp.k('wo3'), pg_temp.k('part')),
  'no location named: the job''s location is used');
select is(pg_temp.held(pg_temp.k('wo3')), 1::numeric, 'work order 3 holds 1');
select is(pg_temp.on_hand(), 14::numeric, 'on hand: 20 - 2 - 3 - 1');
select throws_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, %L) $$, pg_temp.k('other_wo'), pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'That part isn''t in this business.', 'another business''s work order is refused');
select throws_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, %L) $$, gen_random_uuid(), pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'That part isn''t in this business.', 'a work order that doesn''t exist is refused');
select is(pg_temp.short(format($$ select public.inventory_allocate_work_order(%L, %L, 99, %L) $$, pg_temp.k('wo2'), pg_temp.k('part'), pg_temp.k('shelf')), pg_temp.k('part'), pg_temp.k('shelf')),
  array['-85', 'Count this part: stock went below zero.', 'Saved. Count this part: WO shelf now shows -85 of WO-SK.'], 'more than is on hand: saved, at -85 and flagged (slice 5.8)');
-- A move can't name a work order of another job.
select pg_temp.sign_out();
select throws_ok(format($$ insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id)
                            values ('d1000000-0000-4000-8000-000000000000', %L, 'allocate', 1, %L, %L, %L) $$,
  pg_temp.k('part'), pg_temp.k('shelf'), pg_temp.k('job2'), pg_temp.k('wo2')),
  '23514', 'That work order isn''t on this job.', 'even our side can''t put a move on another job''s work order');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');

-- ---------------------------------------------------------------- the whole job in the view

select is((select sum(qty) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job') and kind = 'allocate'),
  6::numeric, 'inventory_job_parts_v1 still covers the whole job (2 + 3 + 1)');
select is((select array_agg(distinct work_order_id order by work_order_id) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job')),
  (select array_agg(id order by id) from unnest(array[pg_temp.k('wo1'), pg_temp.k('wo2'), pg_temp.k('wo3')]) id),
  'and says which work order each line is on');
select is((select count(*) from public.inventory_move_v1 where work_order_id = pg_temp.k('wo2')), 1::bigint,
  'inventory_move_v1 says the work order too');

-- ---------------------------------------------------------------- return and use per work order

select lives_ok(format($$ select public.inventory_return_work_order(%L, %L, 1) $$, pg_temp.k('wo2'), pg_temp.k('part')),
  'one back off work order 2');
select is(pg_temp.held(pg_temp.k('wo2')), 2::numeric, 'work order 2 holds 2');
select is(pg_temp.held(pg_temp.k('wo1')), 2::numeric, 'work order 1 is untouched');
select throws_ok(format($$ select public.inventory_return_work_order(%L, %L, 3) $$, pg_temp.k('wo3'), pg_temp.k('part')),
  '23514', 'Only 1 of WO-SK is on this work order.', 'returning more than the work order holds');
select throws_ok(format($$ select public.inventory_return(%L, %L, 3) $$, pg_temp.k('job'), pg_temp.k('part')),
  '23514', 'Only 2 of WO-SK are on this job.', 'the job-level return: work order 1 only, today''s words');
select lives_ok(format($$ select public.inventory_use_work_order(%L, jsonb_build_array(jsonb_build_object('item_id', %L::uuid, 'qty', 1))) $$,
  pg_temp.k('wo3'), pg_temp.k('part')), 'one used on work order 3, online');
select is((select count(*) from public.inventory_moves where work_order_id = pg_temp.k('wo3') and kind = 'use'), 1::bigint,
  'the use is on work order 3');
select is(pg_temp.held(pg_temp.k('wo3')), 0::numeric, 'work order 3 holds 0');
select lives_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, %L) $$, pg_temp.k('wo3'), pg_temp.k('part'), pg_temp.k('shelf')),
  'work order 3 gets one more');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- stock is needed

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000006');   -- Aaron, tech, nothing switched
select throws_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, %L) $$, pg_temp.k('wo2'), pg_temp.k('part'), pg_temp.k('shelf')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'a tech without stock can''t put parts on a work order');
select throws_ok(format($$ select public.inventory_return_work_order(%L, %L, 1) $$, pg_temp.k('wo2'), pg_temp.k('part')),
  '42501', 'You can''t change stock. Ask an admin to turn it on for you.', 'nor take them off');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select public.foundation_set_person_permission('d1000000-0000-4000-8000-000000000006', 'stock', true);
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000006');
select lives_ok(format($$ select public.inventory_allocate_work_order(%L, %L, 1, %L) $$, pg_temp.k('wo2'), pg_temp.k('part'), pg_temp.k('shelf')),
  'a tech with stock on can');
select pg_temp.sign_out();
-- Work order 2 now holds 3.

-- ---------------------------------------------------------------- the packet per work order

select pg_temp.as_jobs('d1000000-0000-4000-8000-000000000005');
select is(public.inventory_packet_work_order_parts(pg_temp.k('wo2'))->'allocated',
  jsonb_build_array(jsonb_build_object('item_id', pg_temp.k('part'), 'part_number', 'WO-SK', 'name', 'Skate (test)', 'unit', 'each', 'qty', 3)),
  'work order 2''s packet: its own 3 only');
select is(public.inventory_packet_work_order_parts(pg_temp.k('wo3'))->'allocated' -> 0 -> 'qty', '1'::jsonb,
  'work order 3''s packet: its own 1');
select is(public.inventory_packet_parts(pg_temp.k('job'))->'allocated' -> 0 -> 'qty', '2'::jsonb,
  'the job-level packet: work order 1''s parts, as today');
select ok(public.inventory_packet_work_order_parts(pg_temp.k('wo2'))->'list' @> jsonb_build_array(jsonb_build_object('part_number', 'WO-SK')),
  'the parts list is the shop''s, as today');
select throws_ok(format('select public.inventory_packet_work_order_parts(%L)', pg_temp.k('other_wo')),
  '42501', 'That part isn''t in this business.', 'another business''s work order: no packet');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.inventory_packet_work_order_parts(%L)', pg_temp.k('wo2')),
  '42501', null, 'app users can''t call the packet function');
select throws_ok(format($$ select public.inventory_apply_work_order_checkin(%L, %L, '[]', 'applied') $$, gen_random_uuid(), pg_temp.k('wo2')),
  '42501', null, 'nor the check-in function');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- check-in per work order

-- The check-out and check-in rows jobs would have saved (our side).
insert into public.job_checkouts (id, client_id, job_id, user_id, device_id, work_on, packet)
values (md5('wo-co2')::uuid, 'd1000000-0000-4000-8000-000000000000', pg_temp.k('job'),
        'd1000000-0000-4000-8000-000000000005', 'tab-wo2', current_date, '{}');
insert into public.job_checkins (id, client_id, checkout_id, outcome)
values (md5('wo-ci2')::uuid, 'd1000000-0000-4000-8000-000000000000', md5('wo-co2')::uuid, 'applied');

select pg_temp.as_jobs('d1000000-0000-4000-8000-000000000005');
select lives_ok(format($$ select public.inventory_apply_work_order_checkin(%L, %L, %L, 'applied') $$,
  md5('wo-ci2')::uuid, pg_temp.k('wo2'), jsonb_build_array(pg_temp.line('22222222-0000-4000-8000-000000000001', 1))),
  'work order 2 checked in: 1 used');
select is((select row(work_order_id, job_id, kind, qty, checkin_id)::text from public.inventory_moves where id = '22222222-0000-4000-8000-000000000001'),
  row(pg_temp.k('wo2'), pg_temp.k('job'), 'use', 1::numeric, md5('wo-ci2')::uuid)::text, 'the use is on work order 2, with the tablet''s id');
select is(pg_temp.held(pg_temp.k('wo2')), 0::numeric, 'the rest of work order 2 went back on the shelf');
select is(pg_temp.held(pg_temp.k('wo1')), 2::numeric, 'work order 1 still holds its 2');
select is(pg_temp.held(pg_temp.k('wo3')), 1::numeric, 'work order 3 still holds its 1');
select is(pg_temp.on_hand(), 15::numeric, 'on hand: 14 + 1 returned - 1 (WO3) - 1 (Aaron) + 2 back from work order 2 = 15');
-- Exactly once.
select lives_ok(format($$ select public.inventory_apply_work_order_checkin(%L, %L, %L, 'applied') $$,
  md5('wo-ci2')::uuid, pg_temp.k('wo2'), jsonb_build_array(pg_temp.line('22222222-0000-4000-8000-000000000001', 1))),
  'the same check-in again');
select is((select count(*) from public.inventory_moves where work_order_id = pg_temp.k('wo2') and kind = 'use'), 1::bigint,
  'nothing doubled');
select is(pg_temp.on_hand(), 15::numeric, 'on hand unchanged');
-- Needs review: kept, no stock moves.
select lives_ok(format($$ select public.inventory_apply_work_order_checkin(%L, %L, %L, 'needs_review') $$,
  md5('wo-ci2')::uuid, pg_temp.k('wo3'), jsonb_build_array(pg_temp.line('22222222-0000-4000-8000-000000000003', 1))),
  'work order 3 checked in for review');
select is((select row(work_order_id, needs_review)::text from public.inventory_moves where id = '22222222-0000-4000-8000-000000000003'),
  row(pg_temp.k('wo3'), true)::text, 'kept on work order 3 as needs review');
select is(pg_temp.held(pg_temp.k('wo3')), 1::numeric, 'work order 3''s allocation is kept');
-- A stranger part: 42501, so jobs can save the check-in as needs review.
select throws_ok(format($$ select public.inventory_apply_work_order_checkin(%L, %L, %L, 'applied') $$,
  md5('wo-ci2')::uuid, pg_temp.k('wo1'), jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'item_id', gen_random_uuid(), 'qty', 1))),
  '42501', 'That part isn''t in this business.', 'a part of no business: 42501, nothing saved');
select is(pg_temp.held(pg_temp.k('wo1')), 2::numeric, 'work order 1 untouched by the refused check-in');
select throws_ok(format($$ select public.inventory_apply_work_order_checkin(%L, %L, '[]', 'applied') $$,
  md5('wo-ci2')::uuid, pg_temp.k('other_wo')),
  '42501', 'That part isn''t in this business.', 'another business''s work order: refused');
-- The job-level check-in: work order 1 only (today's answer).
select lives_ok(format($$ select public.inventory_apply_checkin(%L, %L, '[]', 'applied') $$, md5('wo-ci2')::uuid, pg_temp.k('job')),
  'the job-level check-in with no lines');
select is(pg_temp.held(pg_temp.k('wo1')), 0::numeric, 'work order 1''s unused parts went back');
select is(pg_temp.held(pg_temp.k('wo3')), 1::numeric, 'work order 3 keeps its own');
select pg_temp.sign_out();

select * from finish();
rollback;
