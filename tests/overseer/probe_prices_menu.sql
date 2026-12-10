-- Overseer's own probes of the part-prices switch (inventory) and the menu per person
-- (foundation), 2026-12-10. Run on a fresh seed, under the db lock. Everything rolls back.
\set ON_ERROR_STOP off
\pset tuples_only on
begin;

create temp table probe_result (n serial, check_name text, ok boolean, detail text);
grant all on probe_result to authenticated, anon;
grant usage on sequence probe_result_n_seq to authenticated, anon;

create or replace function pg_temp.expect_refused(label text, sql text) returns void language plpgsql as $$
begin
  begin
    execute sql;
    insert into probe_result (check_name, ok, detail) values (label, false, 'NOT refused');
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, true, sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_rows(label text, sql text, want bigint) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got = want, format('got %s, want %s', got, want));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_some(label text, sql text) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got > 0, format('got %s, want > 0', got));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
end $$;

-- People (seed): GR = Grand River, OS = Other Shop.
--   Dana d1..01 admin, Priya d1..02 office, Tom d1..05 tech, Jordan d1..08 tech (hides Customers);
--   Olive d2..01 admin, Otto d2..02 tech (hides Customers).

-- ------------------------------------------------------------------ Tom, switch off (seed)
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_refused('Tom: price_cents straight from inventory_items', $q$select count(price_cents) from public.inventory_items$q$);
select pg_temp.expect_refused('Tom: cost_cents straight from inventory_items', $q$select count(cost_cents) from public.inventory_items$q$);
select pg_temp.expect_refused('Tom: price_cents straight from inventory_moves', $q$select count(price_cents) from public.inventory_moves$q$);
select pg_temp.expect_some('Tom: still reads the parts list', $q$select count(*) from public.inventory_item_v1$q$);
select pg_temp.expect_rows('Tom, switch off: no prices in inventory_item_v1', $q$select count(price_cents) from public.inventory_item_v1$q$, 0);
select pg_temp.expect_rows('Tom: no costs in inventory_item_v1', $q$select count(cost_cents) from public.inventory_item_v1$q$, 0);
select pg_temp.expect_rows('Tom, switch off: no prices in inventory_job_parts_v1', $q$select count(*) from public.inventory_job_parts_v1 v where to_jsonb(v) ->> 'price_cents' is not null or to_jsonb(v) ->> 'cost_cents' is not null$q$, 0);
select pg_temp.expect_rows('Tom, switch off: no prices in inventory_move_v1', $q$select count(*) from public.inventory_move_v1 v where to_jsonb(v) ->> 'price_cents' is not null or to_jsonb(v) ->> 'cost_cents' is not null$q$, 0);
select pg_temp.expect_rows('Tom: reads no audit rows', $q$select count(*) from public.audit_log$q$, 0);
select pg_temp.expect_rows('Tom: no money figures in invoices', $q$select count(*) from public.money_invoices$q$, 0);
select pg_temp.expect_refused('Tom: cannot turn the switch on', $q$select public.inventory_set_techs_see_prices(true)$q$);
select pg_temp.expect_refused('Tom: cannot write the switch row', $q$update public.inventory_settings set techs_see_prices = true$q$);
-- Menu
select pg_temp.expect_rows('Tom: Money not in his menu', $q$select count(*) from public.foundation_my_modules() where code = 'money' and in_menu$q$, 0);
select pg_temp.expect_rows('Tom: Reports (not built) not in his menu', $q$select count(*) from public.foundation_my_modules() where code = 'reports' and in_menu$q$, 0);
select pg_temp.expect_some('Tom: Jobs in his menu', $q$select count(*) from public.foundation_my_modules() where code = 'jobs' and in_menu$q$);
select pg_temp.expect_refused('Tom: cannot change his own menu', $q$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000005', 'customers', false)$q$);
select pg_temp.expect_refused('Tom: cannot read Jordan''s menu settings', $q$select count(*) from public.foundation_person_menu('d1000000-0000-4000-8000-000000000008')$q$);
reset role;

-- ------------------------------------------------------------------ Jordan (hides Customers in the seed)
select pg_temp.as_user('d1000000-0000-4000-8000-000000000008');
set local role authenticated;
select pg_temp.expect_rows('Jordan: Customers hidden by the admin', $q$select count(*) from public.foundation_my_modules() where code = 'customers' and in_menu$q$, 0);
select pg_temp.expect_some('Jordan: Jobs still shown', $q$select count(*) from public.foundation_my_modules() where code = 'jobs' and in_menu$q$);
reset role;

-- ------------------------------------------------------------------ Priya (office)
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_some('Priya: sees prices', $q$select count(price_cents) from public.inventory_item_v1$q$);
select pg_temp.expect_some('Priya: sees costs', $q$select count(cost_cents) from public.inventory_item_v1$q$);
select pg_temp.expect_some('Priya: reads audit rows', $q$select count(*) from public.audit_log$q$);
select pg_temp.expect_refused('Priya: cannot turn the switch on', $q$select public.inventory_set_techs_see_prices(true)$q$);
select pg_temp.expect_refused('Priya: cannot change a menu', $q$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000005', 'customers', false)$q$);
select pg_temp.expect_some('Priya: Money in her menu', $q$select count(*) from public.foundation_my_modules() where code = 'money' and in_menu$q$);
reset role;

-- ------------------------------------------------------------------ Dana (admin)
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated;
select pg_temp.expect_refused('Dana: Money shown for a tech is refused', $q$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000005', 'money', true)$q$);
select pg_temp.expect_refused('Dana: cannot hide anything for herself (admin)', $q$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000001', 'jobs', false)$q$);
select pg_temp.expect_refused('Dana: cannot change Otto (Other Shop)', $q$select public.foundation_set_person_menu('d2000000-0000-4000-8000-000000000002', 'jobs', false)$q$);
select pg_temp.expect_refused('Dana: cannot read Otto''s menu', $q$select count(*) from public.foundation_person_menu('d2000000-0000-4000-8000-000000000002')$q$);
select pg_temp.expect_refused('Dana: no such module', $q$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000005', 'nosuch', false)$q$);
select pg_temp.expect_rows('Dana: sees only GR''s menu rows', $q$select count(*) from public.person_menu where client_id <> 'd1000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Dana: sees only GR''s switch', $q$select count(*) from public.inventory_settings where client_id <> 'd1000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Dana: Reports (not built) not in her menu', $q$select count(*) from public.foundation_my_modules() where code = 'reports' and in_menu$q$, 0);
select pg_temp.expect_rows('Dana: hides Customers for Tom', $q$select count(*) from (select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000005', 'customers', false)) x$q$, 1);
select pg_temp.expect_rows('Dana: turns the switch on', $q$select count(*) from (select public.inventory_set_techs_see_prices(true)) x$q$, 1);
reset role;

-- ------------------------------------------------------------------ Tom, switch on
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated;
select pg_temp.expect_rows('Tom: Customers now hidden for him', $q$select count(*) from public.foundation_my_modules() where code = 'customers' and in_menu$q$, 0);
select pg_temp.expect_some('Tom, switch on: sees prices', $q$select count(price_cents) from public.inventory_item_v1$q$);
select pg_temp.expect_rows('Tom, switch on: still no costs', $q$select count(cost_cents) from public.inventory_item_v1$q$, 0);
select pg_temp.expect_refused('Tom, switch on: still no price_cents from the table', $q$select count(price_cents) from public.inventory_items$q$);
select pg_temp.expect_rows('Tom, switch on: still no audit rows', $q$select count(*) from public.audit_log$q$, 0);
reset role;

-- ------------------------------------------------------------------ Otto (Other Shop tech)
select pg_temp.as_user('d2000000-0000-4000-8000-000000000002');
set local role authenticated;
select pg_temp.expect_rows('Otto: GR''s switch does not reach him', $q$select count(price_cents) from public.inventory_item_v1$q$, 0);
select pg_temp.expect_rows('Otto: sees no GR parts', $q$select count(*) from public.inventory_item_v1 v join public.inventory_items i using (id) where i.client_id = 'd1000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Otto: Customers hidden (seed)', $q$select count(*) from public.foundation_my_modules() where code = 'customers' and in_menu$q$, 0);
reset role;

-- ------------------------------------------------------------------ anonymous
select set_config('request.jwt.claims', '{"role":"anon"}', true);
set local role anon;
select pg_temp.expect_refused('anonymous: no parts (refused)', $q$select count(*) from public.inventory_item_v1$q$);
select pg_temp.expect_rows('anonymous: no menu rows', $q$select count(*) from public.foundation_my_modules() where in_menu$q$, 0);
select pg_temp.expect_refused('anonymous: cannot change a menu', $q$select public.foundation_set_person_menu('d1000000-0000-4000-8000-000000000005', 'customers', true)$q$);
reset role;

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;
