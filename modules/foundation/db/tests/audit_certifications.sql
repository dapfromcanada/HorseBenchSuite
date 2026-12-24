-- Audit rows about a person's certifications need the certifications permission (Derek 2026-12-24,
-- outside audit D5: they are personal, "HR and boss"; people's request). And jobs' permit costs
-- (audit D6), a table of its own from jobs 0.10.5, have their rule before that table is merged.
--
-- Uses the seed (Grand River: Dana admin, Priya office, Tom tech; Other Shop: Olive admin).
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
create function pg_temp.gr() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000000'::uuid $$;
create function pg_temp.dana() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.reads(uid uuid, tbl text) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.sign_in(uid);
  select count(*) into n from public.audit_log where table_name = tbl;
  perform pg_temp.sign_out();
  return n;
end $$;
create function pg_temp.there(tbl text) returns bigint language sql as $$
  select count(*) from public.audit_log where client_id = pg_temp.gr() and table_name = tbl
$$;
create function pg_temp.switch(perm text, is_on boolean) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(pg_temp.dana());
  perform public.foundation_set_person_permission(pg_temp.priya(), perm, is_on);
  perform pg_temp.sign_out();
end $$;

-- ================================================================ certifications

select cmp_ok(pg_temp.there('person_certifications'), '>', 0::bigint, 'Grand River has audit rows about certifications');
select is(pg_temp.reads(pg_temp.priya(), 'person_certifications'), pg_temp.there('person_certifications'),
          'Priya (office, the default: on) reads them');
select pg_temp.switch('certifications', false);
select is(pg_temp.reads(pg_temp.priya(), 'person_certifications'), 0::bigint, 'certifications off: Priya reads none');
select is(pg_temp.reads(pg_temp.priya(), 'certification_kinds'), pg_temp.there('certification_kinds'),
          'but still the kinds of certification, which name nobody');
select is(pg_temp.reads(pg_temp.priya(), 'work_order_certifications'), pg_temp.there('work_order_certifications'),
          'and what a work order needs');
select is(pg_temp.reads(pg_temp.dana(), 'person_certifications'), pg_temp.there('person_certifications'),
          'Dana (admin) reads them all');
select pg_temp.switch('certifications', true);
select is(pg_temp.reads(pg_temp.priya(), 'person_certifications'), pg_temp.there('person_certifications'),
          'certifications on again: Priya reads them again');
select is(pg_temp.reads('d1000000-0000-4000-8000-000000000005', 'person_certifications'), 0::bigint,
          'Tom (tech) reads no audit rows');
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from public.audit_log where client_id = pg_temp.gr()), 0::bigint,
          'Olive (Other Shop admin) reads none of Grand River''s');
select pg_temp.sign_out();

-- ================================================================ permit costs: see_cost, and jobs or schedule

create temp table before as select coalesce(max(id), 0) as id from public.audit_log;
insert into public.audit_log (client_id, table_name, row_id, action, changes)
values (pg_temp.gr(), 'job_permit_costs', null, 'insert', '{"old": null, "new": {"permit_id": "x", "cost_cents": 18500}}');
create function pg_temp.reads_new(uid uuid) returns bigint language plpgsql as $$
declare n bigint; mark bigint := (select id from before);
begin
  perform pg_temp.sign_in(uid);
  select count(*) into n from public.audit_log where table_name = 'job_permit_costs' and id > mark;
  perform pg_temp.sign_out();
  return n;
end $$;
select is(pg_temp.reads_new(pg_temp.priya()), 1::bigint, 'Priya (office, the defaults) reads a permit cost''s audit row');
select pg_temp.switch('see_cost', false);
select is(pg_temp.reads_new(pg_temp.priya()), 0::bigint, 'see_cost off: she doesn''t');
select pg_temp.switch('see_cost', null);
select pg_temp.switch('jobs', false);
select pg_temp.switch('schedule', false);
select is(pg_temp.reads_new(pg_temp.priya()), 0::bigint, 'jobs and schedule off: she doesn''t, as on the permit');
select is(pg_temp.reads_new(pg_temp.dana()), 1::bigint, 'Dana does');

select * from finish();
rollback;