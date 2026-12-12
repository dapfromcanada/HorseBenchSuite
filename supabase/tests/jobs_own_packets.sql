-- A tech reads only their own tablet packets (outside audit C3; Derek, 2026-12-12: "Yes, own
-- only"). job_checkouts holds each check-out's packet. A tech sees only the rows checked out to
-- them, straight from the table and through jobs_checkout_v1; office and admin still see everyone
-- in their business; another business sees none. Everything is rolled back.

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

create temp table t_job (id uuid, checkout_id uuid);
grant select, insert, update on t_job to public;

-- Grand River's check-outs before the test (seed: Marcus 1335, Aaron 1350, Sofia 1351, 1352, 1358).
create temp table t_seed as
  select count(*) as n from public.job_checkouts where client_id = 'd1000000-0000-4000-8000-000000000000';
grant select on t_seed to public;
select ok((select n from t_seed) >= 2, 'the seed has other people''s check-outs in Grand River');

-- One Hydraulic pump rebuild job, scheduled for Tom today (Priya, office), taken out by Tom.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Own packets test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_job (id) select id from x;
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', (select id from t_job),
                       'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today()), 'the job is scheduled for Tom today');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom, tech
update t_job set checkout_id = (public.jobs_check_out((select id from t_job), 'tab-own')->>'checkout_id')::uuid;

-- Tom: his own packet comes back; nobody else's does.
select is((select count(*) from public.job_checkouts where id = (select checkout_id from t_job)), 1::bigint,
          'Tom reads his own check-out');
select ok((select packet is not null from public.job_checkouts where id = (select checkout_id from t_job)),
          'Tom reads his own packet');
select is((select count(*) from public.job_checkouts where user_id <> 'd1000000-0000-4000-8000-000000000005'), 0::bigint,
          'Tom reads no one else''s check-outs or packets from the table');
select is((select count(*) from public.job_checkouts where id = 'd1000000-0000-4000-a000-000000000004'), 0::bigint,
          'Tom can''t read Aaron''s packet on job 1350 by its id');
select is((select count(*) from public.jobs_checkout_v1 where user_id <> 'd1000000-0000-4000-8000-000000000005'), 0::bigint,
          'Tom sees no one else''s check-outs through jobs_checkout_v1');
select is((select count(*) from public.jobs_checkout_v1 where checkout_id = (select checkout_id from t_job)), 1::bigint,
          'Tom sees his own check-out through jobs_checkout_v1');
select pg_temp.sign_out();

-- Another tech: only their own (Marcus has 1335 in the seed), not Tom's.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select is((select count(*) from public.job_checkouts where id = (select checkout_id from t_job)), 0::bigint,
          'Marcus can''t read Tom''s packet');
select is((select count(*) from public.job_checkouts where user_id <> 'd1000000-0000-4000-8000-000000000003'), 0::bigint,
          'Marcus reads no one else''s check-outs');
select is((select count(*) from public.job_checkouts where id = 'd1000000-0000-4000-a000-000000000001'), 1::bigint,
          'Marcus still reads his own check-out on 1335');
select pg_temp.sign_out();

-- Office and admin: everyone's in their business, Tom's included.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select is((select count(*) from public.job_checkouts), (select n + 1 from t_seed),
          'Priya (office) reads everyone''s check-outs');
select is((select count(*) from public.job_checkouts where id = (select checkout_id from t_job) and packet is not null), 1::bigint,
          'Priya reads Tom''s packet');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');  -- Dana, admin
select is((select count(*) from public.job_checkouts), (select n + 1 from t_seed),
          'Dana (admin) reads everyone''s check-outs');
select is((select count(*) from public.jobs_checkout_v1 where checkout_id = (select checkout_id from t_job)), 1::bigint,
          'Dana sees Tom''s check-out through jobs_checkout_v1');
select pg_temp.sign_out();

-- Another business: none of Grand River's.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop admin
select is((select count(*) from public.job_checkouts where client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'another business reads none of Grand River''s check-outs');
select pg_temp.sign_out();

select * from finish();
rollback;
