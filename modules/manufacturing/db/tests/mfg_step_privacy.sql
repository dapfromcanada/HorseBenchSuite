-- Manufacturing, Phase 6 audit E1 (overseer 2027-01-01, Derek's rule of 2026-12-24: a person's
-- certifications are personal). A named certification gap on a step ("Tom isn't certified for
-- Welding.") is kept on the step, but only an admin, the person, or someone with the
-- certifications switch reads it. Everyone else reads the hidden words, as stations does.
-- Uses Grand River's seed order 5002 (Cut done, Weld and Assemble not); everything is rolled back.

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

-- Order 5002's Weld step, read as our side.
create temporary table weld on commit drop as
  select s.id from public.mfg_order_steps s
  join public.mfg_orders o on o.id = s.order_id
  join public.mfg_routing_steps r on r.id = s.step_id
  where o.client_id = 'd1000000-0000-4000-8000-000000000000' and o.number = 5002 and r.name = 'Weld';
grant select on weld to authenticated;
select is((select count(*) from weld), 1::bigint, 'seed order 5002 has a Weld step');

-- Tom (tech, no Welding) marks Weld done: he is told, and it is kept.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(public.mfg_mark_step_done((select id from weld)), array['Tom isn''t certified for Welding.'],
          'Tom is told he isn''t certified for Welding');
select is((select warnings from public.mfg_order_steps_v1 where id = (select id from weld)),
          array['Tom isn''t certified for Welding.'], 'Tom reads his own gap by name');
select pg_temp.sign_out();

-- Marcus (tech): the step shows as done by Tom, the gap without the certification.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');
select throws_ok($$select warnings from public.mfg_order_steps$$, '42501', null,
                 'Marcus can''t read the warnings column of the table');
select lives_ok($$select id, order_id, step_id, person_id, done_at from public.mfg_order_steps$$,
                'Marcus still reads the steps themselves');
select results_eq($$select person_id, done_at is not null, warnings from public.mfg_order_steps_v1
                    where id = (select id from weld)$$,
                  $$values ('d1000000-0000-4000-8000-000000000005'::uuid, true,
                            array['Tom is missing a certification this step needs.'])$$,
                  'Marcus reads the hidden words: who, not which certification');
select pg_temp.sign_out();

-- Dana (admin) reads it by name.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select warnings from public.mfg_order_steps_v1 where id = (select id from weld)),
          array['Tom isn''t certified for Welding.'], 'Dana (admin) reads Tom''s gap by name');
select is((select count(*) from public.mfg_order_steps_v1 v join public.mfg_orders o on o.id = v.order_id where o.number = 5002),
          3::bigint, 'the view gives every step of the order');
select pg_temp.sign_out();

-- Other Shop sees none of it.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from public.mfg_order_steps_v1), 0::bigint, 'Olive reads no Grand River steps');
select pg_temp.sign_out();

-- Anonymous: no rights at all.
select ok(not has_table_privilege('anon', 'public.mfg_order_steps_v1', 'select'), 'anon can''t read the steps view');

select * from finish();
rollback;
