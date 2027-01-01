-- Manufacturing, Phase 6 audit fixes (overseer 2027-01-01): E3 the material check filters by the
-- business itself; E6 with the add-on off its rows can't be read; E7 Finish with steps not done
-- warns, never blocks; E9 an emptied bill says so; E11 the five tables keep an audit trail.
-- Uses Grand River's seed (PC-1, orders 5001 planned and 5002 started, Cut done); rolled back.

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

create temporary table ids on commit drop as
  select (select id from public.mfg_orders where client_id = 'd1000000-0000-4000-8000-000000000000' and number = 5002) as o5002,
         (select p.id from public.mfg_products p join public.inventory_items i on i.id = p.part_id
          where p.client_id = 'd1000000-0000-4000-8000-000000000000' and i.part_number = 'PC-FRAME') as frame;
grant select on ids to authenticated;
select isnt((select o5002 from ids), null, 'seed order 5002 is there');

-- ---------------------------------------------------------------- E3: the business filter
select ok(pg_get_functiondef('public.mfg_check_rows(uuid, uuid)'::regprocedure) not like '%inventory_item_v1%',
          'the material check no longer reads inventory_item_v1 (it shows every shop to our side)');
select ok(pg_get_functiondef('public.mfg_check_rows(uuid, uuid)'::regprocedure) like '%inventory_part_stock(client,%',
          'the material check asks inventory for stock of its own business and parts only');

-- ---------------------------------------------------------------- E6: the add-on off hides its rows
create function pg_temp.seen() returns table (t text, n bigint) language sql as $$
  select 'products', count(*) from public.mfg_products union all
  select 'bill lines', count(*) from public.mfg_bom_lines union all
  select 'routing steps', count(*) from public.mfg_routing_steps union all
  select 'orders', count(*) from public.mfg_orders union all
  select 'order steps', count(*) from public.mfg_order_steps union all
  select 'orders view', count(*) from public.mfg_orders_v1 union all
  select 'order steps view', count(*) from public.mfg_order_steps_v1
$$;
grant execute on function pg_temp.seen() to authenticated;
select public.foundation_turn_module_off('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select results_eq($$select t, n from pg_temp.seen()$$,
                  $$values ('products', 0::bigint), ('bill lines', 0::bigint), ('routing steps', 0::bigint),
                           ('orders', 0::bigint), ('order steps', 0::bigint), ('orders view', 0::bigint),
                           ('order steps view', 0::bigint)$$,
                  'Manufacturing off: Tom reads no products, bills, steps or orders');
select pg_temp.sign_out();
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'manufacturing');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select results_eq($$select t, n from pg_temp.seen()$$,
                  $$values ('products', 2::bigint), ('bill lines', 5::bigint), ('routing steps', 3::bigint),
                           ('orders', 2::bigint), ('order steps', 3::bigint), ('orders view', 2::bigint),
                           ('order steps view', 3::bigint)$$,
                  'Manufacturing on: Tom reads Grand River''s 2 products, 5 bill lines, 3 steps, 2 orders');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- E7: Finish warns about steps
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is(public.mfg_finish_order((select o5002 from ids)), array['2 of 3 steps aren''t done.'],
          'Dana finishes 5002 with 1 of 3 steps done: a warning, not a block');
select is((select status from public.mfg_orders where id = (select o5002 from ids)), 'done', '5002 is done');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- E9: an emptied bill
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
insert into public.mfg_orders (id, product_id, qty) values ('e6390000-0000-4000-8000-0000000000f1', (select frame from ids), 1);
select lives_ok($$select public.mfg_start_order('e6390000-0000-4000-8000-0000000000f1')$$, 'a frame order starts');
delete from public.mfg_bom_lines where product_id = (select frame from ids);
select throws_ok($$select public.mfg_finish_order('e6390000-0000-4000-8000-0000000000f1')$$,
                 '23514', 'This order''s bill has no parts.', 'finishing with the bill emptied says so');
select is((select status from public.mfg_orders where id = 'e6390000-0000-4000-8000-0000000000f1'), 'started',
          'the order stays started');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- E11: the audit trail
select results_eq($$select c.relname::text collate "default" from pg_trigger t join pg_class c on c.oid = t.tgrelid
                    where t.tgfoid = 'public.foundation_audit'::regproc and c.relname::text like 'mfg\_%' and t.tgenabled <> 'D'
                    order by 1$$,
                  $$values ('mfg_bom_lines'::text), ('mfg_order_steps'), ('mfg_orders'), ('mfg_products'), ('mfg_routing_steps')$$,
                  'the five manufacturing tables have foundation''s audit trigger');
select ok((select count(*) from public.audit_log
           where client_id = 'd1000000-0000-4000-8000-000000000000' and table_name = 'mfg_bom_lines'
             and action = 'delete' and actor_user_id = 'd1000000-0000-4000-8000-000000000001') >= 2,
          'Dana''s removed bill lines are in the audit log, with who');

select * from finish();
rollback;
