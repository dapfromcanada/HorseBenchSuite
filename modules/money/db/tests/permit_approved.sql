-- Explore #17 follow-up (Derek, 2026-12-31, "Once approved"; SPEC "Explore fix #17"): on Quoted vs actual
-- a permit's cost counts as actual only once the permit is approved. A needed or applied permit adds
-- nothing: its cost may be only the quoted price. Priya (office) works the permit through jobs' own
-- save, as the Permits tab does. Other Shop: Olive. Rolled back.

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

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;
create function pg_temp.permit_row()
returns table (quoted integer, actual integer, cost integer, difference integer) language sql as $$
  select quoted_cents, actual_cents, actual_cost_cents, difference_cents from public.money_quoted_vs_actual_v1
  where job_id = (select id from t where name = 'job') and kind = 'permit' $$;
create function pg_temp.save_permit(permit text, cost integer, new_status text) returns uuid language sql as $$
  select public.jobs_save_permit((select id from t where name = permit), (select id from t where name = 'job'), permit,
                                 null, null, cost, new_status, null, null, null, null) $$;

-- A job from a quote with $250.00 of permits; Building carries the quoted price, still needed.
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, 'Approved permits', 'open'
from public.jobs j where j.client_id = 'd1000000-0000-4000-8000-000000000000' order by j.number limit 1;
insert into t (name, id) select 'job', id from public.jobs where description = 'Approved permits';
insert into public.money_quotes (client_id, title, status, job_id)
select 'd1000000-0000-4000-8000-000000000000', 'Approved permits', 'accepted', id from t where name = 'job';
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select q.client_id, q.id, 'permit', 'Building', 1, 25000 from public.money_quotes q where q.title = 'Approved permits';

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office
select ok(public.foundation_caller_can('see_cost') and public.foundation_caller_can('quotes') and public.foundation_caller_can('jobs'),
          'Priya has quotes, jobs and see_cost');
insert into t (name, id) select 'Building', public.jobs_save_permit(null, (select id from t where name = 'job'), 'Building',
                                                                    null, null, 25000, 'needed', null, null, null, null);
select results_eq('select * from pg_temp.permit_row()', $$values (25000, 0, 0, -25000)$$,
                  'needed: the permit''s cost adds nothing to the actual');

select pg_temp.save_permit('Building', 25000, 'applied');
select results_eq('select * from pg_temp.permit_row()', $$values (25000, 0, 0, -25000)$$,
                  'applied for: still nothing');

select pg_temp.save_permit('Building', 25000, 'approved');
select results_eq('select * from pg_temp.permit_row()', $$values (25000, 25000, 25000, 0)$$,
                  'approved: its cost is the actual');

select pg_temp.save_permit('Building', 31000, 'approved');
select results_eq('select * from pg_temp.permit_row()', $$values (25000, 31000, 31000, 6000)$$,
                  'the real fee typed after approval changes the actual');

insert into t (name, id) select 'Crane', public.jobs_save_permit(null, (select id from t where name = 'job'), 'Crane',
                                                                 null, null, 1500, 'needed', null, null, null, null);
select results_eq('select * from pg_temp.permit_row()', $$values (25000, 31000, 31000, 6000)$$,
                  'a second permit, only needed, adds nothing to the approved one');

select pg_temp.save_permit('Building', 31000, 'applied');
select results_eq('select * from pg_temp.permit_row()', $$values (25000, 0, 0, -25000)$$,
                  'put back to applied: its cost no longer counts');
select pg_temp.save_permit('Building', 31000, 'approved');
select pg_temp.sign_out();

-- Another business sees none of it.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, Other Shop
select is((select count(*)::integer from public.money_quoted_vs_actual_v1 where job_id = (select id from t where name = 'job')), 0,
          'Other Shop sees no row of Grand River''s job');
select pg_temp.sign_out();

select * from finish();
rollback;
