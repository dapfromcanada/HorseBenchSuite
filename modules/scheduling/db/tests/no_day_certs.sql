-- Explore pass, Phase 5, #4 (2026-12-27): a work order with no day yet lost every certification
-- warning as soon as anyone was put on it. Job 1347 WO 1 said "Nobody on this work order holds
-- Forklift"; adding Jordan, who holds nothing, silenced it. Now the people on it are checked with no
-- day too: a certification counts when it's good today. The sentence names no one and no day. Someone
-- on it who was turned off is named with no day too. Dates are the shop's own. Rolled back.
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
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.sofia()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000004'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.fn(k text) returns text[] language sql as $$ select public.scheduling_work_order_warnings(pg_temp.v(k)) $$;
create function pg_temp.nobody(what text) returns text[] language sql as $$
  select array[format('Warning: Nobody on this work order holds %s.', what)] $$;
create function pg_temp.kinds(names text[]) returns uuid[] language sql as $$
  select array_agg(id order by id) from public.certification_kinds
  where client_id = 'd1000000-0000-4000-8000-000000000000' and name = any (names) $$;

-- A job of a type that needs nothing; its work orders say what they need. None has a day.
select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'No day yet' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
insert into t select 'one', id from public.work_orders where job_id = pg_temp.v('job') and number = 1;
select public.jobs_save_work_order(pg_temp.v('one'), pg_temp.v('job'), 'Work order 1', null, null, null, null, pg_temp.kinds(array['Forklift']));
insert into t select 'both', public.jobs_save_work_order(null, pg_temp.v('job'), 'Needs two', null, null, null, null, pg_temp.kinds(array['Forklift', 'Lockout/tagout']));
insert into t select 'none', public.jobs_save_work_order(null, pg_temp.v('job'), 'Needs nothing', null, null, null, null, '{}');

-- ---------------------------------------------------------------- someone who holds nothing doesn't silence it

select is(pg_temp.fn('one'), pg_temp.nobody('Forklift'), 'work order 1, nobody on it: warned');
select is((select public.scheduling_add_crew(pg_temp.v('one'), pg_temp.jordan())), pg_temp.nobody('Forklift'),
  'work order 1: Jordan, who holds nothing, joins the crew: still warned (job 1347 WO 1)');
select is((select warnings from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('one')), pg_temp.nobody('Forklift'),
  'the schedule''s view says the same');
select is((select array_agg('Warning: ' || message order by position) from public.jobs_work_order_warnings_v1
           where work_order_id = pg_temp.v('one') and kind = 'certification'), pg_temp.nobody('Forklift'),
  'and jobs'' warnings view');
select is((select public.scheduling_set_supervisor(pg_temp.v('both'), pg_temp.jordan())), pg_temp.nobody('Forklift and Lockout/tagout'),
  'a supervisor who holds nothing: still warned, both named');

-- ---------------------------------------------------------------- only what nobody holds

select is((select public.scheduling_add_crew(pg_temp.v('both'), pg_temp.aaron())), pg_temp.nobody('Lockout/tagout'),
  'Aaron holds Forklift: only Lockout/tagout is left');
select is((select public.scheduling_add_crew(pg_temp.v('both'), pg_temp.sofia())), '{}'::text[],
  'Sofia holds Lockout/tagout: covered, no warning');
select is((select public.scheduling_add_crew(pg_temp.v('none'), pg_temp.jordan())), '{}'::text[], 'needs nothing: no warning');
select pg_temp.sign_out();

update public.person_certifications set expires_on = pg_temp.today() - 1
where user_id = pg_temp.sofia() and kind_id = any (pg_temp.kinds(array['Lockout/tagout']));
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.fn('both'), pg_temp.nobody('Lockout/tagout'), 'Sofia''s ran out yesterday: it no longer counts');
select pg_temp.sign_out();
update public.person_certifications set expires_on = pg_temp.today()
where user_id = pg_temp.sofia() and kind_id = any (pg_temp.kinds(array['Lockout/tagout']));
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.fn('both'), '{}'::text[], 'good through today: it counts');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- who sees it, and someone turned off

select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.fn('one'), pg_temp.nobody('Forklift'), 'another tech sees it too: it names no one');
select pg_temp.sign_out();
update public.users set status = 'disabled' where id in (pg_temp.jordan(), pg_temp.sofia());
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.fn('one'), array['Warning: Jordan Price isn''t an active member of this business.'] || pg_temp.nobody('Forklift'),
  'Jordan turned off, no day: Priya is told, and that nobody holds Forklift');
select is(pg_temp.fn('none'), array['Warning: Jordan Price isn''t an active member of this business.'],
  'turned off on work that needs nothing, no day: told too');
select is(pg_temp.fn('both'), array['Warning: Jordan Price isn''t an active member of this business.',
                                    'Warning: Sofia Duarte isn''t an active member of this business.'] || pg_temp.nobody('Lockout/tagout'),
  'Sofia turned off: her Lockout/tagout no longer counts, Aaron''s Forklift does');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.marcus());
select is(pg_temp.fn('one'), pg_temp.nobody('Forklift'), 'Marcus, another tech: only the unnamed one');
select is(pg_temp.fn('none'), '{}'::text[], 'Marcus: no one is named to him');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.olive());
select is(pg_temp.fn('one'), '{}'::text[], 'isolation: Olive (Other Shop) gets nothing');
select pg_temp.sign_out();

-- Our side with no person signed in has no business: nothing, never an error.
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
set local role service_role;
select is(pg_temp.fn('one'), '{}'::text[], 'our side, nobody signed in: nothing, and no error');
reset role;
select is(public.scheduling_work_order_cert_warnings(pg_temp.v('one'), null, true), '{}'::text[], 'the full check with no day: the same');

select * from finish();
rollback;
