-- Overseer's own probes of slice (g): jobs. Everything rolls back.
\set ON_ERROR_STOP off
\pset tuples_only on
begin;

create temp table probe_result (n serial, check_name text, ok boolean, detail text);
grant all on probe_result to authenticated, anon;
grant usage on sequence probe_result_n_seq to authenticated, anon;

create or replace function pg_temp.expect_refused(label text, sql text) returns void language plpgsql as $$
begin
  begin
    execute sql;
    insert into probe_result (check_name, ok, detail) values (label, false, 'NOT refused');
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, true, sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_rows(label text, sql text, want bigint) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got = want, format('got %s, want %s', got, want));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_text(label text, sql text, want text) returns void language plpgsql as $$
declare got text;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got is not distinct from want, format('got %s | want %s', got, want));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_none(label text, sql text) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got = 0, format('got %s rows', got));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, true, 'refused: ' || sqlerrm);
  end;
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- ---- As Priya (office, Grand River) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_rows('Grand River open jobs total 20 (3+2+9+3+3)', $q$select sum(open_jobs) from public.customers_open_jobs_v1$q$, 20);
select pg_temp.expect_rows('Cambridge Conveyor has 9 open jobs', $q$select open_jobs from public.customers_open_jobs_v1 v join public.customers c on c.id=v.customer_id where c.name='Cambridge Conveyor Co.'$q$, 9);
select pg_temp.expect_rows('View count equals open+scheduled+out in jobs', $q$select (select sum(open_jobs) from public.customers_open_jobs_v1) - (select count(*) from public.jobs where status in ('open','scheduled','checked_out'))$q$, 0);
select pg_temp.expect_rows('No Other Shop customer in open-jobs view', $q$select count(*) from public.customers_open_jobs_v1 v where v.customer_id in (select id from public.customers where client_id<>'d1000000-0000-4000-8000-000000000000')$q$, 0);
-- Cancel an open job: the count drops by one.
select public.jobs_cancel((select j.id from public.jobs j join public.customers c on c.id=j.customer_id where c.name='Cambridge Conveyor Co.' and j.status='open' limit 1), 'probe');
select pg_temp.expect_rows('Cancelling one Cambridge job drops it to 8', $q$select open_jobs from public.customers_open_jobs_v1 v join public.customers c on c.id=v.customer_id where c.name='Cambridge Conveyor Co.'$q$, 8);
reset role;

-- ---- As Olive (owner, Other Shop) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d2000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select pg_temp.expect_rows('Other Shop sees only its own open jobs (2)', $q$select coalesce(sum(open_jobs),0) from public.customers_open_jobs_v1$q$, 2);
reset role;

-- ---- Anonymous ----
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.expect_none('Anonymous sees no open-jobs rows', $q$select count(*) from public.customers_open_jobs_v1$q$);
reset role;

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;