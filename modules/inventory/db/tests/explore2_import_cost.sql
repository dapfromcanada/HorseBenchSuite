-- Second exploratory pass #2, the part import (overseer 2026-12-31): when the person importing
-- can't see part cost, the import ignores the Cost column. It isn't checked (a value they can't see
-- never refuses a line), new parts get 0, and existing parts keep their cost (an import only adds
-- parts: an existing part number is a problem on its line). The screen says "Costs were left out
-- because you can't see part cost." (rules importCostNote).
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
create function pg_temp.problems(rows jsonb) returns text language sql as $$
  select coalesce(string_agg(array_to_string(problems, ' | '), ' / '), '')
  from public.inventory_import(rows, false) where cardinality(problems) > 0
$$;
grant execute on function pg_temp.problems(jsonb) to public;

-- Our side: "See part cost" Off for Priya (office).
insert into public.person_permissions (client_id, user_id, permission, is_on)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', 'see_cost', false);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is(pg_temp.problems('[{"part_number": "X7-IMP1", "name": "Imported (X7 test)", "cost": "abc", "price": "5"}]'), '',
  'a Cost she can''t see isn''t checked: no problem on the line');
select is(pg_temp.problems('[{"part_number": "X7-IMP1", "name": "Imported (X7 test)", "cost": "99999999999", "price": "5"}]'), '',
  'nor a huge one');
select is(pg_temp.problems('[{"part_number": "BELT-5V1000", "name": "Wedge belt 5V1000", "cost": "1.00", "price": "5"}]'),
  'Part number BELT-5V1000 is already used.', 'an existing part is still refused on its line');
select lives_ok($$ select * from public.inventory_import('[{"part_number": "X7-IMP2", "name": "Imported (X7 test)", "cost": "12.50", "price": "5"}]', true) $$,
  'she imports a part with a cost in the file');
select pg_temp.sign_out();
select is(pg_temp.cost('X7-IMP2'), 0, 'the new part gets no cost');
select is((select price_cents from public.inventory_items where part_number = 'X7-IMP2'), 500, 'but its price');
select is(pg_temp.cost('BELT-5V1000'), 2650, 'BELT-5V1000 keeps its cost');

-- With the switch back On the Cost column counts again.
delete from public.person_permissions
where client_id = 'd1000000-0000-4000-8000-000000000000' and user_id = 'd1000000-0000-4000-8000-000000000002' and permission = 'see_cost';
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is(pg_temp.problems('[{"part_number": "X7-IMP3", "name": "Imported (X7 test)", "cost": "abc", "price": "5"}]'),
  'Cost: Enter an amount of 0 or more, like 64.50.', 'with See part cost On a bad Cost is a problem again');
select lives_ok($$ select * from public.inventory_import('[{"part_number": "X7-IMP4", "name": "Imported (X7 test)", "cost": "12.50", "price": "5"}]', true) $$,
  'and she imports a part with its cost');
select pg_temp.sign_out();
select is(pg_temp.cost('X7-IMP4'), 1250, 'which is kept');

select * from finish();
rollback;