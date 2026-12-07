-- jobs_my_checkout_state_v1 (slice j, agreed with shell by mail 2026-12-07): the tablet's own
-- check-outs and what became of them, so the offline store can show "Recalled by the office:
-- <reason>" at the next sync. Each person sees only their own check-outs, in their own business:
-- not another tech's, not the office's view of everyone, not another business's.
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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

create temp table t_job (id uuid, checkout_id uuid);
grant select, insert, update on t_job to public;

-- The view's columns, exactly as agreed with shell.
select columns_are('public', 'jobs_my_checkout_state_v1',
                   array['checkout_id', 'job_id', 'state', 'recalled_at', 'recall_reason', 'recalled_on'],
                   'the view has the agreed columns');

-- One Hydraulic pump rebuild job, scheduled for Tom today (Priya, office), taken out by Tom.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Checkout state test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.name = 'Hydraulic pump rebuild'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_job (id) select id from x;
select lives_ok(format('select public.scheduling_assign(%L, %L, %L, null, null)', (select id from t_job),
                       'd1000000-0000-4000-8000-000000000005', pg_temp.shop_today()), 'the job is scheduled for Tom today');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');  -- Tom
update t_job set checkout_id = (public.jobs_check_out((select id from t_job), 'tab-state')->>'checkout_id')::uuid;
select results_eq(
  format('select job_id, state, recalled_at, recall_reason, recalled_on from public.jobs_my_checkout_state_v1 where checkout_id = %L',
         (select checkout_id from t_job)),
  format('values (%L::uuid, ''out''::text, null::timestamptz, null::text, null::date)', (select id from t_job)),
  'Tom sees his check-out as out, not recalled');
select pg_temp.sign_out();

-- Nobody else sees Tom's check-out here: another tech, the office, another business.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select is((select count(*) from public.jobs_my_checkout_state_v1 where checkout_id = (select checkout_id from t_job)), 0::bigint,
          'another tech doesn''t see Tom''s check-out');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select is((select count(*) from public.jobs_my_checkout_state_v1 where checkout_id = (select checkout_id from t_job)), 0::bigint,
          'the office doesn''t see Tom''s check-out in this view (it has jobs_checkout_v1)');
select pg_temp.sign_out();
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop
select is((select count(*) from public.jobs_my_checkout_state_v1 v
           join public.job_checkouts c on c.id = v.checkout_id
           where c.client_id <> 'd2000000-0000-4000-8000-000000000000'), 0::bigint,
          'another business sees none of Grand River''s check-outs');
select is((select count(*) from public.jobs_my_checkout_state_v1 where checkout_id = (select checkout_id from t_job)), 0::bigint,
          'another business doesn''t see Tom''s check-out');
select pg_temp.sign_out();

-- Signed out: no rows and no access.
set local role anon;
select throws_ok('select * from public.jobs_my_checkout_state_v1', '42501', null, 'signed out: refused');
reset role;

-- The office recalls it; Tom's tablet then sees recalled, when (the shop's date) and why.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(format('select public.scheduling_recall(%L, %L)', (select id from t_job), '  Customer moved the visit  '),
                'the office recalls the job');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select results_eq(
  format('select state, recall_reason, recalled_on, recalled_at is not null from public.jobs_my_checkout_state_v1 where checkout_id = %L',
         (select checkout_id from t_job)),
  format('values (''recalled''::text, ''Customer moved the visit''::text, %L::date, true)', pg_temp.shop_today()),
  'after the recall Tom sees recalled, the reason (trimmed) and the shop''s date');
select pg_temp.sign_out();

select * from finish();
rollback;
