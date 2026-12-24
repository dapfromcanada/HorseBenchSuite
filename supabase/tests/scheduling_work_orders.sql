-- Slice 5.2 step 2 (Derek approved 2026-12-20; SPEC "Slice 5.2"): who is on a work order, and the
-- certification check across everyone on it, which warns, never blocks.
--
-- Work order 1 follows the job's assignment (the seed's too). A second work order on a test job
-- needs Hydraulics repair and Lockout/tagout on today+3: Jordan (neither) as supervisor warns in
-- today's words; Tom (both) on the crew clears it; Marcus (Lockout/tagout only) with Jordan warns
-- "Nobody on this work order holds Hydraulics repair". The supervisor counts as a holder. Still
-- refused as today: another business, a turned-off or unknown person, a past day, an agent,
-- someone without 'schedule', a done work order, a job out on a tablet, a direct write.
-- Dates are the shop's own. Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when agent then json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', true)
         else json_build_object('sub', uid, 'role', 'authenticated') end::text, true);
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
create function pg_temp.today() returns date language sql as $$ select d from shop_day $$;
create function pg_temp.words(d date) returns text language sql as $$ select to_char(d, 'Mon FMDD, YYYY') $$;

create function pg_temp.dana()   returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.otto()   returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000002'::uuid $$;

create temp table t (k text primary key, id uuid);
grant select, insert, update on t to public;
create function pg_temp.v(k text) returns uuid language sql as $$ select id from t where t.k = $1 $$;
create function pg_temp.warnings(wo uuid) returns text[] language sql as $$
  select warnings from public.scheduling_work_order_v1 where work_order_id = wo $$;
create function pg_temp.people(wo uuid) returns text language sql as $$
  select coalesce(string_agg(p.role || ':' || u.full_name, ', ' order by p.role desc, u.full_name), 'nobody')
  from public.work_order_people p join public.users u on u.id = p.user_id where p.work_order_id = wo $$;
create function pg_temp.call(f text, wo uuid, who uuid) returns text language sql as $$
  select format('select public.%s(%L, %L)', f, wo, who) $$;

-- ---------------------------------------------------------------- the seed: work order 1 follows the assignment

select is((select count(*) from public.work_order_people p join public.work_orders w on w.id = p.work_order_id
           where p.role = 'supervisor' and w.number = 1),
          (select count(*) from public.assignments),
  'every assignment in the seed is its work order 1''s supervisor');
select ok(not exists (select 1 from public.assignments a
                      join public.work_orders w on w.job_id = a.job_id and w.number = 1
                      where not exists (select 1 from public.work_order_people p
                                        where p.work_order_id = w.id and p.user_id = a.user_id and p.role = 'supervisor')),
  'each one is the assigned person');
select ok(exists (select 1 from public.work_order_people where client_id = 'd1000000-0000-4000-8000-000000000000'),
  'Grand River has rows');
select ok(exists (select 1 from public.work_order_people where client_id = 'd2000000-0000-4000-8000-000000000000'),
  'Other Shop has rows');

-- ---------------------------------------------------------------- a test job: Priya (office, 'jobs' and 'schedule')

select pg_temp.sign_in(pg_temp.priya());
with x as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, ty.id, 'Work order people test' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types ty on ty.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t select 'job', id from x;
insert into t select 'wo1', w.id from public.work_orders w where w.job_id = pg_temp.v('job') and w.number = 1;
insert into t select 'wo2', public.jobs_save_work_order(null, pg_temp.v('job'), 'Pump check', pg_temp.today() + 3, null, null, null,
  array(select k.id from public.certification_kinds k
        where k.client_id = 'd1000000-0000-4000-8000-000000000000' and k.name in ('Hydraulics repair', 'Lockout/tagout')));
select is(pg_temp.people(pg_temp.v('wo1')), 'nobody', 'a new job: nobody on work order 1');

-- Work order 1 through scheduling_assign (Inspection needs nothing).
select lives_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.aaron(), pg_temp.today() + 1),
  'assign Aaron: work order 1''s supervisor');
select is(pg_temp.people(pg_temp.v('wo1')), 'supervisor:Aaron Little', 'work order 1: Aaron supervises');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.marcus(), pg_temp.today() + 1),
  'move it to Marcus');
select is(pg_temp.people(pg_temp.v('wo1')), 'supervisor:Marcus Bell', 'work order 1: Marcus replaces Aaron');
select lives_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo1'), pg_temp.jordan()), 'Jordan joins work order 1''s crew');
select lives_ok(pg_temp.call('scheduling_set_supervisor', pg_temp.v('wo1'), pg_temp.jordan()),
  'Jordan made work order 1''s supervisor: the assignment moves to him');
select is((select user_id from public.assignments where job_id = pg_temp.v('job')), pg_temp.jordan(), 'the assignment is Jordan''s');
select is((select work_on from public.assignments where job_id = pg_temp.v('job')), pg_temp.today() + 1, 'on the same day');
select is(pg_temp.people(pg_temp.v('wo1')), 'supervisor:Jordan Price', 'work order 1: Jordan only (not crew as well)');
select lives_ok(pg_temp.call('scheduling_remove_person', pg_temp.v('wo1'), pg_temp.jordan()),
  'taking work order 1''s supervisor off: the job comes off the schedule');
select is((select status from public.jobs where id = pg_temp.v('job')), 'open', 'the job is open again');
select is(pg_temp.people(pg_temp.v('wo1')), 'nobody', 'work order 1: nobody');
select throws_ok(pg_temp.call('scheduling_set_supervisor', pg_temp.v('wo1'), pg_temp.tom()), '23514',
  'This job isn''t on the schedule.', 'work order 1 with no assignment: schedule the job first');

-- ---------------------------------------------------------------- the check across a crew: warns, never blocks

select is(pg_temp.warnings(pg_temp.v('wo2')),
  array[format('Warning: Nobody on this work order holds Hydraulics repair and Lockout/tagout on %s.', pg_temp.words(pg_temp.today() + 3))],
  'work order 2, nobody on it: warned (Derek 2026-12-24, D1)');
select is((select public.scheduling_set_supervisor(pg_temp.v('wo2'), pg_temp.jordan())),
  array[format('Warning: Jordan Price can''t do this job on %s: missing Hydraulics repair and Lockout/tagout.', pg_temp.words(pg_temp.today() + 3))],
  'Jordan (neither) supervises: saved, and the warning is today''s words');
select is(pg_temp.people(pg_temp.v('wo2')), 'supervisor:Jordan Price', 'Jordan is on it');
select is((select public.scheduling_add_crew(pg_temp.v('wo2'), pg_temp.tom())), '{}'::text[],
  'Tom (both, valid that day) joins the crew: no warning');
select is((select public.scheduling_add_crew(pg_temp.v('wo2'), pg_temp.marcus())), '{}'::text[], 'Marcus joins too: still none');
select is(pg_temp.people(pg_temp.v('wo2')), 'supervisor:Jordan Price, crew:Marcus Bell, crew:Tom Kowalczyk', 'one supervisor, two crew');
select is((select public.scheduling_remove_person(pg_temp.v('wo2'), pg_temp.tom())),
  array[format('Warning: Nobody on this work order holds Hydraulics repair on %s.', pg_temp.words(pg_temp.today() + 3))],
  'Tom off: nobody holds Hydraulics repair (Marcus holds Lockout/tagout)');
select is(pg_temp.warnings(pg_temp.v('wo2')),
  array[format('Warning: Nobody on this work order holds Hydraulics repair on %s.', pg_temp.words(pg_temp.today() + 3))],
  'the view shows the same warning');
select is((select public.scheduling_remove_person(pg_temp.v('wo2'), pg_temp.marcus())),
  array[format('Warning: Jordan Price can''t do this job on %s: missing Hydraulics repair and Lockout/tagout.', pg_temp.words(pg_temp.today() + 3))],
  'Marcus off: Jordan alone, today''s words');
select is((select public.scheduling_set_supervisor(pg_temp.v('wo2'), pg_temp.tom())), '{}'::text[],
  'Tom as supervisor: the supervisor counts as a holder, no warning');
select is(pg_temp.people(pg_temp.v('wo2')), 'supervisor:Tom Kowalczyk', 'Tom replaces Jordan: one supervisor at most');
select is((select public.scheduling_add_crew(pg_temp.v('wo2'), pg_temp.jordan())), '{}'::text[], 'Jordan on the crew: still none');

-- Refused, as today.
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.jordan()), '23505',
  'Jordan Price is already on this work order.', 'a person once per work order');
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.tom()), '23505',
  'Tom Kowalczyk is already on this work order.', 'the supervisor can''t join the crew too');
select throws_ok(pg_temp.call('scheduling_remove_person', pg_temp.v('wo2'), pg_temp.aaron()), '23514',
  'This person isn''t on this work order.', 'taking off someone who isn''t on it');
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.otto()), '23514',
  'This person can''t be scheduled.', 'Otto (Other Shop): refused without his name');
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), gen_random_uuid()), '23514',
  'This person can''t be scheduled.', 'an unknown person: the same answer');
select pg_temp.sign_out();
update public.users set status = 'disabled' where id = pg_temp.aaron();
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.aaron()), '23514',
  'Aaron Little can''t be scheduled: not an active member of this business.', 'a turned-off person: refused');
select pg_temp.sign_out();
update public.users set status = 'active' where id = pg_temp.aaron();

-- Someone on it is turned off later: named in a warning.
update public.users set status = 'disabled' where id = pg_temp.jordan();
select pg_temp.sign_in(pg_temp.priya());
select is(pg_temp.warnings(pg_temp.v('wo2')), array['Warning: Jordan Price isn''t an active member of this business.'],
  'Jordan turned off while on it: warned');
select pg_temp.sign_out();
update public.users set status = 'active' where id = pg_temp.jordan();

-- Writes only through the functions.
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(format($$insert into public.work_order_people (work_order_id, user_id, role) values (%L, %L, 'crew')$$, pg_temp.v('wo2'), pg_temp.aaron()),
  '42501', 'Use Schedule to change the schedule.', 'a direct insert is refused');
select throws_ok(format($$delete from public.work_order_people where work_order_id = %L$$, pg_temp.v('wo2')),
  '42501', 'Use Schedule to change the schedule.', 'a direct delete is refused');
select pg_temp.sign_out();
select throws_ok(format($$insert into public.work_order_people (client_id, work_order_id, user_id, role) values ('d1000000-0000-4000-8000-000000000000', %L, %L, 'supervisor')$$,
                        pg_temp.v('wo2'), pg_temp.aaron()),
  '23505', null, 'our side too: one supervisor at most');

-- Who may: 'schedule', a person, this business.
select pg_temp.sign_in(pg_temp.aaron());
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.aaron()), '42501',
  'Only an admin or office staff can change the schedule.', 'a tech without ''schedule'': refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
select public.foundation_set_person_permission(pg_temp.priya(), 'schedule', false);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.aaron()), '42501',
  'You can''t change the schedule. Ask an admin to turn it on for you.', 'office with ''schedule'' off: refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.dana());
select public.foundation_set_person_permission(pg_temp.priya(), 'schedule', null);
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya(), true);
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.aaron()), '42501',
  'A person has to do this.', 'an agent: refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.olive());
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.otto()), '42501',
  'This record belongs to another business.', 'Olive (Other Shop) on Grand River''s work order: refused');
select is((select count(*) from public.scheduling_work_order_v1 where job_id = pg_temp.v('job')), 0::bigint,
  'Olive sees none of Grand River''s work orders');
select is((select count(*) from public.scheduling_work_order_people_v1 where work_order_id = pg_temp.v('wo2')), 0::bigint,
  'nor who is on them');
select pg_temp.sign_out();

-- A past day, a done work order, a job out on a tablet.
select pg_temp.sign_in(pg_temp.priya());
insert into t select 'wo3', public.jobs_save_work_order(null, pg_temp.v('job'), 'Yesterday''s look', null, null, null, null, '{}');
select pg_temp.sign_out();
update public.work_orders set work_on = pg_temp.today() - 1 where id = pg_temp.v('wo3');  -- our side: its day has passed
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo3'), pg_temp.aaron()), '23514',
  'Choose today or a later day.', 'a work order on a past day: refused');
select public.jobs_mark_work_order_done(pg_temp.v('wo3'));
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo3'), pg_temp.aaron()), '23514',
  'This work order is done and can''t be changed.', 'a done work order: refused');
select lives_ok(format('select public.scheduling_assign(%L, %L, %L)', pg_temp.v('job'), pg_temp.tom(), pg_temp.today()),
  'the job scheduled for Tom today');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select public.jobs_check_out(pg_temp.v('job'), 'tab-work-order-people');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
-- Slice 5.3: work order 1 out (the job) leaves work order 2 free; work order 2 out is refused.
select lives_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.aaron()),
  'the job (work order 1) out on a tablet: work order 2 stays free');
select lives_ok(pg_temp.call('scheduling_remove_person', pg_temp.v('wo2'), pg_temp.aaron()), 'and Aaron off again');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select public.jobs_check_out_work_order(pg_temp.v('wo2'), 'tab-work-order-two');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select throws_ok(pg_temp.call('scheduling_add_crew', pg_temp.v('wo2'), pg_temp.aaron()), '23514',
  'This work order is out on Tom Kowalczyk''s tablet. Recall it first.', 'work order 2 itself out on a tablet: refused');
select is(pg_temp.people(pg_temp.v('wo2')), 'supervisor:Tom Kowalczyk, crew:Jordan Price', 'after the refusals: work order 2 unchanged');
-- Reading stays allowed for everyone in the business; a tech sees their own name.
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select is((select supervisor_name from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('wo2')), 'Tom Kowalczyk',
  'Tom reads work order 2, his own name');
select is((select cardinality(crew_ids) from public.scheduling_work_order_v1 where work_order_id = pg_temp.v('wo2')), 1,
  'and its crew');
select pg_temp.sign_out();

select is((select version from public.module_versions where module = 'scheduling'), '0.9.0', 'scheduling is version 0.9.0');

select * from finish();
rollback;
