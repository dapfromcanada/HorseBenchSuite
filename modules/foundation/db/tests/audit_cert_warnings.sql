-- Audit rows of job_cert_warnings (jobs 0.10.7, outside audit D5): a row names a person's
-- certification problem, so it's read by an admin, people with the certifications permission, and
-- the person it names. The same for audit rows about people's certifications. Techs read no audit
-- rows at all, their own included, as before.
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

create temp table mark as select coalesce(max(id), 0) as id from public.audit_log;
create function pg_temp.add_row(tbl text, act text, old_row jsonb, new_row jsonb) returns void language sql as $$
  insert into public.audit_log (client_id, table_name, row_id, action, changes)
  values (pg_temp.gr(), tbl, null, act, jsonb_build_object('old', old_row, 'new', new_row))
$$;
create function pg_temp.about(who uuid) returns jsonb language sql as $$
  select jsonb_build_object('user_id', who, 'message', 'A named problem.')
$$;
create function pg_temp.reads_new(uid uuid, tbl text) returns bigint language plpgsql as $$
declare n bigint; from_id bigint := (select id from mark);
begin
  perform pg_temp.sign_in(uid);
  select count(*) into n from public.audit_log where table_name = tbl and id > from_id;
  perform pg_temp.sign_out();
  return n;
end $$;
create function pg_temp.tom() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;

select is(public.foundation_audit_rule('job_cert_warnings'), 'certifications', 'job_cert_warnings has the certifications rule');

-- ================================================================ a real row, kept by the trigger

insert into public.job_cert_warnings (client_id, job_id, user_id, source, message)
select pg_temp.gr(), j.id, pg_temp.tom(), 'mark_done', 'Tom can''t do this job.'
from public.jobs j where j.client_id = pg_temp.gr() order by j.id limit 1;
select is((select count(*) from public.audit_log where table_name = 'job_cert_warnings' and id > (select id from mark)),
          1::bigint, 'keeping a warning writes one audit row');
select is(pg_temp.reads_new(pg_temp.dana(), 'job_cert_warnings'), 1::bigint, 'Dana (admin) reads it');
select is(pg_temp.reads_new(pg_temp.priya(), 'job_cert_warnings'), 1::bigint, 'Priya (office, certifications on) reads it');
select pg_temp.switch('certifications', false);
select is(pg_temp.reads_new(pg_temp.priya(), 'job_cert_warnings'), 0::bigint, 'certifications off: Priya doesn''t read Tom''s');
select is(pg_temp.reads_new(pg_temp.tom(), 'job_cert_warnings'), 0::bigint, 'Tom (tech) reads no audit rows, his own included');

-- ================================================================ certifications off: the person named reads theirs

select pg_temp.add_row('job_cert_warnings', 'insert', null, pg_temp.about(pg_temp.priya()));
select is(pg_temp.reads_new(pg_temp.priya(), 'job_cert_warnings'), 1::bigint, 'Priya reads the one that names her');
select pg_temp.add_row('job_cert_warnings', 'delete', pg_temp.about(pg_temp.priya()), null);
select is(pg_temp.reads_new(pg_temp.priya(), 'job_cert_warnings'), 2::bigint, 'and the one that says it was removed');
select pg_temp.add_row('job_cert_warnings', 'insert', null, pg_temp.about(null));
select is(pg_temp.reads_new(pg_temp.priya(), 'job_cert_warnings'), 2::bigint, 'not one that names nobody the app knows');
select pg_temp.add_row('job_cert_warnings', 'update', pg_temp.about(pg_temp.tom()), pg_temp.about(pg_temp.priya()));
select pg_temp.add_row('job_cert_warnings', 'update', pg_temp.about(pg_temp.priya()), pg_temp.about(pg_temp.tom()));
select is(pg_temp.reads_new(pg_temp.priya(), 'job_cert_warnings'), 2::bigint, 'nor a change that also names Tom');

select pg_temp.add_row('person_certifications', 'insert', null, pg_temp.about(pg_temp.priya()));
select pg_temp.add_row('person_certifications', 'insert', null, pg_temp.about(pg_temp.tom()));
select is(pg_temp.reads_new(pg_temp.priya(), 'person_certifications'), 1::bigint,
          'the same for certifications: Priya reads her own, not Tom''s');
select pg_temp.add_row('job_time_entries', 'insert', null, pg_temp.about(pg_temp.priya()));
select pg_temp.switch('see_others_time', false);
select is(pg_temp.reads_new(pg_temp.priya(), 'job_time_entries'), 0::bigint, 'other rules don''t change: time entries still need their permission');

select is(pg_temp.reads_new(pg_temp.dana(), 'job_cert_warnings'), 6::bigint, 'Dana reads them all');
select pg_temp.switch('certifications', true);
select is(pg_temp.reads_new(pg_temp.priya(), 'job_cert_warnings'), 6::bigint, 'certifications on again: Priya does too');
select is(pg_temp.reads_new('d2000000-0000-4000-8000-000000000001', 'job_cert_warnings'), 0::bigint,
          'Olive (Other Shop admin) reads none of Grand River''s');

select * from finish();
rollback;
