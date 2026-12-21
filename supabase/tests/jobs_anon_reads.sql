-- Slice 5.4 bug (shell's report, 2026-12-21): someone not signed in reading permits or documents got
-- "permission denied for function jobs_caller_sees_work_order" instead of no rows, which stopped
-- foundation's isolation test. Needs the seed's planning rows (shell, 223c335), so the read rules
-- really run on rows. Each table and the warnings view: 0 rows for an anonymous caller, no error.
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

select ok((select count(*) from public.job_permits) > 0, 'the seed has permits');
select ok((select count(*) from public.job_permit_work_orders) > 0, 'and permit work orders');
select ok((select count(*) from public.work_order_documents) > 0, 'and documents');

set local role anon;
select lives_ok($$ select count(*) from public.job_permits $$, 'anonymous: reading permits is no error');
select is((select count(*) from public.job_permits), 0::bigint, 'anonymous: no permits');
select lives_ok($$ select count(*) from public.job_permit_work_orders $$, 'anonymous: reading permit work orders is no error');
select is((select count(*) from public.job_permit_work_orders), 0::bigint, 'anonymous: no permit work orders');
select lives_ok($$ select count(*) from public.work_order_documents $$, 'anonymous: reading documents is no error');
select is((select count(*) from public.work_order_documents), 0::bigint, 'anonymous: no documents');
select lives_ok($$ select count(*) from public.work_order_waits_for $$, 'anonymous: reading waits-for is no error');
select is((select count(*) from public.work_order_waits_for), 0::bigint, 'anonymous: no waits-for');
select lives_ok($$ select count(*) from public.work_order_vendor_costs $$, 'anonymous: reading vendor costs is no error');
select is((select count(*) from public.work_order_vendor_costs), 0::bigint, 'anonymous: no vendor costs');
reset role;

select * from finish();
rollback;
