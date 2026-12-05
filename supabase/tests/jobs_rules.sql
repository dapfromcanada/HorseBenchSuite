-- jobs' rules (modules/jobs/SPEC.md "Rules to enforce"), every blocked case that isn't about
-- status or numbers (status.sql, numbers.sql): who may change jobs and job types; a job needs its
-- place, type and description; the place fits (customers_check_place); archived and other
-- businesses' job types and certifications are refused; customers' rows with jobs can't be
-- deleted; the views; the audit. Each refusal is checked with its exact words. Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;

create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- UNTIL THE SEED HAS THEM: the fake shop's job types (supabase/seed/data/job_types.json, all 10,
-- same values) and a few of its jobs (data/jobs.json, same values: Grand River 1001, 1061, 1341,
-- 1349, 1355, 1360; Other Shop 1001, 1004, 1005), added only when the seed has none. Loading a
-- job with its number moves that business's next number past it (Grand River 1361, Other Shop
-- 1006), as the full seed will. Description: "<job type>: <machine>" (jobs.json has none).
-- Remove this block once shell's seed loads job_types.json and jobs.json.
do $seed$
declare
  gr uuid := 'd1000000-0000-4000-8000-000000000000';
  os uuid := 'd2000000-0000-4000-8000-000000000000';
begin
  if not exists (select 1 from public.job_types) then
    insert into public.job_types (client_id, name, usual_labour_minutes) values
      (gr, 'Hydraulic pump rebuild', 210), (gr, 'CNC turned part', 180), (gr, 'CNC milled part', 180),
      (gr, 'Manual machining', 120), (gr, 'Weld repair', 150), (gr, 'Conveyor belt replacement', 240),
      (gr, 'Bearing replacement', 120), (gr, 'Equipment move', 90), (gr, 'Inspection', 60),
      (os, 'General repair', 120);
    insert into public.job_type_certifications (client_id, job_type_id, kind_id)
    select t.client_id, t.id, k.id
    from (values ('Hydraulic pump rebuild', 'Hydraulics repair'), ('Hydraulic pump rebuild', 'Lockout/tagout'),
                 ('CNC turned part', 'CNC lathe'), ('CNC milled part', 'CNC mill'),
                 ('Manual machining', 'Manual machining'), ('Weld repair', 'Welding'),
                 ('Conveyor belt replacement', 'Lockout/tagout'), ('Bearing replacement', 'Lockout/tagout'),
                 ('Equipment move', 'Forklift')) r (type_name, kind_name)
    join public.job_types t on t.client_id = gr and t.name = r.type_name
    join public.certification_kinds k on k.client_id = gr and k.name = r.kind_name;
  end if;
  if not exists (select 1 from public.jobs) then
    insert into public.jobs (client_id, number, customer_id, site_id, equipment_id, job_type_id, description,
                             status, created_at, done_on, labour_minutes, done_note, cancel_reason, done_by)
    select r.client_id, r.number, c.id, s.id, e.id, t.id, t.name || ': ' || e.name,
           r.status, now() + make_interval(days => r.created_day),
           current_date + r.done_day, case when r.status = 'done' then r.labour_minutes end,
           case when r.status = 'done' then r.note end, case when r.status = 'cancelled' then r.note end,
           case when r.status = 'done' then r.assigned end
    from (values
      (gr, 1001, 'Brant Valley Pumps', 'Pump shop', 'Pump test stand', 'Hydraulic pump rebuild', 'done', -365, -360, 300, 'Work finished and tested.', 'd1000000-0000-4000-8000-000000000005'::uuid),
      (gr, 1061, 'Brant Valley Pumps', 'Pump shop', 'Gear pump GP-7', 'Conveyor belt replacement', 'cancelled', -294, null, 0, 'Cancelled by the customer.', null),
      (gr, 1341, 'Cambridge Conveyor Co.', 'Plant 1', 'Roller conveyor R-12', 'Manual machining', 'open', -22, null, 0, 'Waiting to be scheduled.', null),
      (gr, 1349, 'Fergus Feed & Grain', 'Elevator', 'Bucket elevator', 'Inspection', 'scheduled', -16, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000007'),
      (gr, 1355, 'Paris Plains Dairy', 'Main barn', 'Milk pump #2', 'Equipment move', 'scheduled', -5, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000006'),
      (gr, 1360, 'Fergus Feed & Grain', 'Elevator', 'Bucket elevator', 'Bearing replacement', 'scheduled', -2, null, 0, 'Scheduled.', 'd1000000-0000-4000-8000-000000000004'),
      (os, 1001, 'Sample Farms Ltd.', 'Yard', 'Water pump', 'General repair', 'done', -120, -118, 120, 'Work finished and tested.', 'd2000000-0000-4000-8000-000000000002'),
      (os, 1004, 'Sample Farms Ltd.', 'Yard', 'Grain auger', 'General repair', 'scheduled', -3, null, 0, 'Scheduled.', 'd2000000-0000-4000-8000-000000000002'),
      (os, 1005, 'Sample Farms Ltd.', 'Yard', 'Water pump', 'General repair', 'open', -1, null, 0, 'Waiting to be scheduled.', null)
    ) r (client_id, number, customer, site, machine, job_type, status, created_day, done_day, labour_minutes, note, assigned)
    join public.customers c on c.client_id = r.client_id and c.name = r.customer
    join public.customer_sites s on s.customer_id = c.id and s.name = r.site
    join public.customer_equipment e on e.site_id = s.id and e.name = r.machine
    join public.job_types t on t.client_id = r.client_id and t.name = r.job_type
    order by r.client_id, r.number;
  end if;
end
$seed$;

-- Names to ids (read as postgres, so both shops): c:customer, s:customer/site, e:machine,
-- t:job type (Grand River's, or Other Shop's General repair), k:kind@shop, j:shop/number.
create temp table ids as
  select 'c:' || c.name as k, c.id from public.customers c
  union all select 's:' || c.name || '/' || s.name, s.id
    from public.customer_sites s join public.customers c on c.id = s.customer_id
  union all select 'e:' || e.name, e.id from public.customer_equipment e
  union all select 't:' || t.name, t.id from public.job_types t
  union all select 'k:' || k.name || '@' || left(k.client_id::text, 2), k.id from public.certification_kinds k
  union all select 'j:' || left(j.client_id::text, 2) || '/' || j.number, j.id from public.jobs j;
grant select, insert on ids to public;
create function pg_temp.id(k text) returns uuid language sql as $$ select id from ids where ids.k = $1 $$;

-- A new job the Job form's way, as text for throws_ok / lives_ok.
create function pg_temp.job(c text, s text, e text, t text, d text) returns text language sql as $$
  select format('insert into public.jobs (customer_id, site_id, equipment_id, job_type_id, description) values (%L, %L, %L, %L, %L)',
                pg_temp.id(c), pg_temp.id(s), pg_temp.id(e), pg_temp.id(t), d)
$$;

-- ---------------------------------------------------------------- who may change jobs

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Milk pump #2', 't:Inspection', 'Tech job'),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t create a job');
select throws_ok(format('update public.jobs set description = %L where id = %L', 'Tech edit', pg_temp.id('j:d1/1341')),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t edit a job');
select throws_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.id('j:d1/1341'), 'Tech cancel'),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t cancel a job');
select throws_ok($$insert into public.job_types (name) values ('Tech type')$$,
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t add a job type');
select throws_ok(format('update public.job_types set archived_at = now() where id = %L', pg_temp.id('t:Inspection')),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t archive a job type');
select throws_ok(format('delete from public.job_type_certifications where job_type_id = %L', pg_temp.id('t:Weld repair')),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t change a job type''s certifications');
select is((select count(*) from public.jobs_job_v1), (select count(*) from ids where k like 'j:d1/%'),
          'a tech sees every one of the business''s jobs (read only)');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a job needs its place and type

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');  -- Priya, office
select throws_ok(pg_temp.job(null, 's:Paris Plains Dairy/Main barn', null, 't:Inspection', 'No customer'),
                 '23502', 'Choose a customer.', 'no customer is refused');
select throws_ok(pg_temp.job('c:Paris Plains Dairy', null, null, 't:Inspection', 'No site'),
                 '23502', 'Choose a site.', 'no site is refused');
select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', null, null, 'No type'),
                 '23502', 'Choose a job type.', 'no job type is refused');
select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', null, 't:Inspection', '   '),
                 '23514', 'Add a description.', 'a blank description is refused');
select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', null, 't:Inspection', null),
                 '23514', 'Add a description.', 'no description is refused');
select lives_ok(pg_temp.job('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', null, 't:Inspection', '  Yearly check  '),
                'a job with a customer, site, type and description (no machine) is saved');
select is((select description from public.jobs where description like '%Yearly check%'), 'Yearly check',
          'the description is saved trimmed');

-- ---------------------------------------------------------------- the place fits (customers' words)

select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Brant Valley Pumps/Pump shop', null, 't:Inspection', 'Wrong site'),
                 '23514', 'That site isn''t one of this customer''s.', 'another customer''s site is refused');
select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', 'e:Feed mixer', 't:Inspection', 'Wrong machine'),
                 '23514', 'That equipment isn''t at this site.', 'a machine at another site is refused');
select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Sample Farms Ltd./Yard', null, 't:Inspection', 'Other business site'),
                 '42501', 'This record belongs to another business.', 'another business''s site is refused');
select throws_ok(format('update public.jobs set site_id = %L where id = %L', pg_temp.id('s:Paris Plains Dairy/Main barn'), pg_temp.id('j:d1/1341')),
                 '23514', 'That site isn''t one of this customer''s.', 'moving a job to a site that isn''t its customer''s is refused');
update public.customers set archived_at = now() where name = 'Paris Plains Dairy';
select throws_ok(pg_temp.job('c:Paris Plains Dairy', 's:Paris Plains Dairy/Main barn', null, 't:Inspection', 'Archived customer'),
                 '23514', 'Paris Plains Dairy is archived. Bring it back first.', 'a new job for an archived customer is refused');
update public.customers set archived_at = null where name = 'Paris Plains Dairy';

-- ---------------------------------------------------------------- job types on a job

update public.job_types set archived_at = now() where name = 'Hydraulic pump rebuild';
select throws_ok(pg_temp.job('c:Brant Valley Pumps', 's:Brant Valley Pumps/Pump shop', 'e:Gear pump GP-7', 't:Hydraulic pump rebuild', 'Archived type'),
                 '23514', 'Hydraulic pump rebuild is archived. Bring it back first.', 'a new job with an archived job type is refused');
select throws_ok(format('update public.jobs set job_type_id = %L where id = %L', pg_temp.id('t:Hydraulic pump rebuild'), pg_temp.id('j:d1/1341')),
                 '23514', 'Hydraulic pump rebuild is archived. Bring it back first.', 'changing a job to an archived job type is refused');
update public.job_types set archived_at = null where name = 'Hydraulic pump rebuild';
select throws_ok(pg_temp.job('c:Brant Valley Pumps', 's:Brant Valley Pumps/Pump shop', null, 't:General repair', 'Other business type'),
                 '42501', 'This record belongs to another business.', 'another business''s job type is refused');
select lives_ok(format('update public.jobs set description = %L, due_on = current_date + 3 where id = %L', 'Re-face the rollers', pg_temp.id('j:d1/1341')),
                'the office changes an open job''s description and due date');
select lives_ok(format('update public.jobs set description = %L where id = %L', 'Check alignment first', pg_temp.id('j:d1/1349')),
                'and a scheduled job''s description');
select throws_ok(format('delete from public.jobs where id = %L', pg_temp.id('j:d1/1341')),
                 '42501', 'Jobs can''t be deleted. Cancel it instead.', 'a job can''t be deleted from the app');

-- ---------------------------------------------------------------- job types and their certifications

select throws_ok($$insert into public.job_types (name) values ('  ')$$, '23514', 'Add a name.', 'a job type needs a name');
select throws_ok($$insert into public.job_types (name) values ('inspection')$$,
                 '23505', 'There''s already a job type called Inspection.', 'a duplicate name (any case) is refused');
update public.job_types set archived_at = now() where name = 'Inspection';
select throws_ok($$insert into public.job_types (name) values ('INSPECTION')$$,
                 '23505', 'There''s already a job type called Inspection.', 'even when the other one is archived');
update public.job_types set archived_at = null where name = 'Inspection';
select throws_ok($$insert into public.job_types (name, usual_labour_minutes) values ('Negative', -5)$$,
                 '23514', 'The usual time can''t be less than 0.', 'a negative usual time is refused');
select throws_ok(format('delete from public.job_types where id = %L', pg_temp.id('t:Inspection')),
                 '42501', 'Job types can''t be deleted. Archive it instead.', 'a job type can''t be deleted');

-- A job type with no certifications is allowed: anyone active can do it.
select lives_ok($$insert into public.job_types (name, usual_labour_minutes) values ('Pallet racking check', 45)$$,
                'a job type with no certifications is saved');
insert into ids select 't:Pallet racking check', id from public.job_types where name = 'Pallet racking check';
select is((select required_kind_ids from public.jobs_job_type_v1 where name = 'Pallet racking check'), '{}'::uuid[],
          'its required certifications are an empty list');
select lives_ok(pg_temp.job('c:Cambridge Conveyor Co.', 's:Cambridge Conveyor Co./Plant 1', null, 't:Pallet racking check', 'Racking check'),
                'a job of that type is saved');

select lives_ok(format('insert into public.job_type_certifications (job_type_id, kind_id) values (%L, %L)',
                       pg_temp.id('t:Pallet racking check'), pg_temp.id('k:Forklift@d1')),
                'the office adds Forklift to it');
select throws_ok(format('insert into public.job_type_certifications (job_type_id, kind_id) values (%L, %L)',
                        pg_temp.id('t:Pallet racking check'), pg_temp.id('k:Forklift@d1')),
                 '23505', 'This job type already needs Forklift.', 'the same certification twice is refused');
select throws_ok(format('insert into public.job_type_certifications (job_type_id, kind_id) values (%L, %L)',
                        pg_temp.id('t:Pallet racking check'), pg_temp.id('k:Welding@d2')),
                 '42501', 'This record belongs to another business.', 'another business''s certification is refused');
select throws_ok(format('insert into public.job_type_certifications (job_type_id, kind_id) values (%L, %L)',
                        pg_temp.id('t:General repair'), pg_temp.id('k:Forklift@d1')),
                 '42501', 'This record belongs to another business.', 'another business''s job type is refused');
update public.certification_kinds set archived_at = now() where name = 'Welding';
select throws_ok(format('insert into public.job_type_certifications (job_type_id, kind_id) values (%L, %L)',
                        pg_temp.id('t:Pallet racking check'), pg_temp.id('k:Welding@d1')),
                 '23514', 'Welding is archived. Bring it back first.', 'an archived certification is refused (people''s words)');
update public.certification_kinds set archived_at = null where name = 'Welding';
select lives_ok(format('delete from public.job_type_certifications where job_type_id = %L', pg_temp.id('t:Pallet racking check')),
                'the office takes a certification off a job type');

-- The Job type form's one-call save (jobs_save_job_type): the type and its list, all or nothing.
select lives_ok(format('select public.jobs_save_job_type(null, %L, 200, array[%L, %L]::uuid[])',
                       'Gearbox rebuild', pg_temp.id('k:Lockout/tagout@d1'), pg_temp.id('k:Manual machining@d1')),
                'the office saves a new job type with two certifications in one call');
select is((select cardinality(required_kind_ids) from public.jobs_job_type_v1 where name = 'Gearbox rebuild'), 2,
          'it needs two certifications');
select lives_ok(format('select public.jobs_save_job_type((select id from public.job_types where name = %L), %L, null, array[%L]::uuid[])',
                       'Gearbox rebuild', 'Gearbox rebuild ', pg_temp.id('k:Lockout/tagout@d1')),
                'the office saves it again with one certification and no usual time');
select results_eq($$select required_kind_ids, usual_labour_minutes from public.jobs_job_type_v1 where name = 'Gearbox rebuild'$$,
                  format('values (array[%L]::uuid[], null::integer)', pg_temp.id('k:Lockout/tagout@d1')),
                  'the other certification is taken off; the name is trimmed');
update public.certification_kinds set archived_at = now() where name = 'Forklift';
select throws_ok(format('select public.jobs_save_job_type(null, %L, 30, array[%L, %L]::uuid[])',
                        'Fork work', pg_temp.id('k:Lockout/tagout@d1'), pg_temp.id('k:Forklift@d1')),
                 '23514', 'Forklift is archived. Bring it back first.', 'an archived certification refuses the whole save');
select is((select count(*) from public.job_types where name = 'Fork work'), 0::bigint, 'and nothing of it is saved');
update public.certification_kinds set archived_at = null where name = 'Forklift';
select throws_ok(format('select public.jobs_save_job_type(%L, %L, 30, %L::uuid[])', pg_temp.id('t:General repair'), 'Taken', '{}'),
                 '42501', 'This record belongs to another business.', 'another business''s job type can''t be saved over');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus, tech
select throws_ok(format('select public.jobs_save_job_type(null, %L, 30, %L::uuid[])', 'Tech type', '{}'),
                 '42501', 'Only an admin or office staff can change jobs.', 'a tech can''t save a job type');
select pg_temp.sign_out();

-- Our side is held to the same business rule.
select throws_ok(format('insert into public.job_type_certifications (client_id, job_type_id, kind_id) values (%L, %L, %L)',
                        'd1000000-0000-4000-8000-000000000000', pg_temp.id('t:Inspection'), pg_temp.id('k:Welding@d2')),
                 '42501', 'This record belongs to another business.', 'our side can''t link another business''s certification');
select throws_ok(format('insert into public.jobs (client_id, number, customer_id, site_id, job_type_id, description) values (%L, 9001, %L, %L, %L, %L)',
                        'd1000000-0000-4000-8000-000000000000', pg_temp.id('c:Sample Farms Ltd.'), pg_temp.id('s:Sample Farms Ltd./Yard'),
                        pg_temp.id('t:Inspection'), 'Wrong business'),
                 '42501', 'This record belongs to another business.', 'our side can''t put another business''s customer on a job');

-- ---------------------------------------------------------------- the views

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');  -- Marcus
select is((select required_kind_ids from public.jobs_job_type_v1 where name = 'Hydraulic pump rebuild'),
          (select array_agg(id order by id) from ids where k in ('k:Hydraulics repair@d1', 'k:Lockout/tagout@d1')),
          'jobs_job_type_v1: Hydraulic pump rebuild needs Hydraulics repair and Lockout/tagout');
select is((select required_kind_ids from public.jobs_job_type_v1 where name = 'Inspection'), '{}'::uuid[],
          'jobs_job_type_v1: Inspection needs none');
select results_eq(
  $$select number, job_type_name, status, done_on, labour_minutes from public.jobs_job_v1 where number = 1001$$,
  $$values (1001, 'Hydraulic pump rebuild'::text, 'done'::text, current_date - 360, 300)$$,
  'jobs_job_v1: job 1001, a done Hydraulic pump rebuild, 300 minutes');
select is((select count(*) from public.jobs_job_type_v1 where name = 'General repair'), 0::bigint,
          'Grand River sees no Other Shop job type');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');  -- Otto, Other Shop's tech
select is((select count(*) from public.jobs_job_v1), (select count(*) from ids where k like 'j:d2/%'),
          'Other Shop sees only its own jobs');
select is((select count(*) from public.jobs_job_v1 where id = pg_temp.id('j:d1/1341')), 0::bigint,
          'and not Grand River''s job 1341');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');  -- Olive, Other Shop's admin
select throws_ok(format('select public.jobs_cancel(%L, null)', pg_temp.id('j:d1/1341')),
                 '42501', 'This record belongs to another business.', 'Other Shop''s admin can''t cancel Grand River''s job');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- customers' rows with jobs

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok(format('select public.customers_delete(%L, %L)', 'equipment', pg_temp.id('e:Pump test stand')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'a machine with a job can''t be deleted');
select throws_ok(format('select public.customers_delete(%L, %L)', 'site', pg_temp.id('s:Cambridge Conveyor Co./Plant 1')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'a site with a job can''t be deleted');
select throws_ok(format('select public.customers_delete(%L, %L)', 'customer', pg_temp.id('c:Brant Valley Pumps')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'a customer with a job can''t be deleted');
select throws_ok(format('delete from public.customer_equipment where id = %L', pg_temp.id('e:Pump test stand')),
                 '23503', 'This has jobs, so it can''t be deleted. Archive it instead.', 'nor straight from the table');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the audit

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok(pg_temp.job('c:Brant Valley Pumps', 's:Brant Valley Pumps/Pump shop', 'e:Gear pump GP-7', 't:Weld repair', 'Audit me'),
                'Priya adds a job');
select pg_temp.sign_out();
select ok(exists (select 1 from public.audit_log a join public.jobs j on j.id::text = a.row_id
                  where a.table_name = 'jobs' and a.action = 'insert' and j.description = 'Audit me'
                    and a.actor_user_id = 'd1000000-0000-4000-8000-000000000002'),
          'the new job is in the audit log, by Priya');
select ok(exists (select 1 from public.audit_log a where a.table_name = 'job_numbers' and a.action = 'update'
                    and a.actor_user_id = 'd1000000-0000-4000-8000-000000000002'),
          'and so is the next number moving on');

select * from finish();
rollback;
