-- ai, slice (n): ai_hold_query and ai_run_query (modules/ai/SPEC.md, "As the person", "Read-only",
-- "Time and size"). Everything is rolled back. The read-only part comes last: a transaction can
-- turn read-only part way, never back.
--
-- People (the seed): Grand River: Dana (admin) ...0001, Tom (tech) ...0005.
-- Other Shop: Olive (admin) d2...0001.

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
create function pg_temp.hold(uid uuid, q text) returns uuid language plpgsql as $$
declare t uuid;
begin
  execute 'set local role service_role';
  t := public.ai_hold_query(uid, q);
  execute 'reset role';
  return t;
end $$;
create table pg_temp.t (name text primary key, id uuid);
grant all on pg_temp.t to public;

-- ---------------------------------------------------------------- rights

select ok(has_function_privilege('service_role', 'public.ai_hold_query(uuid, text)', 'execute'),
          'ai_hold_query: our side may hold a query');
select ok(not has_function_privilege('authenticated', 'public.ai_hold_query(uuid, text)', 'execute')
          and not has_function_privilege('anon', 'public.ai_hold_query(uuid, text)', 'execute'),
          'ai_hold_query: no app user may hold a query');
select ok(has_function_privilege('authenticated', 'public.ai_run_query(uuid)', 'execute'),
          'ai_run_query: a signed-in person may run their own held query');
select ok(not has_function_privilege('anon', 'public.ai_run_query(uuid)', 'execute')
          and not has_function_privilege('service_role', 'public.ai_run_query(uuid)', 'execute'),
          'ai_run_query: not anonymous, not our side (it runs only as a person)');
select ok(not has_table_privilege('authenticated', 'ai_private.query_tickets', 'select')
          and not has_table_privilege('service_role', 'ai_private.query_tickets', 'select')
          and not has_table_privilege('anon', 'ai_private.query_tickets', 'select'),
          'held queries can''t be read by any API role');
select ok(not has_function_privilege('service_role', 'ai_private.ticket_sql(uuid)', 'execute')
          and not has_function_privilege('anon', 'ai_private.ticket_sql(uuid)', 'execute'),
          'ai_private.ticket_sql: only a signed-in person (their own tickets)');
select ok(not has_schema_privilege('anon', 'ai_private', 'usage')
          and not has_schema_privilege('service_role', 'ai_private', 'usage'),
          'schema ai_private: no use for anon or our side''s API role');
select is((select prosecdef from pg_proc where oid = 'public.ai_run_query(uuid)'::regprocedure), false,
          'ai_run_query runs as the caller (security invoker): their row rules apply');
select ok((select proconfig @> array['statement_timeout=5s'] from pg_proc
           where oid = 'public.ai_run_query(uuid)'::regprocedure),
          'ai_run_query has a 5 second limit');
select is((select provolatile from pg_proc where oid = 'public.ai_run_query(uuid)'::regprocedure), 's'::"char",
          'ai_run_query is stable (the API runs it read-only)');
select is((select version from public.module_versions where module = 'ai'), '0.5.0', 'module_versions: ai 0.5.0 (slice 5.2)');

-- ---------------------------------------------------------------- holding

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$select public.ai_hold_query('d1000000-0000-4000-8000-000000000005', 'select 1')$$,
                 '42501', null, 'Tom can''t hold a query himself');
select pg_temp.sign_out();
select throws_ok($$select pg_temp.hold('d1000000-0000-4000-8000-000000000005', '  ')$$,
                 '22023', 'ai_hold_query: no query.', 'an empty query isn''t held');

insert into pg_temp.t values
  ('tom_jobs',    pg_temp.hold('d1000000-0000-4000-8000-000000000005', 'select count(*) as n from jobs_job_v1')),
  ('tom_money',   pg_temp.hold('d1000000-0000-4000-8000-000000000005', 'select sum(total_cents) as total from money_invoice_v1')),
  ('dana_money',  pg_temp.hold('d1000000-0000-4000-8000-000000000001', 'select sum(total_cents) as total from money_invoice_v1')),
  ('dana_all',    pg_temp.hold('d1000000-0000-4000-8000-000000000001', 'select count(distinct customer_id) as n from money_invoice_v1')),
  ('dana_big',    pg_temp.hold('d1000000-0000-4000-8000-000000000001', 'select 1 as one from jobs_job_v1 a, jobs_job_v1 b')),
  ('dana_write',  pg_temp.hold('d1000000-0000-4000-8000-000000000001', 'select count(*) from (select public.ai_hold_query(''d1000000-0000-4000-8000-000000000001'', ''x'')) s')),
  ('olive_jobs',  pg_temp.hold('d2000000-0000-4000-8000-000000000001', 'select count(*) as n from jobs_job_v1')),
  ('old',         pg_temp.hold('d1000000-0000-4000-8000-000000000001', 'select 1 as one'));
update ai_private.query_tickets set created_at = now() - interval '2 minutes'
  where id = (select id from pg_temp.t where name = 'old');

create table pg_temp.other_jobs as
  select count(*)::text as n from public.jobs where client_id = 'd2000000-0000-4000-8000-000000000000';
grant select on pg_temp.other_jobs to public;
select ok((select count(*) from public.jobs where client_id = 'd1000000-0000-4000-8000-000000000000') > 0
          and (select n from pg_temp.other_jobs)::int > 0, 'both shops have jobs (so the count can tell them apart)');

-- ---------------------------------------------------------------- read-write is refused

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select public.ai_run_query((select id from pg_temp.t where name = 'dana_all'))$$,
                 '25006', 'ai_run_query runs read-only only.', 'in a read-write transaction: refused before it runs');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- read-only from here on
set transaction read only;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is(public.ai_run_query((select id from pg_temp.t where name = 'tom_jobs')) -> 0 ->> 'n',
          (select count(*)::text from public.jobs_job_v1), 'Tom runs his held query and gets what his own screens count');
select is(public.ai_run_query((select id from pg_temp.t where name = 'tom_money')),
          '[{"total": null}]'::jsonb, 'Tom''s invoice total: no money figures (a tech sees no invoices)');
select throws_ok($$select public.ai_run_query((select id from pg_temp.t where name = 'dana_money'))$$,
                 '42501', 'ai_run_query: no such query for this person.', 'Tom can''t run Dana''s held query');
select throws_ok($$select public.ai_run_query(gen_random_uuid())$$,
                 '42501', 'ai_run_query: no such query for this person.', 'an unknown ticket is refused');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select ok((public.ai_run_query((select id from pg_temp.t where name = 'dana_money')) -> 0 ->> 'total')::bigint > 0,
          'Dana''s invoice total: a real figure');
select is((public.ai_run_query((select id from pg_temp.t where name = 'dana_money')) -> 0 ->> 'total')::bigint,
          (select sum(total_cents) from public.money_invoice_v1)::bigint,
          'and it is what her own invoice list adds up to');
select is(jsonb_array_length(public.ai_run_query((select id from pg_temp.t where name = 'dana_big'))), 201,
          'at most 201 rows come back (the service calls 201 "too big")');
select throws_ok($$select public.ai_run_query((select id from pg_temp.t where name = 'dana_write'))$$,
                 '42501', null, 'a held query can''t call our side''s functions (it runs as the person)');
select throws_ok($$select public.ai_run_query((select id from pg_temp.t where name = 'old'))$$,
                 '42501', 'ai_run_query: no such query for this person.', 'a ticket over a minute old is refused');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is(public.ai_run_query((select id from pg_temp.t where name = 'olive_jobs')) -> 0 ->> 'n',
          (select n from pg_temp.other_jobs),
          'Olive''s count is Other Shop''s own jobs, never Grand River''s');
select pg_temp.sign_out();

select * from finish();
rollback;
