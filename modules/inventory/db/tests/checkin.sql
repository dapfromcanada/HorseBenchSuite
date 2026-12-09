-- Check-in (modules/inventory/SPEC.md "Tests": Check-in): inventory_apply_checkin as jobs_check_in
-- calls it (our side, with the tech signed in, after the check-in row is saved, in a savepoint).
--   applied: used once at the price of the day, unused allocation returned to the shelf;
--   the same lines twice: nothing doubled;
--   needs review: lines kept, stock unchanged, allocation kept;
--   more used than on hand: applied, stock below zero, the part flagged "Count this part";
--   another business's part (or job, or line id): refused with 42501 before anything is saved;
--   no lines: unused allocation still returned (Q2);
--   a body the app should never send: refused (the work stays on the tablet);
--   app users can't call it.
-- The check-out and check-in rows are made directly as our side (as jobs_check_in would have
-- saved them), so this file tests inventory's part alone. Everything is rolled back.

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
create function pg_temp.as_jobs(uid uuid) returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
end $$;

create temp table k (name text primary key, id uuid);
grant select, insert on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;
create function pg_temp.on_hand(part text) returns numeric language sql as $$
  select coalesce((select on_hand from public.inventory_item_v1 where part_number = part and location_name = 'Test shelf'), 0)
$$;
create function pg_temp.allocated_on(job uuid, part text) returns numeric language sql as $$
  select coalesce(sum(case kind when 'allocate' then qty else -qty end), 0)
  from public.inventory_job_parts_v1 where job_id = job and part_number = part and not needs_review
$$;
create function pg_temp.moves(job uuid) returns bigint language sql as $$
  select count(*) from public.inventory_moves where job_id = job
$$;
-- Calls the hook as jobs_check_in does (in a savepoint): 'ok', or the refusal as 'code: message'.
create function pg_temp.apply(ci uuid, job uuid, lines jsonb, outcome text) returns text language plpgsql as $$
begin
  perform public.inventory_apply_checkin(ci, job, lines, outcome);
  return 'ok';
exception when others then
  return sqlstate || ': ' || sqlerrm;
end $$;
-- A tablet line: [{id, item_id, qty}].
create function pg_temp.line(lid text, part text, q numeric) returns jsonb language sql as $$
  select jsonb_build_object('id', lid::uuid, 'item_id', pg_temp.k(part), 'qty', q)
$$;

-- Priya sets up: Test shelf; kit (each, 6450) 5, oil (L, 925) 20, gasket (each, 500) 1.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (insert into public.inventory_locations (name) values ('Test shelf') returning id)
  insert into k select 'shelf', id from x;
with x as (insert into public.inventory_items (part_number, name, unit, price_cents, reorder_level)
           values ('TST-220', 'Seal kit (test)', 'each', 6450, 1), ('TST-OIL', 'Oil (test)', 'L', 925, 5),
                  ('TST-GSK', 'Gasket (test)', 'each', 500, 0) returning id, part_number)
  insert into k select part_number, id from x;
insert into public.inventory_moves (item_id, kind, qty, location_id)
  values (pg_temp.k('TST-220'), 'receive', 5, pg_temp.k('shelf')), (pg_temp.k('TST-OIL'), 'receive', 20, pg_temp.k('shelf')),
         (pg_temp.k('TST-GSK'), 'receive', 1, pg_temp.k('shelf'));
-- Jobs a to f.
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Checkin parts ' || g.k from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  cross join (values ('a'), ('b'), ('c'), ('d'), ('e'), ('f')) g (k)
  where c.name = 'Brant Valley Pumps' returning id, description)
insert into k select 'job_' || right(description, 1), id from x;
-- Before check-out: a gets kit 1, oil 6, gasket 1; c gets kit 1; d gets kit 1; e gets oil 2.
select public.inventory_allocate(pg_temp.k('job_a'), pg_temp.k('TST-220'), 1, pg_temp.k('shelf'));
select public.inventory_allocate(pg_temp.k('job_a'), pg_temp.k('TST-OIL'), 6, pg_temp.k('shelf'));
select public.inventory_allocate(pg_temp.k('job_a'), pg_temp.k('TST-GSK'), 1, pg_temp.k('shelf'));
select public.inventory_allocate(pg_temp.k('job_c'), pg_temp.k('TST-220'), 1, pg_temp.k('shelf'));
select public.inventory_allocate(pg_temp.k('job_d'), pg_temp.k('TST-220'), 1, pg_temp.k('shelf'));
select public.inventory_allocate(pg_temp.k('job_e'), pg_temp.k('TST-OIL'), 2, pg_temp.k('shelf'));
select pg_temp.sign_out();

select is(pg_temp.on_hand('TST-220'), 2::numeric, 'before: kits 5 - 3 allocated = 2');
select is(pg_temp.on_hand('TST-OIL'), 12::numeric, 'before: oil 20 - 8 = 12');
select is(pg_temp.on_hand('TST-GSK'), 0::numeric, 'before: gaskets 1 - 1 = 0');

-- The packet's parts for job a (as jobs_check_out asks, Tom signed in).
select pg_temp.as_jobs('d1000000-0000-4000-8000-000000000005');
select is(public.inventory_packet_parts(pg_temp.k('job_a'))->'allocated',
          jsonb_build_array(
            jsonb_build_object('item_id', pg_temp.k('TST-220'), 'part_number', 'TST-220', 'name', 'Seal kit (test)', 'unit', 'each', 'qty', 1),
            jsonb_build_object('item_id', pg_temp.k('TST-GSK'), 'part_number', 'TST-GSK', 'name', 'Gasket (test)', 'unit', 'each', 'qty', 1),
            jsonb_build_object('item_id', pg_temp.k('TST-OIL'), 'part_number', 'TST-OIL', 'name', 'Oil (test)', 'unit', 'L', 'qty', 6)),
          'packet: job a''s allocated parts, by part number, no prices');
select ok((select bool_and(not (e ? 'price_cents') and not (e ? 'cost_cents'))
           from jsonb_array_elements(public.inventory_packet_parts(pg_temp.k('job_a'))->'list') e),
          'packet: the parts list has no costs or prices');
select ok(public.inventory_packet_parts(pg_temp.k('job_a'))->'list' @> jsonb_build_array(jsonb_build_object('part_number', 'TST-220')),
          'packet: the parts list has the shop''s parts');
select throws_ok(format('select public.inventory_packet_parts(%L)',
                        (select id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' limit 1)),
                 '42501', 'That part isn''t in this business.', 'packet: another business''s job is refused');

-- The check-out and check-in rows jobs would have saved (our side).
select pg_temp.sign_out();
insert into public.job_checkouts (id, client_id, job_id, user_id, device_id, work_on, packet)
select md5('co' || g.k)::uuid, 'd1000000-0000-4000-8000-000000000000', pg_temp.k('job_' || g.k),
       'd1000000-0000-4000-8000-000000000005', 'tab-parts', current_date, '{}'
from (values ('a'), ('b'), ('c'), ('d'), ('e'), ('f')) g (k);
insert into public.job_checkins (id, client_id, checkout_id, outcome)
select md5('ci' || g.k)::uuid, 'd1000000-0000-4000-8000-000000000000', md5('co' || g.k)::uuid, g.o
from (values ('a', 'applied'), ('b', 'applied'), ('c', 'needs_review'), ('d', 'applied'), ('e', 'applied'), ('f', 'applied')) g (k, o);
create function pg_temp.ci(j text) returns uuid language sql as $$ select md5('ci' || j)::uuid $$;

-- ---------------------------------------------------------------- applied (job a)

select pg_temp.as_jobs('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.apply(pg_temp.ci('a'), pg_temp.k('job_a'),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000a1', 'TST-220', 1),
                              pg_temp.line('11111111-0000-4000-8000-0000000000a2', 'TST-OIL', 4)), 'applied'),
          'ok', 'job a applied: no problems');
select results_eq(format($$select part_number, qty, price_cents, checkin_id = %L from public.inventory_job_parts_v1
                          where job_id = %L and kind = 'use' order by part_number$$, pg_temp.ci('a'), pg_temp.k('job_a')),
                  $$values ('TST-220'::text, 1::numeric, 6450, true), ('TST-OIL', 4::numeric, 925, true)$$,
                  'used: kit 1 at 6450, oil 4 at 925, from this check-in');
select is((select by_user_id from public.inventory_moves where id = '11111111-0000-4000-8000-0000000000a1'),
          'd1000000-0000-4000-8000-000000000005'::uuid, 'the use names Tom, and keeps the tablet''s id');
select results_eq(format($$select part_number, qty from public.inventory_job_parts_v1
                          where job_id = %L and kind = 'return' order by part_number$$, pg_temp.k('job_a')),
                  $$values ('TST-GSK'::text, 1::numeric), ('TST-OIL', 2::numeric)$$,
                  'not used went back: gasket 1, oil 6 - 4 = 2');
select is(pg_temp.on_hand('TST-220'), 2::numeric, 'kits: still 2 on hand (the used one was already out)');
select is(pg_temp.on_hand('TST-OIL'), 14::numeric, 'oil: 12 + 2 returned = 14');
select is(pg_temp.on_hand('TST-GSK'), 1::numeric, 'gasket: 0 + 1 returned = 1');
select is(pg_temp.allocated_on(pg_temp.k('job_a'), 'TST-220') + pg_temp.allocated_on(pg_temp.k('job_a'), 'TST-OIL')
          + pg_temp.allocated_on(pg_temp.k('job_a'), 'TST-GSK'), 0::numeric, 'nothing left allocated on job a');

-- The same lines again (a resend): nothing doubled.
create temp table before_a as select pg_temp.moves(pg_temp.k('job_a')) as n;
select is(pg_temp.apply(pg_temp.ci('a'), pg_temp.k('job_a'),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000a1', 'TST-220', 1),
                              pg_temp.line('11111111-0000-4000-8000-0000000000a2', 'TST-OIL', 4)), 'applied'),
          'ok', 'sent twice: the same answer');
select is(pg_temp.moves(pg_temp.k('job_a')), (select n from before_a), 'sent twice: no new move');
select is((select sum(qty) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job_a') and kind = 'use'),
          5::numeric, 'still 1 + 4 used');
select is(pg_temp.on_hand('TST-OIL'), 14::numeric, 'oil still 14');

-- ---------------------------------------------------------------- more than on hand (job b)

-- Nothing allocated to b; the tablet adds 2 gaskets, more than the shop has. Applied, never refused.
-- With nothing on the job, the gaskets come from the business's first active location by name
-- (the seed's "Shop" when it exists, else "Test shelf"), so the checks below look wherever the
-- use landed, measured against what was there before.
create temp table gsk_before as
  select location_id, on_hand from public.inventory_item_v1 where part_number = 'TST-GSK' and location_id is not null;
select is(pg_temp.apply(pg_temp.ci('b'), pg_temp.k('job_b'),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000b1', 'TST-GSK', 2)), 'applied'),
          'ok', 'job b: more gaskets used than on hand is applied');
select is((select sum(qty) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job_b') and kind = 'use'),
          2::numeric, '2 gaskets used on job b');
create temp table gsk_where as
  select location_id from public.inventory_job_parts_v1 where job_id = pg_temp.k('job_b') and kind = 'use';
select is((select count(*) from gsk_where), 1::bigint, 'one use row, at one location');
select is((select v.on_hand from public.inventory_item_v1 v join gsk_where w using (location_id) where v.part_number = 'TST-GSK'),
          coalesce((select b.on_hand from gsk_before b join gsk_where w using (location_id)), 0) - 2,
          'gaskets on hand there went down by 2');
select cmp_ok((select v.on_hand from public.inventory_item_v1 v join gsk_where w using (location_id) where v.part_number = 'TST-GSK'),
              '<', 0::numeric, 'and below zero');
select is((select v.warning from public.inventory_item_v1 v join gsk_where w using (location_id) where v.part_number = 'TST-GSK'),
          'Count this part: stock went below zero.', 'the part is flagged there');
select is((select on_hand from public.inventory_item_v1 v where part_number = 'TST-GSK'
             and location_id not in (select location_id from gsk_where) and location_id is not null),
          (select on_hand from gsk_before where location_id not in (select location_id from gsk_where)),
          'any other location''s gaskets are unchanged');
select is((select warning from public.inventory_item_v1 where part_number = 'TST-OIL' and location_name = 'Test shelf'),
          null, 'a part above zero isn''t');
select is((select reason from public.inventory_moves where job_id = pg_temp.k('job_b') and kind = 'allocate'),
          'From check-in', 'the extra was allocated automatically, marked "From check-in"');

-- ---------------------------------------------------------------- needs review (job c)

select is(pg_temp.apply(pg_temp.ci('c'), pg_temp.k('job_c'),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000c1', 'TST-220', 1)), 'needs_review'),
          'ok', 'job c needs review: no part problem');
select results_eq(format($$select kind, qty, needs_review from public.inventory_job_parts_v1
                          where job_id = %L and checkin_id is not null$$, pg_temp.k('job_c')),
                  $$values ('use'::text, 1::numeric, true)$$, 'the line is kept, marked needs review');
select is(pg_temp.on_hand('TST-220'), 2::numeric, 'kits on hand unchanged');
select is(pg_temp.allocated_on(pg_temp.k('job_c'), 'TST-220'), 1::numeric, 'job c''s kit is still allocated (nothing returned)');
select is((select count(*) from public.inventory_job_parts_v1 where job_id = pg_temp.k('job_c') and kind = 'return'), 0::bigint,
          'no return on a needs-review check-in');

-- ---------------------------------------------------------------- another business's part (job d)

select pg_temp.sign_out();
insert into public.inventory_items (client_id, part_number, name) values ('d2000000-0000-4000-8000-000000000000', 'OS-1', 'Other part');
insert into k select 'OS-1', id from public.inventory_items where part_number = 'OS-1';
select pg_temp.as_jobs('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.apply(pg_temp.ci('d'), pg_temp.k('job_d'),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000d1', 'TST-220', 1),
                              pg_temp.line('11111111-0000-4000-8000-0000000000d2', 'OS-1', 1)), 'applied'),
          '42501: That part isn''t in this business.', 'job d: another business''s part is refused with 42501 (jobs: needs review)');
select is((select count(*) from public.inventory_moves where job_id = pg_temp.k('job_d') and checkin_id is not null), 0::bigint,
          'nothing saved from that check-in, not even the good line (jobs keeps the lines as sent)');
select is(pg_temp.apply(pg_temp.ci('d'), pg_temp.k('job_d'),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000d3', 'TST-220', 1),
                              jsonb_build_object('id', '11111111-0000-4000-8000-0000000000d4',
                                                 'item_id', 'deadbeef-0000-4000-8000-000000000000', 'qty', 1)), 'applied'),
          '42501: That part isn''t in this business.', 'a part that doesn''t exist: refused the same way');
select is(pg_temp.allocated_on(pg_temp.k('job_d'), 'TST-220'), 1::numeric, 'nothing applied: job d''s kit still allocated');
select is((select count(*) from public.inventory_moves where id = '11111111-0000-4000-8000-0000000000d2'), 0::bigint,
          'no move for the other business''s part');
select is(pg_temp.on_hand('TST-220'), 2::numeric, 'kits on hand unchanged');

-- A line id that is already another business's move: named, never touched.
select pg_temp.sign_out();
insert into public.inventory_locations (client_id, name) values ('d2000000-0000-4000-8000-000000000000', 'Other shelf');
insert into public.inventory_moves (id, client_id, item_id, kind, qty, location_id)
  select '11111111-0000-4000-8000-0000000000f9', 'd2000000-0000-4000-8000-000000000000', pg_temp.k('OS-1'), 'receive', 1, id
  from public.inventory_locations where name = 'Other shelf';
select pg_temp.as_jobs('d1000000-0000-4000-8000-000000000005');
select is(pg_temp.apply(pg_temp.ci('f'), pg_temp.k('job_f'),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000f9', 'TST-220', 1)), 'applied'),
          '42501: That part isn''t in this business.', 'a line id taken by another business: named');
select is((select client_id from public.inventory_moves where id = '11111111-0000-4000-8000-0000000000f9'),
          'd2000000-0000-4000-8000-000000000000'::uuid, 'and the other business''s move is untouched');

-- Another business's job: named.
select is(pg_temp.apply(pg_temp.ci('f'),
            (select id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000' limit 1),
            jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000f1', 'TST-220', 1)), 'applied'),
          '42501: That part isn''t in this business.', 'another business''s job: named');

-- ---------------------------------------------------------------- no lines (job e): Q2

select is(pg_temp.apply(pg_temp.ci('e'), pg_temp.k('job_e'), '[]', 'applied'), 'ok',
          'job e applied with no parts used');
select is(pg_temp.allocated_on(pg_temp.k('job_e'), 'TST-OIL'), 0::numeric, 'its 2 L of oil went back');
select is(pg_temp.on_hand('TST-OIL'), 16::numeric, 'oil: 14 + 2 = 16');

-- ---------------------------------------------------------------- never sent by the app: refused

select throws_ok(format($$select public.inventory_apply_checkin(%L, %L, '[{"item_id": "%s", "qty": 1}]', 'applied')$$,
                        pg_temp.ci('f'), pg_temp.k('job_f'), pg_temp.k('TST-220')),
                 '22023', 'This check-in has no id. Update the app and try again.', 'a line with no id');
select throws_ok(format('select public.inventory_apply_checkin(%L, %L, %L, %L)', pg_temp.ci('f'), pg_temp.k('job_f'),
                        jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000f2', 'TST-220', 0)), 'applied'),
                 '23514', 'Enter more than 0.', 'a line of 0');
select throws_ok(format('select public.inventory_apply_checkin(%L, %L, %L, %L)', pg_temp.ci('f'), pg_temp.k('job_f'),
                        jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000f3', 'TST-220', 1.5)), 'applied'),
                 '23514', 'TST-220 is counted in whole units.', 'half a kit');
select is((select count(*) from public.inventory_moves where job_id = pg_temp.k('job_f')), 0::bigint, 'nothing saved for job f');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- only through jobs_check_in

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok(format('select public.inventory_apply_checkin(%L, %L, %L, %L)', pg_temp.ci('f'), pg_temp.k('job_f'),
                        jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000f4', 'TST-220', 1)), 'applied'),
                 '42501', null, 'Tom can''t call it directly');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.inventory_apply_checkin(%L, %L, %L, %L)', pg_temp.ci('f'), pg_temp.k('job_f'),
                        jsonb_build_array(pg_temp.line('11111111-0000-4000-8000-0000000000f5', 'TST-220', 1)), 'applied'),
                 '42501', null, 'nor can the office');
select pg_temp.sign_out();

select * from finish();
rollback;
