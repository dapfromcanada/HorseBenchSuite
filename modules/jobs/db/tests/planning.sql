-- Phase 5 slice 5.4 (Derek approved 2026-12-21; oversight/SPEC_DRAFT_5_4_planning.md and jobs
-- SPEC "Slice 5.4"): work order kind, waits-for, permits, documents and the warnings view.
-- Who changes them ('jobs', standing in for plan_work_orders), outside and client work never on a
-- tablet and with no time, waits-for refusals (another job, itself, loops), the warnings (waits-for,
-- permit, certification) and that they go away when fixed, who reads permits and documents (a
-- tech: only work orders they're on), the bucket, the packet, and the wall between businesses.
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

-- Grand River: Dana admin, Priya office, Marcus, Aaron, Jordan techs. Other Shop: Olive owner.
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.aaron() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v jsonb);
grant select, insert, update on t_vals to public;
create function pg_temp.keep(k text, v jsonb) returns void language sql as $$
  insert into t_vals values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.got(k text) returns jsonb language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.job() returns uuid language sql as $$ select (v->>0)::uuid from t_vals where k = 'job' $$;
create function pg_temp.other_job() returns uuid language sql as $$ select (v->>0)::uuid from t_vals where k = 'other_job' $$;
create function pg_temp.wo(n integer) returns uuid language sql as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.job() and w.number = n $$;
create function pg_temp.warns(n integer) returns text[] language sql as $$
  select coalesce(array_agg(x.message order by x.position), '{}') from public.jobs_work_order_warnings_v1 x
  where x.work_order_id = pg_temp.wo(n) and x.kind <> 'vendor' $$;  -- vendor warnings: vendors.sql (part 2)

-- ---------------------------------------------------------------- every existing work order is ours

-- The 5.4 seed's planning jobs (Grand River 1347, Other Shop 1005) have outside work on purpose.
select is((select count(*) from public.work_orders where kind <> 'ours' and job_id not in (select j.id from public.jobs j where (j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347) or (j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.number = 1005))), 0::bigint,
          'kind: every work order that existed is ours');
select is((select count(*) from public.work_order_v1 where kind is distinct from 'ours' and job_id not in (select j.id from public.jobs j where (j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1347) or (j.client_id = 'd2000000-0000-4000-8000-000000000000' and j.number = 1005))), 0::bigint,
          'kind: work_order_v1 shows it, ours for all');
select is((select version from public.module_versions where module = 'jobs'), '0.10.13', 'version: jobs 0.10.13 (second exploratory pass)');

-- ---------------------------------------------------------------- the job (Priya)
-- "Move the grinder": WO 1 outside (in 5 days), WO 2 outside, WO 3 client, WO 4 ours (Aaron
-- supervises, Jordan crew, needs Welding, today), WO 5 ours (open).

select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Move the grinder, planning check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', jsonb_build_array(j.id) from j;
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Another job' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'other_job', jsonb_build_array(j.id) from j;
select pg_temp.sign_out();
select pg_temp.keep('their_wo', to_jsonb((select w.id from public.work_orders w where w.client_id = 'd2000000-0000-4000-8000-000000000000' limit 1)));
select pg_temp.sign_in(pg_temp.priya());

select public.jobs_save_work_order(pg_temp.wo(1), pg_temp.job(), 'Cut, dig out, pour slab', pg_temp.shop_today() + 5,
                                   null, null, null, '{}');
select public.jobs_save_work_order(null, pg_temp.job(), 'Inspect slab', pg_temp.shop_today() + 6, null, null, null, '{}');
select public.jobs_save_work_order(null, pg_temp.job(), 'Disconnect power', pg_temp.shop_today(), null, null, null, '{}');
select public.jobs_save_work_order(null, pg_temp.job(), 'Rig and move', pg_temp.shop_today(), '07:00', 240, null,
                                   array(select id from public.people_certification_kind_v1 where name = 'Welding'));
select public.jobs_save_work_order(null, pg_temp.job(), 'Set and level', null, null, null, null, '{}');
select public.scheduling_set_supervisor(pg_temp.wo(4), pg_temp.aaron());
select public.scheduling_add_crew(pg_temp.wo(4), pg_temp.jordan());
select pg_temp.keep('wo4_cert', to_jsonb(public.scheduling_work_order_warnings(pg_temp.wo(4))));

-- ---------------------------------------------------------------- kind

select lives_ok(format('select public.jobs_set_work_order_kind(%L, %L)', pg_temp.wo(1), 'outside'),
                'kind: the office makes WO 1 outside');
select lives_ok(format('select public.jobs_set_work_order_kind(%L, %L)', pg_temp.wo(2), 'outside'), 'kind: WO 2 outside');
select lives_ok(format('select public.jobs_set_work_order_kind(%L, %L)', pg_temp.wo(3), 'client'), 'kind: WO 3 client');
select is((select array_agg(kind order by number) from public.work_order_v1 where job_id = pg_temp.job()),
          array['outside', 'outside', 'client', 'ours', 'ours'], 'kind: the five kinds, in work_order_v1');
select throws_ok(format('select public.jobs_set_work_order_kind(%L, %L)', pg_temp.wo(5), 'theirs'),
                 '23514', 'Pick ours, outside or client.', 'kind: only the three');
select throws_ok(format('select public.jobs_set_work_order_kind(%L, %L)', pg_temp.wo(4), 'outside'),
                 '23514', 'Take the crew off this work order first.', 'kind: an ours work order with people on it stays ours');
select is((select kind from public.work_orders where id = pg_temp.wo(4)), 'ours', 'kind: and it is still ours');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.jordan());
select throws_ok(format('select public.jobs_set_work_order_kind(%L, %L)', pg_temp.wo(5), 'client'),
                 '42501', null, 'kind: a tech can''t change it');
select pg_temp.sign_out();

-- Outside and client work never goes on a tablet and has no time lines (the rule under both
-- check-out functions; checked here at the table, as our side).
select throws_ok(format($q$insert into public.job_checkouts (client_id, job_id, work_order_id, user_id, device_id, work_on, packet)
                          values ('d1000000-0000-4000-8000-000000000000', %L, %L, %L, 'tablet-x', %L, '{}')$q$,
                        pg_temp.job(), pg_temp.wo(2), pg_temp.aaron(), pg_temp.shop_today()),
                 '23514', 'Outside and client work orders aren''t done on our tablets. Mark it done here.',
                 'outside: never taken out on a tablet');
select throws_ok(format($q$insert into public.job_time_entries (id, client_id, job_id, checkin_id, user_id, work_on, minutes, work_order_id)
                          values (gen_random_uuid(), 'd1000000-0000-4000-8000-000000000000', %L, gen_random_uuid(), %L, %L, 30, %L)$q$,
                        pg_temp.job(), pg_temp.aaron(), pg_temp.shop_today(), pg_temp.wo(3)),
                 '23514', 'Outside and client work orders aren''t done on our tablets. Mark it done here.',
                 'client: no time lines');

-- ---------------------------------------------------------------- waits-for

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.jobs_set_waits_for(%L, array[%L]::uuid[])', pg_temp.wo(2), pg_temp.wo(1)),
                'waits-for: WO 2 waits for WO 1');
select lives_ok(format('select public.jobs_set_waits_for(%L, array[%L, %L]::uuid[])', pg_temp.wo(4), pg_temp.wo(2), pg_temp.wo(3)),
                'waits-for: WO 4 waits for WO 2 and WO 3');
select lives_ok(format('select public.jobs_set_waits_for(%L, array[%L]::uuid[])', pg_temp.wo(5), pg_temp.wo(4)),
                'waits-for: WO 5 waits for WO 4');
select throws_ok(format('select public.jobs_set_waits_for(%L, array[%L]::uuid[])', pg_temp.wo(5), pg_temp.wo(5)),
                 '23514', 'A work order can''t wait for itself.', 'waits-for: not itself');
select throws_ok(format('select public.jobs_set_waits_for(%L, array[%L]::uuid[])', pg_temp.wo(2), pg_temp.wo(4)),
                 '23514', 'WO 4 already waits for WO 2, so WO 2 can''t wait for WO 4.', 'waits-for: no loop of two');
select throws_ok(format('select public.jobs_set_waits_for(%L, array[%L]::uuid[])', pg_temp.wo(1), pg_temp.wo(5)),
                 '23514', 'WO 5 already waits for WO 1, so WO 1 can''t wait for WO 5.', 'waits-for: no loop through others');
select throws_ok(format('select public.jobs_set_waits_for(%L, array[%L]::uuid[])', pg_temp.wo(5),
                        (select w.id from public.work_orders w where w.job_id = pg_temp.other_job() and w.number = 1)),
                 '23514', 'A work order can only wait for work orders of the same job.', 'waits-for: same job only');
select throws_ok(format('insert into public.work_order_waits_for (work_order_id, waits_for_id) values (%L, %L)', pg_temp.wo(2), pg_temp.wo(1)),
                 '23505', 'WO 2 already waits for WO 1.', 'waits-for: once each');
select throws_ok(format('select public.jobs_set_waits_for(%L, array[%L]::uuid[])', pg_temp.wo(5), pg_temp.got('their_wo')->>0),
                 '42501', 'This record belongs to another business.', 'waits-for: not another business''s work order');
select is((select array_agg(b.number order by a.number, b.number) from public.work_order_waits_for f
           join public.work_orders a on a.id = f.work_order_id join public.work_orders b on b.id = f.waits_for_id
           where a.job_id = pg_temp.job()),
          array[1, 2, 3, 4], 'waits-for: the list is as set, nothing from the refusals');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.jordan());
select throws_ok(format('select public.jobs_set_waits_for(%L, %L::uuid[])', pg_temp.wo(5), '{}'),
                 '42501', null, 'waits-for: a tech can''t change it');
select is((select count(*) from public.work_order_waits_for f join public.work_orders w on w.id = f.work_order_id
           where w.job_id = pg_temp.job()), 4::bigint, 'waits-for: everyone in the shop reads it');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- permits

select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format($q$select public.jobs_save_permit(null, %L, '  ', null, null, null, 'needed', null, null, null, null)$q$, pg_temp.job()),
                 '23514', 'Add what kind of permit this is.', 'permit: a kind');
select throws_ok(format($q$select public.jobs_save_permit(null, %L, 'Building permit', null, null, -1, 'needed', null, null, null, null)$q$, pg_temp.job()),
                 '23514', 'The cost can''t be less than 0.', 'permit: cost not below 0');
select throws_ok(format($q$select public.jobs_save_permit(null, %L, 'Building permit', null, null, null, 'maybe', null, null, null, null)$q$, pg_temp.job()),
                 '23514', 'Pick needed, applied or approved.', 'permit: a status of three');
select throws_ok(format($q$select public.jobs_save_permit(null, %L, 'Building permit', null, null, null, 'approved', %L, %L, null, null)$q$,
                        pg_temp.job(), pg_temp.shop_today(), pg_temp.shop_today() - 1),
                 '23514', 'The permit''s end date can''t be before its start date.', 'permit: end not before start');
select throws_ok(format($q$select public.jobs_save_permit(null, %L, 'Building permit', null, null, null, 'needed', null, null, null, array[%L]::uuid[])$q$,
                        pg_temp.job(), (select w.id from public.work_orders w where w.job_id = pg_temp.other_job() and w.number = 1)),
                 '23514', 'That work order isn''t on this permit''s job.', 'permit: only its own job''s work orders');
select pg_temp.keep('permit', to_jsonb(public.jobs_save_permit(null, pg_temp.job(), 'Building permit', 'City of Brantford', 'BP-1182',
                                                               35000, 'needed', null, null, null, array[pg_temp.wo(1)])));
-- Audit D6 (2026-12-24): the cost lives in job_permit_costs (see_cost only); same expected answer.
select is((select array[p.kind, p.issued_by, p.number, c.cost_cents::text, p.status] from public.job_permits p
           left join public.job_permit_costs c on c.permit_id = p.id where p.id = (pg_temp.got('permit')->>0)::uuid),
          array['Building permit', 'City of Brantford', 'BP-1182', '35000', 'needed'], 'permit: saved');
select throws_ok(format('insert into public.job_permit_work_orders (permit_id, work_order_id) values (%L, %L)',
                        pg_temp.got('permit')->>0, pg_temp.wo(1)),
                 '23505', 'Building permit already covers WO 1.', 'permit: a work order once');

-- The permit warnings.
select is(pg_temp.warns(1), array['Building permit isn''t approved yet.'], 'warning: the permit isn''t approved yet');
select public.jobs_save_permit((pg_temp.got('permit')->>0)::uuid, pg_temp.job(), 'Building permit', 'City of Brantford', 'BP-1182',
                               35000, 'approved', pg_temp.shop_today(), pg_temp.shop_today() + 2, null, null);
select is(pg_temp.warns(1), array[format('Building permit runs out on %s, before this work order''s day.',
                                         to_char(pg_temp.shop_today() + 2, 'YYYY-MM-DD'))],
          'warning: approved, but it runs out before the day');
select public.jobs_save_permit((pg_temp.got('permit')->>0)::uuid, pg_temp.job(), 'Building permit', 'City of Brantford', 'BP-1182',
                               35000, 'approved', pg_temp.shop_today() + 10, null, null, null);
select is(pg_temp.warns(1), array[format('Building permit starts on %s, after this work order''s day.',
                                         to_char(pg_temp.shop_today() + 10, 'YYYY-MM-DD'))],
          'warning: approved, but it starts after the day');
select public.jobs_save_permit((pg_temp.got('permit')->>0)::uuid, pg_temp.job(), 'Building permit', 'City of Brantford', 'BP-1182',
                               35000, 'approved', pg_temp.shop_today(), pg_temp.shop_today() + 30, null, null);
select is(pg_temp.warns(1), '{}'::text[], 'warning: gone once approved and valid on the day');
select public.jobs_save_permit((pg_temp.got('permit')->>0)::uuid, pg_temp.job(), 'Building permit', 'City of Brantford', 'BP-1182',
                               35000, 'applied', null, null, null, null);
select pg_temp.sign_out();

-- ---------------------------------------------------------------- documents and the bucket

select is((select array[public::text, file_size_limit::text, array_to_string(allowed_mime_types, ',')]
           from storage.buckets where id = 'job-documents'),
          array['false', '20971520', 'application/pdf,image/jpeg,image/png'],
          'bucket: job-documents is private, 20 MB, PDF, JPG or PNG');

-- The files (as the storage server would put them).
create temp table t_paths as
  select 'wo1' as k, format('d1000000-0000-4000-8000-000000000000/%s/%s.pdf', pg_temp.job(), gen_random_uuid()) as p
  union all select 'wo4', format('d1000000-0000-4000-8000-000000000000/%s/%s.png', pg_temp.job(), gen_random_uuid())
  union all select 'job', format('d1000000-0000-4000-8000-000000000000/%s/%s.pdf', pg_temp.job(), gen_random_uuid())
  union all select 'missing', format('d1000000-0000-4000-8000-000000000000/%s/%s.pdf', pg_temp.job(), gen_random_uuid())
  union all select 'other', format('d2000000-0000-4000-8000-000000000000/%s/%s.pdf', gen_random_uuid(), gen_random_uuid());
grant select on t_paths to public;
create function pg_temp.path(k text) returns text language sql as $$ select p from t_paths where t_paths.k = $1 $$;
insert into storage.objects (bucket_id, name) select 'job-documents', p from t_paths where k <> 'missing';

select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format($q$insert into public.work_order_documents (job_id, work_order_id, kind, file_name, storage_path)
                          values (%L, %L, 'vendor_quote', 'Bayview quote.pdf', %L)$q$, pg_temp.job(), pg_temp.wo(1), pg_temp.path('wo1')),
                'document: the office adds a quote to WO 1');
select lives_ok(format($q$insert into public.work_order_documents (job_id, work_order_id, kind, file_name, storage_path)
                          values (%L, %L, 'drawing', 'Rigging plan.png', %L)$q$, pg_temp.job(), pg_temp.wo(4), pg_temp.path('wo4')),
                'document: a drawing to WO 4');
select lives_ok(format($q$insert into public.work_order_documents (job_id, kind, file_name, storage_path)
                          values (%L, 'instructions', 'Site rules.pdf', %L)$q$, pg_temp.job(), pg_temp.path('job')),
                'document: site rules for the whole job');
select throws_ok(format($q$insert into public.work_order_documents (job_id, kind, file_name, storage_path)
                           values (%L, 'other', 'tool.exe', %L)$q$, pg_temp.job(), pg_temp.path('missing')),
                 '23514', 'Only PDF, JPG or PNG files can be added, up to 20 MB.', 'document: PDF, JPG or PNG only');
select throws_ok(format($q$insert into public.work_order_documents (job_id, kind, file_name, storage_path)
                           values (%L, 'other', 'Later.pdf', %L)$q$, pg_temp.job(), pg_temp.path('missing')),
                 'P0002', 'The file didn''t upload. Try again.', 'document: the file must be there first');
select throws_ok(format($q$insert into public.work_order_documents (job_id, kind, file_name, storage_path)
                           values (%L, 'other', 'Theirs.pdf', %L)$q$, pg_temp.job(), pg_temp.path('other')),
                 '42501', 'That document''s file is in another job''s folder.', 'document: only this job''s folder');
select throws_ok(format($q$insert into public.work_order_documents (job_id, kind, file_name, storage_path)
                           values (%L, 'menu', 'Menu.pdf', %L)$q$, pg_temp.job(), pg_temp.path('missing')),
                 '23514', 'Pick what kind of document this is.', 'document: a kind of six');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.jordan());
select throws_ok(format($q$insert into public.work_order_documents (job_id, kind, file_name, storage_path)
                           values (%L, 'other', 'Mine.pdf', %L)$q$, pg_temp.job(), pg_temp.path('missing')),
                 '42501', null, 'document: a tech can''t add one');
select throws_ok(format($q$insert into storage.objects (bucket_id, name) values ('job-documents', %L)$q$,
                        'd1000000-0000-4000-8000-000000000000/' || pg_temp.job() || '/' || gen_random_uuid() || '.pdf'),
                 '42501', null, 'bucket: a tech can''t add a file');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- who reads permits and documents

select pg_temp.sign_in(pg_temp.priya());
select is((select count(*) from public.work_order_documents where job_id = pg_temp.job()), 3::bigint, 'read: the office sees every document');
select is((select count(*) from public.job_permits where job_id = pg_temp.job()), 1::bigint, 'read: and the permit');
-- This job's folder only: the seed may put other Grand River files in the bucket (2026-12-31).
select is((select count(*) from storage.objects where bucket_id = 'job-documents'
             and name like 'd1000000-0000-4000-8000-000000000000/' || pg_temp.job() || '/%'),
          3::bigint, 'read: and the files');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.aaron());
select is((select array_agg(file_name order by file_name) from public.work_order_documents where job_id = pg_temp.job()),
          array['Rigging plan.png', 'Site rules.pdf'], 'read: Aaron (WO 4''s supervisor) sees WO 4''s and the whole job''s documents, not WO 1''s');
select is((select count(*) from public.job_permits where job_id = pg_temp.job()), 0::bigint, 'read: nor WO 1''s permit');
select is((select count(*) from storage.objects where bucket_id = 'job-documents' and name like 'd1000000-0000-4000-8000-000000000000/%'),
          2::bigint, 'read: and only those two files');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.marcus());
select is((select count(*) from public.work_order_documents where job_id = pg_temp.job()), 0::bigint, 'read: Marcus (on nothing here) sees no documents');
select is((select count(*) from public.job_permits where job_id = pg_temp.job()), 0::bigint, 'read: nor permits');
select is((select count(*) from storage.objects where bucket_id = 'job-documents' and name like 'd1000000-0000-4000-8000-000000000000/%'),
          0::bigint, 'read: nor files');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.work_order_documents where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'wall: Other Shop''s owner sees none of Grand River''s documents');
select is((select count(*) from public.job_permits where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint, 'wall: nor permits');
select is((select count(*) from public.job_permit_work_orders where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint, 'wall: nor what they cover');
select is((select count(*) from public.work_order_waits_for where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint, 'wall: nor waits-for');
select is((select count(*) from public.jobs_work_order_warnings_v1 where job_id = pg_temp.job()), 0::bigint, 'wall: nor warnings');
select is((select count(*) from storage.objects where bucket_id = 'job-documents' and name like 'd1000000-0000-4000-8000-000000000000/%'),
          0::bigint, 'wall: nor files');
select throws_ok(format($q$select public.jobs_save_permit(null, %L, 'Their permit', null, null, null, 'needed', null, null, null, null)$q$, pg_temp.job()),
                 '42501', 'This record belongs to another business.', 'wall: Other Shop can''t add a permit to Grand River''s job');
select throws_ok(format($q$insert into public.work_order_documents (job_id, kind, file_name, storage_path)
                           values (%L, 'other', 'Theirs.pdf', %L)$q$, pg_temp.job(), pg_temp.path('other')),
                 '42501', 'This record belongs to another business.', 'wall: nor a document');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the tablet: WO 4 out early

-- Explore #16 (jobs 0.10.10): WO 4 (today) waits for WO 2, booked 6 days later with no times, so
-- WO 4 is booked before WO 2 ends: "..., which is booked on <WO 2's day>." while it isn't out.
-- (WO 3 is today too, with no times: no booking line.) Explore #16 follow-up (jobs 0.10.11): once
-- WO 4 is out, only "isn't done yet" shows for WO 2 (one waits-for warning each).
create function pg_temp.booked4() returns text language sql as $$
  select 'Waits for WO 2 Inspect slab, which is booked on ' || to_char(pg_temp.shop_today() + 6, 'Mon FMDD, YYYY') || '.' $$;

select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.warns(4), array(select regexp_replace(x, '^Warning: ', '') from jsonb_array_elements_text(pg_temp.got('wo4_cert')) x)
                            || pg_temp.booked4(),
          'warning: before it''s out, WO 4 shows its certification warnings, without "Warning: ", then the booking one');
select ok(cardinality(pg_temp.warns(4)) > 0, 'warning: (WO 4 has a certification warning: nobody on it holds Welding)');
select is((select array_agg(distinct kind order by kind) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.wo(4)),
          array['certification', 'waits_for'], 'warning: kinds certification and waits_for (the booking line)');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.aaron());
select pg_temp.keep('p4', public.jobs_check_out_work_order(pg_temp.wo(4), 'tablet-A'));
select pg_temp.sign_out();
select is(pg_temp.got('p4')->'warnings',
          pg_temp.got('wo4_cert') || '["Waits for WO 2 Inspect slab, which isn''t done yet.", "Waits for WO 3 Disconnect power, which isn''t done yet."]'::jsonb,
          'packet: taken out early is allowed; the certification warnings, then the waits-for ones');
select is((select jsonb_agg(d->>'file_name' order by d->>'file_name') from jsonb_array_elements(pg_temp.got('p4')->'documents') d),
          '["Rigging plan.png", "Site rules.pdf"]'::jsonb, 'packet: WO 4''s documents and the whole job''s, not WO 1''s');
select is((select bool_and(d ? 'storage_path' and d ? 'kind' and d ? 'id') from jsonb_array_elements(pg_temp.got('p4')->'documents') d),
          true, 'packet: each document has its id, kind and file');
select is((select packet from public.job_checkouts where work_order_id = pg_temp.wo(4) and state = 'out'), pg_temp.got('p4'),
          'packet: the kept packet is the same');
select is((pg_temp.warns(4))[cardinality(pg_temp.warns(4)) - 1:cardinality(pg_temp.warns(4))],
          array['Waits for WO 2 Inspect slab, which isn''t done yet.', 'Waits for WO 3 Disconnect power, which isn''t done yet.'],
          'warning: the view shows the waits-for warnings while WO 4 is out');
select is((select array_agg(kind order by position) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.wo(4) and kind <> 'certification'),
          array['waits_for', 'waits_for'], 'warning: kind waits_for');

-- ---------------------------------------------------------------- the office marks outside and client work done

select pg_temp.sign_in(pg_temp.jordan());
select throws_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo(3)), '42501', null,
                 'done: a tech can''t mark client work done');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select lives_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo(3)), 'done: the office marks WO 3 (client) done');
select lives_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo(2)),
                'done: and WO 2 (outside), though it waits for WO 1 (a warning, not a block)');
select is(pg_temp.warns(2), array['Waits for WO 1 Cut, dig out, pour slab, which isn''t done yet.'],
          'warning: WO 2 was marked done before WO 1');
select is((select count(*) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.wo(4) and kind = 'waits_for'),
          0::bigint, 'warning: WO 4''s waits-for warnings went away by themselves');
select lives_ok(format('select public.jobs_mark_work_order_done(%L)', pg_temp.wo(1)), 'done: WO 1');
select is(pg_temp.warns(2), '{}'::text[], 'warning: and WO 2''s went away');
select is(pg_temp.warns(1), '{}'::text[], 'warning: a done work order has no permit warning');
select pg_temp.sign_out();

-- No warning is stored or dismissed: the view is the only list.
select is((select count(*) from information_schema.columns where table_name = 'jobs_work_order_warnings_v1'
           and column_name in ('dismissed', 'dismissed_at', 'dismissed_by')), 0::bigint, 'warning: nothing to dismiss');

select * from finish();
rollback;
