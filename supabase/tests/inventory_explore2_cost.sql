-- Second exploratory pass #2 (overseer 2026-12-31): a person who can't see part cost never changes
-- it. Saving a part with "See part cost" Off used to send the hidden, empty Cost back as 0 and wipe
-- the cost. The database keeps the cost on any app save by such a person (a new part gets 0), so
-- the form leaving cost out is not the only guard.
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
create function pg_temp.cost(n text) returns integer language sql as $$
  select cost_cents from public.inventory_items
  where client_id = 'd1000000-0000-4000-8000-000000000000' and part_number = n
$$;
create function pg_temp.price(n text) returns integer language sql as $$
  select price_cents from public.inventory_items
  where client_id = 'd1000000-0000-4000-8000-000000000000' and part_number = n
$$;

select is(pg_temp.cost('BELT-5V1000'), 2650, 'seed: BELT-5V1000 costs 2650');

-- Our side, as the overseer's probe does: "See part cost" Off for Priya (office).
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'see_cost', false);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(not public.inventory_caller_sees_cost(), 'Priya can''t see cost now');
-- What the old form sent: the price she changed, and the hidden Cost as 0.
select lives_ok($$ update public.inventory_items set price_cents = 5200, cost_cents = 0
                   where part_number = 'BELT-5V1000' $$, 'Priya saves BELT-5V1000 with a new price');
select pg_temp.sign_out();
select is(pg_temp.price('BELT-5V1000'), 5200, 'the price is saved');
select is(pg_temp.cost('BELT-5V1000'), 2650, '#2: the cost stays 2650');

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
update public.inventory_items set cost_cents = 9999 where part_number = 'BELT-5V1000';
insert into public.inventory_items (part_number, name, unit, cost_cents, price_cents) values ('X7-NEW', 'New part (X7 test)', 'each', 1234, 500);
select pg_temp.sign_out();
select is(pg_temp.cost('BELT-5V1000'), 2650, 'a cost she sends on purpose is kept out too');
select is(pg_temp.cost('X7-NEW'), 0, 'a new part she adds gets no cost');
select is(pg_temp.price('X7-NEW'), 500, 'but its price');

-- Someone who sees cost still changes it.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
update public.inventory_items set cost_cents = 2700 where part_number = 'BELT-5V1000';
select pg_temp.sign_out();
select is(pg_temp.cost('BELT-5V1000'), 2700, 'Dana (owner, sees cost) changes the cost');

-- And Priya again, with the switch back On.
delete from public.person_permissions
where client_id = 'd1000000-0000-4000-8000-000000000000' and user_id = 'd1000000-0000-4000-8000-000000000002' and permission = 'see_cost';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
update public.inventory_items set cost_cents = 2800 where part_number = 'BELT-5V1000';
select pg_temp.sign_out();
select is(pg_temp.cost('BELT-5V1000'), 2800, 'Priya with See part cost On changes it');

select * from finish();
rollback;