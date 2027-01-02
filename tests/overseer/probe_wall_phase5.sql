-- Overseer's kept probe of the wall at the end of Phases 4 and 5 (outside audit 2026-12-24, D12):
-- the catalog sweep (every table walled, views, definer functions, what anon and app users can
-- reach) and the row sweep (every table and view, as each fake-shop caller, shows 0 rows of the
-- other business). Built from the auditor's p1, p2 and p3, 2026-12-26.
-- Where main has a known, allowed exception it is listed by name below with the reason, so a NEW
-- exception fails. Run on a fresh seed, on a test slot. Everything rolls back.
\set ON_ERROR_STOP off
\pset tuples_only on
\pset format unaligned
begin;

create temp table probe_result (n serial, check_name text, ok boolean, detail text);
grant all on probe_result to authenticated, anon;
grant usage on sequence probe_result_n_seq to authenticated, anon;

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
create or replace function pg_temp.expect_some(label text, sql text) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got > 0, format('got %s, want > 0', got));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
-- Like expect_rows(…, 0), but the detail names what was found (the query returns text rows).
create or replace function pg_temp.expect_none_named(label text, sql text) returns void language plpgsql as $$
declare got text[];
begin
  begin
    execute format('select array(%s)', sql) into got;
    insert into probe_result (check_name, ok, detail)
      values (label, cardinality(got) = 0, case when cardinality(got) = 0 then 'none' else 'found: ' || array_to_string(got, ', ') end);
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
end $$;
create or replace function pg_temp.as_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
end $$;
create or replace function pg_temp.as_agent(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated',
                     'app_metadata', json_build_object('hbs_agent', true))::text, true);
end $$;

-- People (seed): GR = Grand River d1..00, OS = Other Shop d2..00.
--   Dana d1..01 admin, Priya d1..02 office, Tom d1..05 tech; Olive d2..01 admin, Otto d2..02 tech.

-- ================================================================== 1. catalog sweep (as postgres)

select pg_temp.expect_some('Catalog: public has tables', $q$
  select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r', 'p')$q$);
select pg_temp.expect_none_named('Catalog: every public table has row rules on and forced', $q$
  select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p') and not (c.relrowsecurity and c.relforcerowsecurity) order by 1$q$);
select pg_temp.expect_none_named('Catalog: every table with client_id has 4+ policies and the client_id guard trigger', $q$
  select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r'
    and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
    and ((select count(*) from pg_policy p where p.polrelid = c.oid) < 4
         or not exists (select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid
                        where t.tgrelid = c.oid and p.proname = 'foundation_client_id_guard'))
  order by 1$q$);
-- Allowed on main 2026-12-26: tables with no client_id. Shared lists everyone reads (modules,
-- module_versions, plans, roles, setup_steps), clients itself (its own id is the client), and two
-- ai tables with no policy and no app grant at all (ai_catalog, ai_model_prices).
select pg_temp.expect_none_named('Catalog: no NEW public table without client_id (8 known)', $q$
  select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r'
    and not exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
    and c.relname not in ('ai_catalog', 'ai_model_prices', 'clients', 'module_versions', 'modules', 'plans', 'roles', 'setup_steps')
  order by 1$q$);
select pg_temp.expect_none_named('Catalog: the two closed ai tables stay closed (no policy, no app select)', $q$
  select c.relname::text from pg_class c
  where c.oid in ('public.ai_catalog'::regclass, 'public.ai_model_prices'::regclass)
    and (exists (select 1 from pg_policy p where p.polrelid = c.oid)
         or has_table_privilege('authenticated', c.oid, 'select') or has_table_privilege('anon', c.oid, 'select'))$q$);
-- Allowed on main 2026-12-26: four owner views that hide columns (costs, prices, names) and must
-- keep security_barrier; every other view runs as the caller. Added 2026-12-31 (slice 6.2): stations'
-- three views run as their owner to hide a person's certification reasons from people who may not see
-- them; foundation's view_isolation.sql proves each shows only the caller's own shop. Added 2027-01-01
-- (audit E1): manufacturing's mfg_order_steps_v1 runs as its owner to hide which certification a
-- step's person lacks; it is pinned to the caller's shop and to Manufacturing on (view_isolation.sql).
select pg_temp.expect_none_named('Catalog: every public view is security_invoker (8 known owner views)', $q$
  select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('v', 'm')
    and not coalesce('security_invoker=true' = any (c.reloptions) or 'security_invoker=on' = any (c.reloptions), false)
    and c.relname not in ('foundation_person_name_v1', 'inventory_item_v1', 'inventory_job_parts_v1', 'inventory_move_v1',
                          'stations_live_v1', 'stations_scans_v1', 'stations_work_order_scans_v1', 'mfg_order_steps_v1')
  order by 1$q$);
select pg_temp.expect_none_named('Catalog: the 8 owner views keep security_barrier', $q$
  select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relname in ('foundation_person_name_v1', 'inventory_item_v1', 'inventory_job_parts_v1', 'inventory_move_v1',
                          'stations_live_v1', 'stations_scans_v1', 'stations_work_order_scans_v1', 'mfg_order_steps_v1')
    and not coalesce('security_barrier=true' = any (c.reloptions) or 'security_barrier=on' = any (c.reloptions), false)$q$);
select pg_temp.expect_some('Catalog: there are definer functions to check', $q$
  select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public', 'ai_private') and p.prosecdef$q$);
select pg_temp.expect_none_named('Catalog: every definer function has an empty search_path', $q$
  select n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'ai_private') and p.prosecdef
    and not ('search_path=""' = any (coalesce(p.proconfig, '{}')) or 'search_path=' = any (coalesce(p.proconfig, '{}')))
  order by 1$q$);
-- Allowed on main 2026-12-26: 13 definer functions anon may call. Each answers about the caller
-- (false, null or nothing for anon), or refuses inside (the menu functions; probe_prices_menu
-- proves anon is refused); directory_lookup is the sign-in screen's lookup. Added 2026-12-31 (slice 6.2):
-- stations_scan, a scan point's one call with only its device key; it checks the key and rate limit
-- and adds one scans row through foundation's narrow opening (foundation SPEC, slice 6.2).
select pg_temp.expect_none_named('Catalog: anon executes no NEW definer function (14 known)', $q$
  select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'ai_private') and p.prosecdef and has_function_privilege('anon', p.oid, 'execute')
    and p.proname not in ('ai_check_ask', 'ai_my_usage', 'ai_usage_by_person', 'directory_lookup', 'foundation_caller_is_admin',
                          'foundation_caller_is_office', 'foundation_current_client_id', 'foundation_current_role',
                          'foundation_person_menu', 'foundation_reset_person_menu', 'foundation_set_person_menu',
                          'money_caller_is_office', 'people_caller_is_solo_admin', 'stations_scan')
  order by 1$q$);
-- Allowed on main 2026-12-26: anon holds Supabase's default select grant on the walled tables (the
-- forced row rules stop it; the row sweep below proves anon sees 0 rows there), but of the views
-- only foundation_permissions (the shared permission list).
select pg_temp.expect_none_named('Catalog: anon may select no public view but foundation_permissions', $q$
  select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('v', 'm') and has_table_privilege('anon', c.oid, 'select')
    and c.relname <> 'foundation_permissions' order by 1$q$);
select pg_temp.expect_none_named('Catalog: anon may select no table without row rules', $q$
  select c.relname::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind in ('r', 'p') and has_table_privilege('anon', c.oid, 'select')
    and not (c.relrowsecurity and c.relforcerowsecurity) order by 1$q$);
-- Allowed on main 2026-12-26: outside public, app users reach only Supabase's own relations
-- (storage, realtime, supabase_functions, pg_stat_statements). Nothing of ai_private, directory,
-- auth or vault.
select pg_temp.expect_none_named('Catalog: app users read no NEW relation outside public (15 Supabase ones known)', $q$
  select distinct n.nspname || '.' || c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
  cross join (values ('anon'), ('authenticated')) r (role)
  where n.nspname not in ('public', 'pg_catalog', 'information_schema') and n.nspname not like 'pg\_%'
    and c.relkind in ('r', 'v', 'm', 'p') and has_schema_privilege(r.role, n.oid, 'usage') and has_table_privilege(r.role, c.oid, 'select')
    and n.nspname || '.' || c.relname not in (
      'extensions.pg_stat_statements', 'extensions.pg_stat_statements_info', 'realtime.messages', 'realtime.subscription',
      'storage.buckets', 'storage.buckets_analytics', 'storage.buckets_vectors', 'storage.iceberg_namespaces',
      'storage.iceberg_tables', 'storage.objects', 'storage.s3_multipart_uploads', 'storage.s3_multipart_uploads_parts',
      'storage.vector_indexes', 'supabase_functions.hooks', 'supabase_functions.migrations')
  order by 1$q$);
select pg_temp.expect_rows('Catalog: storage.objects keeps row rules on', $q$
  select count(*) from pg_class where oid = 'storage.objects'::regclass and relrowsecurity$q$, 1);
select pg_temp.expect_none_named('Catalog: no storage bucket is public', $q$
  select id::text from storage.buckets where public order by 1$q$);

-- ================================================================== 2. row sweep

-- Every id of each business: client ids plus the uuid id of every row of every client_id table.
create temp table gr_ids (id uuid primary key);
create temp table os_ids (id uuid primary key);
grant select on gr_ids, os_ids to authenticated, anon;
do $$
declare r record;
begin
  insert into gr_ids values ('d1000000-0000-4000-8000-000000000000');
  insert into os_ids values ('d2000000-0000-4000-8000-000000000000');
  for r in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r'
             and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
             and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'id' and a.atttypid = 'uuid'::regtype and not a.attisdropped) loop
    execute format('insert into gr_ids select id from public.%I where client_id = %L on conflict do nothing', r.relname, 'd1000000-0000-4000-8000-000000000000');
    execute format('insert into os_ids select id from public.%I where client_id = %L on conflict do nothing', r.relname, 'd2000000-0000-4000-8000-000000000000');
  end loop;
end $$;
select pg_temp.expect_some('Sweep setup: Grand River ids collected', $q$select count(*) from gr_ids$q$);
select pg_temp.expect_some('Sweep setup: Other Shop ids collected', $q$select count(*) from os_ids$q$);

create temp table sweep (who text, rel text, rows_seen bigint, other bigint, err text);
grant all on sweep to authenticated, anon;
-- Every public table and view, plus storage.objects: rows seen, and rows naming any id of the other
-- business anywhere in the row.
create or replace function pg_temp.sweep(who text, other text) returns void language plpgsql as $f$
declare r record; n bigint; m bigint;
begin
  for r in select format('%I.%I', n.nspname, c.relname) as q, c.relname::text as rel
           from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where (n.nspname = 'public' and c.relkind in ('r', 'v', 'm')) or c.oid = 'storage.objects'::regclass order by 2 loop
    begin
      execute format($q$select count(*), count(*) filter (where exists (
                 select 1 from regexp_matches(to_jsonb(t)::text, '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', 'g') x
                 join %I o on o.id = x[1]::uuid)) from %s t$q$, other, r.q) into n, m;
      insert into sweep values (who, r.rel, n, m, null);
    exception when insufficient_privilege then
      insert into sweep values (who, r.rel, null, null, 'denied');
    when others then
      insert into sweep values (who, r.rel, null, null, sqlerrm);
    end;
  end loop;
end $f$;
grant execute on all functions in schema pg_temp to authenticated, anon;

select pg_temp.as_anon();
set local role anon; select pg_temp.sweep('anon', 'gr_ids'); reset role;
select pg_temp.as_user('99999999-0000-4000-8000-000000000001');
set local role authenticated; select pg_temp.sweep('no account', 'gr_ids'); reset role;
select pg_temp.as_user('d2000000-0000-4000-8000-000000000001');
set local role authenticated; select pg_temp.sweep('Olive', 'gr_ids'); reset role;
select pg_temp.as_user('d2000000-0000-4000-8000-000000000002');
set local role authenticated; select pg_temp.sweep('Otto', 'gr_ids'); reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000005');
set local role authenticated; select pg_temp.sweep('Tom', 'os_ids'); reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000002');
set local role authenticated; select pg_temp.sweep('Priya', 'os_ids'); reset role;
select pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
set local role authenticated; select pg_temp.sweep('Dana', 'os_ids'); reset role;
select pg_temp.as_agent('d1000000-0000-4000-8000-000000000001');
set local role authenticated; select pg_temp.sweep('Dana agent', 'os_ids'); reset role;
select pg_temp.as_anon();

-- The sweep covered every relation for every caller, with no surprise errors.
select pg_temp.expect_rows('Sweep: 8 callers swept', $q$select count(distinct who) from sweep$q$, 8);
select pg_temp.expect_rows('Sweep: every caller tried every public table and view',
  format($q$select count(*) from (select who from sweep group by who having count(*) <> %s) x$q$,
         (select count(*) + 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r', 'v', 'm'))), 0);
select pg_temp.expect_none_named('Sweep: every relation answered or said denied (no other trouble)', $q$
  select who || ' ' || rel || ': ' || err from sweep where err is not null and err <> 'denied' order by 1$q$);

-- The finding the wall exists for: 0 rows of the other business, for every caller.
select pg_temp.expect_none_named('Sweep: anon sees 0 rows of Grand River', $q$select rel || ' ' || other from sweep where who = 'anon' and other > 0$q$);
select pg_temp.expect_none_named('Sweep: a signed-in stranger (no account) sees 0 rows of Grand River', $q$select rel || ' ' || other from sweep where who = 'no account' and other > 0$q$);
select pg_temp.expect_none_named('Sweep: Olive (Other Shop admin) sees 0 rows of Grand River', $q$select rel || ' ' || other from sweep where who = 'Olive' and other > 0$q$);
select pg_temp.expect_none_named('Sweep: Otto (Other Shop tech) sees 0 rows of Grand River', $q$select rel || ' ' || other from sweep where who = 'Otto' and other > 0$q$);
select pg_temp.expect_none_named('Sweep: Tom (GR tech) sees 0 rows of Other Shop', $q$select rel || ' ' || other from sweep where who = 'Tom' and other > 0$q$);
select pg_temp.expect_none_named('Sweep: Priya (GR office) sees 0 rows of Other Shop', $q$select rel || ' ' || other from sweep where who = 'Priya' and other > 0$q$);
select pg_temp.expect_none_named('Sweep: Dana (GR admin) sees 0 rows of Other Shop', $q$select rel || ' ' || other from sweep where who = 'Dana' and other > 0$q$);
select pg_temp.expect_none_named('Sweep: Dana''s agent token sees 0 rows of Other Shop', $q$select rel || ' ' || other from sweep where who = 'Dana agent' and other > 0$q$);

-- Not empty by accident: the shop people do see their own rows.
select pg_temp.expect_some('Sweep: Olive sees Other Shop rows', $q$select coalesce(sum(rows_seen), 0) from sweep where who = 'Olive' and rel in ('jobs', 'users', 'customers')$q$);
select pg_temp.expect_some('Sweep: Otto sees Other Shop rows', $q$select coalesce(sum(rows_seen), 0) from sweep where who = 'Otto' and rel in ('jobs', 'users')$q$);
select pg_temp.expect_some('Sweep: Tom sees Grand River rows', $q$select coalesce(sum(rows_seen), 0) from sweep where who = 'Tom' and rel in ('jobs', 'users')$q$);
select pg_temp.expect_some('Sweep: Priya sees Grand River rows', $q$select coalesce(sum(rows_seen), 0) from sweep where who = 'Priya' and rel in ('jobs', 'audit_log', 'money_invoices')$q$);
select pg_temp.expect_some('Sweep: Dana sees Grand River rows', $q$select coalesce(sum(rows_seen), 0) from sweep where who = 'Dana' and rel in ('jobs', 'audit_log', 'money_invoices')$q$);

-- Allowed on main 2026-12-26: anon and a stranger see only the shared lists.
select pg_temp.expect_none_named('Sweep: anon and a stranger see rows only in the 6 shared lists', $q$
  select who || ' ' || rel || ' ' || rows_seen from sweep
  where who in ('anon', 'no account') and rows_seen > 0
    and rel not in ('foundation_permissions', 'module_versions', 'modules', 'plans', 'roles', 'setup_steps') order by 1$q$);

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;
