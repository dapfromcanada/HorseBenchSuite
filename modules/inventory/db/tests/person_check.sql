-- A person changes prices (audit C2; foundation SPEC "A person approves", Derek 2026-12-12).
-- A token with the agent mark (hbs_agent: true, top level or in app_metadata) can't change a
-- part's cost or price, in the table or by import, nor the "techs see prices" switch:
-- "A person has to do this." (42501). Since audit D3 (Derek 2026-12-24) it can't change a part at all;
-- the import preview still works. person_everywhere.sql covers the rest.
-- Without the mark, the same people do the same changes as today. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in_claims(claims jsonb) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', claims::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create temp table k (name text primary key, id uuid);
grant select on k to public;
insert into k select 'belt', id from public.inventory_items
  where client_id = 'd1000000-0000-4000-8000-000000000000' and part_number = 'BELT-A42';
-- Its price today, read as our side (app users can't read price columns; they only write them).
create temp table was (price integer);
grant select on was to public;
insert into was select price_cents from public.inventory_items where id = (select id from k where name = 'belt');

create temp table agent_file (rows jsonb);
grant select on agent_file to public;
insert into agent_file values ($j$[
  {"line": 2, "part_number": "AGT-IMP-1", "name": "Agent import", "unit": "each", "cost": "6.50", "price": "12.95",
   "on_hand": "", "location": ""}
]$j$);

select isnt((select id from k where name = 'belt'), null, 'the seed has BELT-A42 at Grand River');

-- ---------------------------------------------------------------- Priya with the agent mark

select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "hbs_agent": true}');

select throws_ok($$ update public.inventory_items set price_cents = 4321 where id = (select id from k where name = 'belt') $$,
  '42501', 'A person has to do this.', 'agent: changing a price is refused');
select throws_ok($$ update public.inventory_items set cost_cents = 1234 where id = (select id from k where name = 'belt') $$,
  '42501', 'A person has to do this.', 'agent: changing a cost is refused');
select throws_ok($$ insert into public.inventory_items (part_number, name, unit, price_cents) values ('AGT-1', 'Agent part', 'each', 500) $$,
  '42501', 'A person has to do this.', 'agent: a new part with a price is refused');
select throws_ok($$ insert into public.inventory_items (part_number, name, unit, cost_cents) values ('AGT-2', 'Agent part', 'each', 500) $$,
  '42501', 'A person has to do this.', 'agent: a new part with a cost is refused');
select throws_ok($$ select * from public.inventory_import((select rows from agent_file), true) $$,
  '42501', 'A person has to do this.', 'agent: importing parts with a cost and price is refused');

-- Not money: these work as before.
select throws_ok($$ update public.inventory_items set name = name || ' ' where id = (select id from k where name = 'belt') $$,
  '42501', 'A person has to do this.', 'agent: changing a part''s name is refused (D3)');
select throws_ok($$ update public.inventory_items set price_cents = (select price from was) where id = (select id from k where name = 'belt') $$,
  '42501', 'A person has to do this.', 'agent: saving a part, price unchanged, is refused (D3)');
select throws_ok($$ insert into public.inventory_items (part_number, name, unit) values ('AGT-3', 'Agent part, no price', 'each') $$,
  '42501', 'A person has to do this.', 'agent: a new part with no cost or price is refused (D3)');
select lives_ok($$ select * from public.inventory_import((select rows from agent_file), false) $$,
  'agent: the import preview (saves nothing) still works');

select pg_temp.sign_out();

-- ---------------------------------------------------------------- the mark in app_metadata

select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "app_metadata": {"hbs_agent": true}}');
select throws_ok($$ update public.inventory_items set price_cents = 4321 where id = (select id from k where name = 'belt') $$,
  '42501', 'A person has to do this.', 'agent (app_metadata mark): changing a price is refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- Dana (admin) with the mark: the switch

select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000001", "role": "authenticated", "hbs_agent": true}');
select throws_ok($$ select public.inventory_set_techs_see_prices(true) $$,
  '42501', 'A person has to do this.', 'agent: turning "techs see prices" on is refused');
select throws_ok($$ select public.inventory_set_techs_see_prices(false) $$,
  '42501', 'A person has to do this.', 'agent: turning "techs see prices" off is refused');
select throws_ok($$ update public.inventory_settings set techs_see_prices = not techs_see_prices $$,
  '42501', 'A person has to do this.', 'agent: changing the switch row directly is refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- people, as today

select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated"}');
select lives_ok($$ update public.inventory_items set price_cents = 4321, cost_cents = 1234 where id = (select id from k where name = 'belt') $$,
  'Priya (a person): changing a price and cost works');
select lives_ok($$ insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents) values ('PPL-1', 'Person part', 'each', 300, 700) $$,
  'Priya (a person): a new part with a cost and price works');
select pg_temp.sign_out();

select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000002", "role": "authenticated", "hbs_agent": false}');
select lives_ok($$ update public.inventory_items set price_cents = 4322 where id = (select id from k where name = 'belt') $$,
  'Priya with hbs_agent false is a person: changing a price works');
select pg_temp.sign_out();

select pg_temp.sign_in_claims('{"sub": "d1000000-0000-4000-8000-000000000001", "role": "authenticated"}');
select is(public.inventory_set_techs_see_prices(true), true, 'Dana (a person): turning the switch on works');
select is(public.inventory_set_techs_see_prices(false), false, 'Dana (a person): turning the switch off works');
select pg_temp.sign_out();

-- Our side (no app role) is not stopped by this rule.
select lives_ok($$ update public.inventory_items set price_cents = 4322 where id = (select id from k where name = 'belt') $$,
  'our side: changing a price is not stopped by the person rule');

select * from finish();
rollback;
