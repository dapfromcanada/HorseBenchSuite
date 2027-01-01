-- Add-on off (modules/inventory/SPEC.md "Tests": Add-on off): Other Shop has inventory off, so
-- every inventory function and every write is refused with "Parts isn't turned on for this
-- business."; nothing is deleted when it's off. Grand River turned off for a moment: the same.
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
-- As jobs_check_in calls it: our side (postgres), with the tablet person's sign-in.
create function pg_temp.as_jobs(uid uuid) returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
end $$;

create temp table k (name text primary key, id uuid);
grant select on k to public;
create function pg_temp.k(n text) returns uuid language sql as $$ select id from k where name = n $$;

select ok(not exists (select 1 from public.client_modules where client_id = 'd2000000-0000-4000-8000-000000000000'
                      and module = 'inventory' and is_on), 'Other Shop has inventory off');

-- Rows made by our side (as if it had been on once): a part, a location, a stock move.
insert into public.inventory_items (client_id, part_number, name) values ('d2000000-0000-4000-8000-000000000000', 'OS-1', 'Other part');
insert into public.inventory_locations (client_id, name) values ('d2000000-0000-4000-8000-000000000000', 'Other shelf');
insert into k select 'item', id from public.inventory_items where part_number = 'OS-1';
insert into k select 'loc', id from public.inventory_locations where name = 'Other shelf';
insert into k select 'job', id from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000'
  and status in ('open', 'scheduled') order by number limit 1;
insert into public.inventory_moves (client_id, item_id, kind, qty, location_id)
  values ('d2000000-0000-4000-8000-000000000000', pg_temp.k('item'), 'receive', 3, pg_temp.k('loc'));
-- A check-in row of Other Shop for the hook (as jobs would have saved it).
insert into public.job_checkouts (id, client_id, job_id, user_id, device_id, work_on, packet)
  values ('a0000000-0000-4000-8000-0000000000a1', 'd2000000-0000-4000-8000-000000000000', pg_temp.k('job'),
          'd2000000-0000-4000-8000-000000000002', 'tab-os', current_date, '{}');
insert into public.job_checkins (id, client_id, checkout_id, outcome)
  values ('a0000000-0000-4000-8000-0000000000c1', 'd2000000-0000-4000-8000-000000000000',
          'a0000000-0000-4000-8000-0000000000a1', 'applied');

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop's admin
select throws_ok($$insert into public.inventory_items (part_number, name) values ('OS-2', 'New')$$,
                 '42501', 'Parts isn''t turned on for this business.', 'add a part: refused');
select throws_ok(format('update public.inventory_items set name = %L where id = %L', 'Renamed', pg_temp.k('item')),
                 '42501', 'Parts isn''t turned on for this business.', 'edit a part: refused');
select throws_ok(format('delete from public.inventory_items where id = %L', pg_temp.k('item')),
                 '42501', 'Parts isn''t turned on for this business.', 'delete a part: refused');
select throws_ok($$insert into public.inventory_locations (name) values ('Shop')$$,
                 '42501', 'Parts isn''t turned on for this business.', 'add a location: refused');
select throws_ok(format('update public.inventory_locations set archived = true where id = %L', pg_temp.k('loc')),
                 '42501', 'Parts isn''t turned on for this business.', 'archive a location: refused');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id) values (%L, 'receive', 1, %L)$$,
                        pg_temp.k('item'), pg_temp.k('loc')),
                 '42501', 'Parts isn''t turned on for this business.', 'receive: refused');
select throws_ok(format($$insert into public.inventory_moves (item_id, kind, qty, location_id, reason) values (%L, 'count', -1, %L, 'x')$$,
                        pg_temp.k('item'), pg_temp.k('loc')),
                 '42501', 'Parts isn''t turned on for this business.', 'count: refused');
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('item'), pg_temp.k('loc')),
                 '42501', 'Parts isn''t turned on for this business.', 'inventory_allocate: refused');
select throws_ok(format('select public.inventory_return(%L, %L, 1)', pg_temp.k('job'), pg_temp.k('item')),
                 '42501', 'Parts isn''t turned on for this business.', 'inventory_return: refused');
select throws_ok(format($$select public.inventory_use(%L, '[{"item_id": "%s", "qty": 1}]')$$, pg_temp.k('job'), pg_temp.k('item')),
                 '42501', 'Parts isn''t turned on for this business.', 'inventory_use: refused');
select results_eq($$select done, missing from public.inventory_setup_status()$$,
                  $$values (false, array['Parts isn''t turned on for this business.'])$$, 'inventory_setup_status: says so');
-- Nothing is deleted while it's off: its own rows can still be read.
select is((select on_hand from public.inventory_item_v1 where part_number = 'OS-1'), 3::numeric,
          'its rows are kept and readable (3 on hand)');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');  -- Otto, Other Shop's tech
select throws_ok(format('select public.inventory_allocate(%L, %L, 1, %L)', pg_temp.k('job'), pg_temp.k('item'), pg_temp.k('loc')),
                 '42501', 'Parts isn''t turned on for this business.', 'a tech gets the same sentence first');
select pg_temp.sign_out();

-- The tablet side, as jobs calls it (our side, Otto signed in): the packet is refused; parts
-- lines are refused with 42501 (jobs then saves the check-in as needs review); no lines: nothing to do.
select pg_temp.as_jobs('d2000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.inventory_packet_parts(%L)', pg_temp.k('job')),
                 '42501', 'Parts isn''t turned on for this business.', 'inventory_packet_parts: refused');
select throws_ok(format('select public.inventory_apply_checkin(%L, %L, %L, %L)', 'a0000000-0000-4000-8000-0000000000c1', pg_temp.k('job'),
                        format('[{"id": "a0000000-0000-4000-8000-00000000000f", "item_id": "%s", "qty": 1}]', pg_temp.k('item')), 'applied'),
                 '42501', 'Parts isn''t turned on for this business.', 'inventory_apply_checkin with a line: refused');
select lives_ok(format('select public.inventory_apply_checkin(%L, %L, %L, %L)', 'a0000000-0000-4000-8000-0000000000c1', pg_temp.k('job'),
                       '[]', 'applied'),
                'inventory_apply_checkin with no lines: nothing to do');
select pg_temp.sign_out();
select is((select count(*) from public.inventory_moves where client_id = 'd2000000-0000-4000-8000-000000000000'), 1::bigint,
          'no move saved for Other Shop');

-- Grand River with the add-on turned off for a moment: the same; turned back on: works.
-- This test sets the add-ons it needs itself, so it passes whatever the seed turns on: any
-- add-on that needs Parts (Manufacturing, when it's on) is turned off first and back on after.
create temp table needs_parts as
  select cm.module from public.client_modules cm join public.modules m on m.code = cm.module
  where cm.client_id = 'd1000000-0000-4000-8000-000000000000' and cm.is_on and 'inventory' = any (m.requires);
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', module) from needs_parts;
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'inventory');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya
select throws_ok($$insert into public.inventory_locations (name) values ('Off test')$$,
                 '42501', 'Parts isn''t turned on for this business.', 'Grand River off: refused too');
select pg_temp.sign_out();
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'inventory');
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', module) from needs_parts;
select is((select count(*) from public.client_modules cm join needs_parts n using (module)
           where cm.client_id = 'd1000000-0000-4000-8000-000000000000' and cm.is_on),
          (select count(*) from needs_parts), 'the add-ons that need Parts are back on');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$insert into public.inventory_locations (name) values ('Off test')$$, 'Grand River on again: works');
select pg_temp.sign_out();

select * from finish();
rollback;
