-- Overseer, 2026-12-24: Quoted vs actual never shows part of a job's labour. Until a job is done its
-- hours are the sum of its time entries, and jobs shows other people's only with see_others_time.
-- Without it the labour actual, hours and difference are blank. A done job's hours are on the job, which
-- everyone with the row reads, so they still show. Priya (office). Rolled back.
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
create function pg_temp.switch(what text, turned_on boolean) returns void language plpgsql as $$
begin
  delete from public.person_permissions where user_id = 'd1000000-0000-4000-8000-000000000002' and permission = what;
  insert into public.person_permissions (client_id, user_id, permission, is_on)
  values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000002', what, turned_on);
end $$;

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;
create function pg_temp.qva(job text, row_kind text)
returns table (quoted integer, actual integer, cost integer, difference integer, hours numeric) language sql as $$
  select quoted_cents, actual_cents, actual_cost_cents, difference_cents, actual_hours from public.money_quoted_vs_actual_v1
  where job_id = (select id from t where name = job) and kind = row_kind $$;
-- Two jobs quoted $100.00 of labour at $120.00/h: one open, with Marcus's 120 minutes and Priya's 30
-- (2.5 h, $300.00); one done, 90 minutes saved on the job ($180.00).
insert into public.jobs (client_id, customer_id, site_id, job_type_id, description, status, done_on, labour_minutes)
select j.client_id, j.customer_id, j.site_id, j.job_type_id, x.d, x.s, x.done_on, x.m
from (select * from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000' order by number limit 1) j,
     (values ('Hidden time', 'open', null::date, null::integer), ('Done time', 'done', current_date, 90)) x (d, s, done_on, m);
insert into t (name, id) select description, id from public.jobs where description in ('Hidden time', 'Done time');
insert into public.money_quotes (client_id, title, status, style, hourly_rate_cents, job_id)
select 'd1000000-0000-4000-8000-000000000000', name, 'accepted', 'time_and_materials', 12000, id from t;
insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents)
select q.client_id, q.id, 'labour', 'Riggers', 1, 10000 from public.money_quotes q where q.title in ('Hidden time', 'Done time');
insert into public.job_checkouts (id, client_id, job_id, user_id, device_id, work_on, packet)
values (md5('qva-co')::uuid, 'd1000000-0000-4000-8000-000000000000', (select id from t where name = 'Hidden time'),
        'd1000000-0000-4000-8000-000000000003', 'tab-qva', current_date, '{}');
insert into public.job_checkins (id, client_id, checkout_id, outcome)
values (md5('qva-ci')::uuid, 'd1000000-0000-4000-8000-000000000000', md5('qva-co')::uuid, 'applied');
insert into public.job_time_entries (id, client_id, job_id, checkin_id, user_id, work_on, minutes)
values (md5('qva-t1')::uuid, 'd1000000-0000-4000-8000-000000000000', (select id from t where name = 'Hidden time'),
        md5('qva-ci')::uuid, 'd1000000-0000-4000-8000-000000000003', current_date, 120),
       (md5('qva-t2')::uuid, 'd1000000-0000-4000-8000-000000000000', (select id from t where name = 'Hidden time'),
        md5('qva-ci')::uuid, 'd1000000-0000-4000-8000-000000000002', current_date, 30);

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select results_eq($$select quoted, actual, difference, hours from pg_temp.qva('Hidden time', 'labour')$$,
                  $$values (10000, 30000, 20000, 2.5)$$, 'see_others_time on: everyone''s hours');
select pg_temp.sign_out();

select pg_temp.switch('see_others_time', false);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select ok(public.foundation_caller_can('quotes') and not public.foundation_caller_can('see_others_time'),
          'Priya has quotes, not see_others_time');
select is((select sum(minutes)::integer from public.job_time_entries where job_id = (select id from t where name = 'Hidden time')), 30,
          'she reads only her own 30 minutes');
select results_eq($$select quoted, actual, difference, hours from pg_temp.qva('Hidden time', 'labour')$$,
                  $$values (10000, null::integer, null::integer, null::numeric)$$,
                  'see_others_time off: blank, not only her own hours');
select results_eq($$select quoted, actual, difference, hours from pg_temp.qva('Done time', 'labour')$$,
                  $$values (10000, 18000, 8000, 1.5)$$, 'a done job''s hours are on the job: they still show');
select pg_temp.sign_out();

select * from finish();
rollback;
