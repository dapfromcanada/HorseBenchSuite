-- Phase 5 slice 5.7 (Derek approved 2026-12-23; oversight/SPEC_DRAFT_5_7_to_buy.md and jobs SPEC
-- "Slice 5.7"): the to_buy warning, read from inventory's inventory_buy_v1. One per work order
-- while it has lines requested or ordered, in jobs_work_order_warnings_v1 (kind to_buy) and the
-- tablet packet; gone when every line is received or cancelled; hidden with the inventory add-on
-- off; never a block; the wall between businesses. Everything is rolled back.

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

-- Grand River (inventory add-on on): Priya office (jobs, buy), Marcus and Aaron techs.
-- Other Shop: Olive owner.
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.aaron() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v jsonb);
grant select, insert, update on t_vals to public;
create function pg_temp.keep(k text, v jsonb) returns void language sql as $$
  insert into t_vals values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.got(k text) returns jsonb language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.id(k text) returns uuid language sql as $$ select (v #>> '{}')::uuid from t_vals where k = $1 $$;
create function pg_temp.to_buy() returns text[] language sql as $$
  select coalesce(array_agg(x.message order by x.position), '{}') from public.jobs_work_order_warnings_v1 x
  where x.work_order_id = pg_temp.id('wo') and x.kind = 'to_buy' $$;

-- The part, the vendor and the location (Grand River's own, from the seed).
select pg_temp.keep('part', to_jsonb((select id from public.inventory_items
                                      where client_id = 'd1000000-0000-4000-8000-000000000000' order by part_number limit 1)));
select pg_temp.keep('part_name', to_jsonb((select name from public.inventory_items where id = pg_temp.id('part'))));
select pg_temp.keep('vendor', to_jsonb((select id from public.vendors
                                        where client_id = 'd1000000-0000-4000-8000-000000000000' order by name limit 1)));
select pg_temp.keep('shop', to_jsonb((select id from public.inventory_locations
                                      where client_id = 'd1000000-0000-4000-8000-000000000000' order by name limit 1)));
select ok(pg_temp.id('part') is not null and pg_temp.id('vendor') is not null and pg_temp.id('shop') is not null,
          'setup: Grand River has a part, a vendor and a location');

select is((select version from public.module_versions where module = 'jobs'), '0.10.13', 'version: jobs 0.10.13 (second exploratory pass)');

-- ---------------------------------------------------------------- the job (Priya)
-- "Set, level, anchor", today, Aaron supervises, Marcus crew.

select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Machine move, to-buy check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', to_jsonb(j.id) from j;
select pg_temp.keep('wo', to_jsonb(public.jobs_save_work_order(null, pg_temp.id('job'), 'Set, level, anchor', pg_temp.shop_today(),
                                                               '07:00', 240, null, '{}')));
select public.scheduling_set_supervisor(pg_temp.id('wo'), pg_temp.aaron());
select public.scheduling_add_crew(pg_temp.id('wo'), pg_temp.marcus());

select is(pg_temp.to_buy(), '{}'::text[], 'none: no lines, no to_buy warning');
select pg_temp.keep('before', to_jsonb((select array_agg(message order by position) from public.jobs_work_order_warnings_v1
                                        where work_order_id = pg_temp.id('wo'))));

-- ---------------------------------------------------------------- two lines asked for
select pg_temp.keep('bolts', to_jsonb(public.inventory_buy_request(pg_temp.id('wo'), pg_temp.id('part'), null, 8, null, null, null)));
select pg_temp.keep('shims', to_jsonb(public.inventory_buy_request(pg_temp.id('wo'), null, 'Shims', 1, 'pack', null, null)));

-- Asked for in one save: in name order.
select pg_temp.keep('two', to_jsonb(format('2 things still to buy: %s.',
  (select string_agg(x, ', ' order by x) from unnest(array[format('%s (requested)', pg_temp.got('part_name') #>> '{}'), 'Shims (requested)']) x))));
select is(pg_temp.to_buy(), array[pg_temp.got('two') #>> '{}'], 'requested: one warning names both lines and their status');
select is((select count(*) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.id('wo') and kind = 'to_buy'),
          1::bigint, 'requested: one warning per work order, not one per line');
select is((select coalesce(array_agg(message order by position), '{}') from public.jobs_work_order_warnings_v1
           where work_order_id = pg_temp.id('wo') and kind <> 'to_buy'),
          (select array(select jsonb_array_elements_text(coalesce(pg_temp.got('before'), '[]'::jsonb)))),
          'requested: every other warning stays exactly as it was');
select ok((select max(position) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.id('wo') and kind = 'to_buy')
          >= all (select position from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.id('wo')),
          'requested: it comes last');
select is(public.jobs_work_order_planning_warnings(pg_temp.id('wo')), array[pg_temp.got('two') #>> '{}'],
          'requested: the same words in the planning warnings');
select pg_temp.sign_out();

-- Marcus (on the crew) sees it.
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.to_buy(), array[pg_temp.got('two') #>> '{}'], 'crew: Marcus sees the same warning');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- ordered, then received
select pg_temp.sign_in(pg_temp.priya());
select public.inventory_buy_order(pg_temp.id('bolts'), pg_temp.id('vendor'));
select is(pg_temp.to_buy(),
          array[format('2 things still to buy: %s.',
            (select string_agg(x, ', ' order by x) from unnest(array[format('%s (ordered)', pg_temp.got('part_name') #>> '{}'), 'Shims (requested)']) x))],
          'ordered: the bolts now say ordered');
select public.inventory_buy_receive(pg_temp.id('bolts'), pg_temp.id('shop'), null);
select is(pg_temp.to_buy(), array['1 thing still to buy: Shims (requested).'], 'received: only the shims are left, "1 thing"');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the tablet packet
select pg_temp.sign_in(pg_temp.aaron());
select pg_temp.keep('packet', public.jobs_check_out_work_order(pg_temp.id('wo'), 'tablet-B'));
select pg_temp.sign_out();
select ok((pg_temp.got('packet') -> 'warnings') @> '["1 thing still to buy: Shims (requested)."]'::jsonb,
          'packet: the to-buy warning goes out with the work order');
select is((pg_temp.got('packet') -> 'warnings') ->> (jsonb_array_length(pg_temp.got('packet') -> 'warnings') - 1),
          '1 thing still to buy: Shims (requested).', 'packet: last, after the other warnings');

-- ---------------------------------------------------------------- never a block
select pg_temp.sign_in(pg_temp.priya());
select is((select count(*) from public.jobs_work_order_checkout_v1 where work_order_id = pg_temp.id('wo')), 1::bigint,
          'never a block: the work order went out with a line still to buy');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the wall
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.id('wo')), 0::bigint,
          'wall: Other Shop sees none of Grand River''s warnings');
select is((select count(*) from public.jobs_work_order_warnings_v1 where kind = 'to_buy'), 0::bigint,
          'wall: and no to_buy warning at all');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the inventory add-on off
-- Manufacturing needs inventory, so it goes off first and back as it was after, whatever the seed has.
create temp table t_mfg_was as select is_on from public.client_modules
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'manufacturing';
update public.client_modules set is_on = false
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'manufacturing';
update public.client_modules set is_on = false
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'inventory';
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.to_buy(), '{}'::text[], 'add-on off: the warning hides');
select pg_temp.sign_out();
update public.client_modules set is_on = true
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'inventory';
update public.client_modules c set is_on = w.is_on from t_mfg_was w
where c.client_id = 'd1000000-0000-4000-8000-000000000000' and c.module = 'manufacturing';

-- ---------------------------------------------------------------- cancelled: gone
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.to_buy(), array['1 thing still to buy: Shims (requested).'], 'add-on on again: it shows again');
select public.inventory_buy_cancel(pg_temp.id('shims'));
select is(pg_temp.to_buy(), '{}'::text[], 'cancelled: every line received or cancelled, the warning is gone');
select pg_temp.sign_out();

select * from finish();
rollback;
