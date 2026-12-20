-- ai, slice (p): "Suggest techs", the database part (modules/ai/SPEC.md "Phase 4, part 2").
-- Tables and rights; the context as the person; saving drops every pick that isn't allowed;
-- approving re-checks and schedules through scheduling_assign; skip; approve all; isolation.
-- Everything is rolled back.
--
-- People (the seed): Grand River: Dana (admin) ...0001, Priya (office) ...0002, Tom (tech) ...0005,
-- Aaron (tech) ...0006. Other Shop: Olive (admin) d2...0001, Otto (tech) d2...0002.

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
-- Our side saves a press for a person.
create function pg_temp.save(client uuid, uid uuid, picks jsonb, st text default 'suggested')
returns table (agent_log_id uuid, saved integer, dropped integer) language plpgsql as $$
begin
  execute 'set local role service_role';
  return query select * from public.ai_save_suggestions(client, uid, st, 'claude-opus-5-5', 1000, 100, picks);
  execute 'reset role';
end $$;
create table pg_temp.t (name text primary key, id uuid, day date, n integer, j jsonb);
grant all on pg_temp.t to public;

-- The fake shops.
insert into pg_temp.t (name, id) values
  ('gr', 'd1000000-0000-4000-8000-000000000000'), ('dana', 'd1000000-0000-4000-8000-000000000001'),
  ('priya', 'd1000000-0000-4000-8000-000000000002'), ('tom', 'd1000000-0000-4000-8000-000000000005'),
  ('aaron', 'd1000000-0000-4000-8000-000000000006'),
  ('os', 'd2000000-0000-4000-8000-000000000000'), ('olive', 'd2000000-0000-4000-8000-000000000001'),
  ('otto', 'd2000000-0000-4000-8000-000000000002');
create function pg_temp.id(p_name text) returns uuid language sql as $$ select x.id from pg_temp.t x where x.name = p_name $$;

-- AI on for both shops, with room in the allowance.
select public.foundation_turn_module_on(c, 'ai') from unnest(array[pg_temp.id('gr'), pg_temp.id('os')]) c
where not exists (select 1 from public.client_modules m where m.client_id = c and m.module = 'ai' and m.is_on);
insert into public.ai_settings (client_id, monthly_allowance_cents)
select c, 1000 from unnest(array[pg_temp.id('gr'), pg_temp.id('os')]) c
on conflict (client_id) do update set monthly_allowance_cents = 1000;

-- ---------------------------------------------------------------- tables and rights

select has_table('public', 'ai_suggestions', 'ai_suggestions exists');
select ok((select relrowsecurity and relforcerowsecurity from pg_class where oid = 'public.ai_suggestions'::regclass),
          'ai_suggestions: row rules on and forced');
select is((select count(*)::integer from pg_trigger where tgrelid = 'public.ai_suggestions'::regclass and tgname = 'ai_rules'), 1,
          'ai_suggestions: the rules trigger is on (direct writes by app users and every delete refused; tested below)');
select ok(has_function_privilege('service_role', 'public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb, integer, text[])', 'execute')
          and not has_function_privilege('authenticated', 'public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb, integer, text[])', 'execute')
          and not has_function_privilege('anon', 'public.ai_save_suggestions(uuid, uuid, text, text, integer, integer, jsonb, integer, text[])', 'execute'),
          'ai_save_suggestions: our side only');
select ok(has_function_privilege('authenticated', 'public.ai_suggest_context(integer)', 'execute')
          and not has_function_privilege('anon', 'public.ai_suggest_context(integer)', 'execute'),
          'ai_suggest_context: signed-in people');
select is((select prosecdef from pg_proc where oid = 'public.ai_suggest_context(integer)'::regprocedure), false,
          'ai_suggest_context runs as the person (their row rules apply)');
select ok(has_function_privilege('authenticated', 'public.ai_approve_suggestion(uuid)', 'execute')
          and has_function_privilege('authenticated', 'public.ai_skip_suggestion(uuid)', 'execute')
          and has_function_privilege('authenticated', 'public.ai_approve_all(uuid)', 'execute')
          and not has_function_privilege('anon', 'public.ai_approve_all(uuid)', 'execute')
          and not has_function_privilege('service_role', 'public.ai_approve_suggestion(uuid)', 'execute'),
          'approve, skip and approve all: signed-in people only (our side never approves)');
select is((select version from public.module_versions where module = 'ai'), '0.5.0', 'module_versions: ai 0.5.0 (slice 5.2)');

-- ---------------------------------------------------------------- the context, as the person

select pg_temp.sign_in(pg_temp.id('priya'));
select lives_ok($$ insert into pg_temp.t (name, j) values ('ctx', public.ai_suggest_context(10)) $$,
                'context: office reads it');
select pg_temp.sign_out();
select is((select jsonb_array_length(j -> 'days') from pg_temp.t where name = 'ctx'), 10, 'context: 10 work days');
select ok((select bool_and(extract(isodow from d::date) between 1 and 5)
           from pg_temp.t, jsonb_array_elements_text(j -> 'days') d where name = 'ctx'),
          'context: only Monday to Friday');
select ok((select min(d::date) > public.foundation_client_today(pg_temp.id('gr'))
           from pg_temp.t, jsonb_array_elements_text(j -> 'days') d where name = 'ctx'),
          'context: starts after the shop''s today');
select is((select j -> 'work_day' from pg_temp.t where name = 'ctx'),
          '{"starts": "08:00", "ends": "17:00", "days": "Monday to Friday"}'::jsonb, 'context: the work day');
select is((select jsonb_array_length(j -> 'jobs') from pg_temp.t where name = 'ctx'),
          (select count(*)::integer from public.jobs x where x.client_id = pg_temp.id('gr') and x.status = 'open'
             and not exists (select 1 from public.assignments a where a.job_id = x.id)),
          'context: every open job not on the schedule, no others');
select ok(not exists (
            select 1 from pg_temp.t, jsonb_array_elements(j -> 'jobs') jb, jsonb_array_elements(jb -> 'days') dy,
                          jsonb_array_elements(dy -> 'people') pp
            where name = 'ctx' and (pp ->> 'user_id')::uuid not in (select u.id from public.users u where u.client_id = pg_temp.id('gr'))),
          'context: never a person of another business');

-- Context people are exactly scheduling_who_can_do, as Priya.
select pg_temp.sign_in(pg_temp.id('priya'));
select ok((select bool_and(
             (select coalesce(jsonb_agg(w.user_id order by w.user_id), '[]') from public.scheduling_who_can_do((jb ->> 'job_id')::uuid, (dy ->> 'day')::date) w)
             = (select coalesce(jsonb_agg((pp ->> 'user_id')::uuid order by (pp ->> 'user_id')::uuid), '[]') from jsonb_array_elements(dy -> 'people') pp))
           from pg_temp.t, jsonb_array_elements(j -> 'jobs') jb, jsonb_array_elements(jb -> 'days') dy where name = 'ctx'),
          'context: each day''s people are exactly scheduling_who_can_do');
select pg_temp.sign_out();

-- Who may read it.
select pg_temp.sign_in(pg_temp.id('tom'));
select throws_ok($$ select public.ai_suggest_context(10) $$, '42501',
                 'Only an admin or office staff can change the schedule.', 'context: a tech is refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.id('priya'), true);
select throws_ok($$ select public.ai_suggest_context(10) $$, '42501', 'A person has to do this.',
                 'context: an agent''s token is refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.id('priya'));
select throws_ok($$ select public.ai_suggest_context(11) $$, '22023', null, 'context: at most 10 days');
select pg_temp.sign_out();
select throws_ok($$ select public.ai_suggest_context(10) $$, '42501', 'Sign in to your business first.',
                 'context: nobody signed in is refused');

-- Other Shop sees only its own jobs.
select pg_temp.sign_in(pg_temp.id('olive'));
select ok((select coalesce(bool_and((jb ->> 'job_id')::uuid in (select x.id from public.jobs x where x.client_id = pg_temp.id('os'))), true)
           from jsonb_array_elements(public.ai_suggest_context(10) -> 'jobs') jb),
          'context: Other Shop sees only its own jobs');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- a fixture: valid picks

-- Pick job A and job B with a certified person on the first work day that has one (from the
-- context, i.e. scheduling's own answer).
insert into pg_temp.t (name, id, day, j)
select 'pickA', (jb ->> 'job_id')::uuid, (dy ->> 'day')::date, dy -> 'people' -> 0
from pg_temp.t c, jsonb_array_elements(c.j -> 'jobs') with ordinality jb(jb, jn),
     jsonb_array_elements(jb -> 'days') with ordinality dy(dy, dn)
where c.name = 'ctx' and jsonb_array_length(dy -> 'people') > 0 and (jb ->> 'expected_minutes')::integer <= 240
order by jn, dn limit 1;
insert into pg_temp.t (name, id, day, j)
select 'pickB', (jb ->> 'job_id')::uuid, (dy ->> 'day')::date, dy -> 'people' -> 0
from pg_temp.t c, jsonb_array_elements(c.j -> 'jobs') with ordinality jb(jb, jn),
     jsonb_array_elements(jb -> 'days') with ordinality dy(dy, dn)
where c.name = 'ctx' and jsonb_array_length(dy -> 'people') > 0 and (jb ->> 'expected_minutes')::integer <= 240
  and (jb ->> 'job_id')::uuid <> (select id from pg_temp.t where name = 'pickA')
order by jn, dn limit 1;
select isnt((select id from pg_temp.t where name = 'pickB'), null, 'fixture: two open jobs with a certified person');

create function pg_temp.pick(p_name text, p_start text, person uuid default null, day date default null,
                             job uuid default null, reason text default 'Certified and free.')
returns jsonb language sql as $$
  select jsonb_build_object('job_id', coalesce(pick.job, x.id), 'user_id', coalesce(pick.person, (x.j ->> 'user_id')::uuid),
                            'work_on', coalesce(pick.day, x.day), 'start_time', p_start, 'reason', pick.reason)
  from pg_temp.t x where x.name = p_name
$$;

-- ---------------------------------------------------------------- saving: only allowed picks

-- Every kind of bad pick is dropped; the two good ones are kept.
insert into pg_temp.t (name, id, n)
select 'press1', s.agent_log_id, s.saved * 100 + s.dropped
from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'), jsonb_build_array(
  pg_temp.pick('pickA', '08:00'),
  pg_temp.pick('pickB', '13:00'),
  pg_temp.pick('pickA', '10:00'),                                                   -- same job twice
  pg_temp.pick('pickB', '13:00', person => pg_temp.id('otto')),                     -- another business's person
  pg_temp.pick('pickB', '13:00', job => gen_random_uuid()),                         -- made-up job
  pg_temp.pick('pickB', '13:00', job => (select x.id from public.jobs x where x.client_id = pg_temp.id('gr') and x.status = 'cancelled' limit 1)),
  pg_temp.pick('pickB', '07:30'),                                                   -- before the work day
  pg_temp.pick('pickB', '16:30'),                                                   -- ends after the work day
  pg_temp.pick('pickB', '25:00'),                                                   -- not a real time
  pg_temp.pick('pickB', 'noon'),                                                    -- not a real time
  pg_temp.pick('pickB', '13:00', day => public.foundation_client_today(pg_temp.id('gr')) - 1),   -- a past day
  pg_temp.pick('pickB', '13:00', day => (select min(d) from public.ai_work_days(pg_temp.id('gr'), 11) d
                                          where d > (select max(x) from public.ai_work_days(pg_temp.id('gr'), 10) x))), -- day 11
  pg_temp.pick('pickB', '13:00', reason => '   '),                                  -- no reason
  jsonb_build_object('job_id', 'not-a-uuid', 'user_id', pg_temp.id('aaron'), 'work_on', '2026-12-21', 'start_time', '09:00', 'reason', 'x'),
  '"just text"'::jsonb
)) s;
select is((select n from pg_temp.t where name = 'press1'), 213, 'save: 2 kept, 13 dropped');
select is((select count(*)::integer from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press1')), 2,
          'save: exactly the two allowed picks are stored');
select ok((select bool_and(s.status = 'proposed' and s.decided_at is null) from public.ai_suggestions s
           where s.agent_log_id = pg_temp.id('press1')), 'save: stored as proposed');
select is((select s.expected_minutes from public.ai_suggestions s
           where s.agent_log_id = pg_temp.id('press1') and s.job_id = pg_temp.id('pickA')),
          (select t.usual_labour_minutes from public.jobs x join public.job_types t on t.id = x.job_type_id
           where x.id = pg_temp.id('pickA')),
          'save: the expected time is the job type''s usual minutes, not the model''s');
select is((select (l.kind, l.status, l.question, l.row_count, l.cost_cents, l.user_id)::text from public.agent_log l
           where l.id = pg_temp.id('press1')),
          ('suggest', 'suggested', 'Suggest techs', 2, 1, pg_temp.id('priya'))::text,
          'save: one log row for the press: who, how many saved, the cost');
select matches((select l.reason from public.agent_log l where l.id = pg_temp.id('press1')),
               '^dropped 13: ', 'save: the log says how many were dropped, and why');
select ok((select l.reason from public.agent_log l where l.id = pg_temp.id('press1'))
          like '%not an active person of this business%'
          and (select l.reason from public.agent_log l where l.id = pg_temp.id('press1')) like '%outside the work day%'
          and (select l.reason from public.agent_log l where l.id = pg_temp.id('press1')) like '%the same job twice%',
          'save: the reasons are named');

-- Overlap with a timed booking and with an earlier pick of the same press.
update public.assignments a set start_time = '09:00', expected_minutes = 60
where a.job_id = (select a2.job_id from public.assignments a2 join public.jobs x on x.id = a2.job_id
                  where a2.client_id = pg_temp.id('gr') and x.status = 'scheduled' limit 1)
returning a.user_id, a.work_on;
insert into pg_temp.t (name, id, day)
select 'booked', a.user_id, a.work_on from public.assignments a where a.start_time = '09:00' and a.client_id = pg_temp.id('gr') limit 1;
select is((select s.dropped from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'), jsonb_build_array(
             jsonb_build_object('job_id', pg_temp.id('pickA'), 'user_id', (select id from pg_temp.t where name = 'booked'),
                                'work_on', (select day from pg_temp.t where name = 'booked'), 'start_time', '09:30', 'reason', 'x'))) s),
          1, 'save: a time that overlaps a booked timed job is dropped');
select is((select s.saved * 100 + s.dropped from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'), jsonb_build_array(
             pg_temp.pick('pickA', '08:00'),
             pg_temp.pick('pickB', '08:30', person => (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'pickA'),
                                        day => (select day from pg_temp.t where name = 'pickA')))) s),
          101, 'save: two picks of one press for one person at overlapping times: the second is dropped');

-- Statuses with no picks; misuse.
select is((select s.saved * 100 + s.dropped from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'), '[]', 'over_allowance') s), 0,
          'save: an over-allowance press is logged with no picks');
select throws_ok($$ select * from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'),
                    jsonb_build_array(pg_temp.pick('pickA', '08:00')), 'error') $$, '22023', null,
                 'save: only a suggested press has picks');
select throws_ok($$ select * from pg_temp.save(pg_temp.id('gr'), pg_temp.id('olive'), '[]') $$, '42501',
                 'This record belongs to another business.', 'save: the person must be of that business');
select pg_temp.sign_in(pg_temp.id('priya'));
select throws_ok($$ select public.ai_save_suggestions(pg_temp.id('gr'), pg_temp.id('priya'), 'suggested', null, 0, 0, '[]') $$,
                 '42501', null, 'save: an app user can''t save suggestions');
select throws_ok($$ insert into public.ai_suggestions (client_id, agent_log_id, job_id, user_id, work_on, start_time, expected_minutes, reason)
                    values (pg_temp.id('gr'), pg_temp.id('press1'), pg_temp.id('pickA'), pg_temp.id('aaron'), current_date, '09:00', 60, 'x') $$,
                 '42501', null, 'an app user can''t add a suggestion directly');
select throws_ok($$ update public.ai_suggestions set status = 'approved' $$, '42501', null,
                 'an app user can''t change a suggestion directly');
select throws_ok($$ delete from public.ai_suggestions $$, '42501', null,
                 'an app user can''t delete a suggestion');
select pg_temp.sign_out();
set local role service_role;
select throws_ok($$ update public.ai_suggestions set status = 'approved', decided_by = pg_temp.id('priya'), decided_at = now()
                    where agent_log_id = pg_temp.id('press1') $$, '42501', null,
                 'our side never decides directly: approving is a person''s');
select throws_ok($$ delete from public.ai_suggestions where agent_log_id = pg_temp.id('press1') $$, '42501', null,
                 'our side never deletes a suggestion');
reset role;

-- ---------------------------------------------------------------- who reads suggestions

select pg_temp.sign_in(pg_temp.id('priya'));
select ok((select count(*) from public.ai_suggestion_v1 v where v.agent_log_id = pg_temp.id('press1')) = 2,
          'ai_suggestion_v1: the office sees its shop''s suggestions');
select isnt((select v.person_name from public.ai_suggestion_v1 v where v.job_id = pg_temp.id('pickA') and v.agent_log_id = pg_temp.id('press1')),
            null, 'ai_suggestion_v1: with the job number and person''s name');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.id('tom'));
select is((select count(*)::integer from public.ai_suggestion_v1), 0, 'a tech sees no suggestions');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.id('olive'));
select is((select count(*)::integer from public.ai_suggestion_v1 v where v.agent_log_id = pg_temp.id('press1')), 0,
          'Other Shop never sees Grand River''s suggestions');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- approving and skipping

insert into pg_temp.t (name, id) select 'sugA', s.id from public.ai_suggestions s
  where s.agent_log_id = pg_temp.id('press1') and s.job_id = pg_temp.id('pickA');
insert into pg_temp.t (name, id) select 'sugB', s.id from public.ai_suggestions s
  where s.agent_log_id = pg_temp.id('press1') and s.job_id = pg_temp.id('pickB');

select pg_temp.sign_in(pg_temp.id('tom'));
select throws_ok($$ select * from public.ai_approve_suggestion(pg_temp.id('sugA')) $$, '42501',
                 'Only an admin or office staff can change the schedule.', 'approve: a tech is refused');
select throws_ok($$ select public.ai_skip_suggestion(pg_temp.id('sugA')) $$, '42501',
                 'Only an admin or office staff can change the schedule.', 'skip: a tech is refused');
select throws_ok($$ select * from public.ai_approve_all(pg_temp.id('press1')) $$, '42501',
                 'Only an admin or office staff can change the schedule.', 'approve all: a tech is refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.id('priya'), true);
select throws_ok($$ select * from public.ai_approve_suggestion(pg_temp.id('sugA')) $$, '42501',
                 'A person has to do this.', 'approve: an agent''s token is refused');
select throws_ok($$ select public.ai_skip_suggestion(pg_temp.id('sugA')) $$, '42501',
                 'A person has to do this.', 'skip: an agent''s token is refused');
select throws_ok($$ select * from public.ai_approve_all(pg_temp.id('press1')) $$, '42501',
                 'A person has to do this.', 'approve all: an agent''s token is refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.id('olive'));
select throws_ok($$ select * from public.ai_approve_suggestion(pg_temp.id('sugA')) $$, '42501',
                 'This record belongs to another business.', 'approve: another business''s suggestion is refused');
select throws_ok($$ select * from public.ai_approve_all(pg_temp.id('press1')) $$, '42501',
                 'This record belongs to another business.', 'approve all: another business''s press is refused');
select pg_temp.sign_out();
select is((select s.status from public.ai_suggestions s where s.id = pg_temp.id('sugA')), 'proposed',
          'refusals changed nothing');

-- Approve A: exactly the assignment scheduling_assign makes.
select pg_temp.sign_in(pg_temp.id('priya'));
select is((select (r.status, r.message)::text from public.ai_approve_suggestion(pg_temp.id('sugA')) r),
          ('approved', null)::text, 'approve: a valid suggestion is scheduled');
select pg_temp.sign_out();
select is((select (a.user_id, a.work_on, a.start_time, a.expected_minutes, a.assigned_by)::text
           from public.assignments a where a.job_id = pg_temp.id('pickA')),
          (select (s.user_id, s.work_on, s.start_time, s.expected_minutes, pg_temp.id('priya'))::text
           from public.ai_suggestions s where s.id = pg_temp.id('sugA')),
          'approve: the assignment is the suggestion, made by the person who approved');
select is((select x.status from public.jobs x where x.id = pg_temp.id('pickA')), 'scheduled',
          'approve: the job is marked scheduled (scheduling_assign''s own step)');
select is((select (s.status, s.decided_by)::text from public.ai_suggestions s where s.id = pg_temp.id('sugA')),
          ('approved', pg_temp.id('priya'))::text, 'approve: logged with who approved');
select isnt((select s.decided_at from public.ai_suggestions s where s.id = pg_temp.id('sugA')), null,
            'approve: and when');
select pg_temp.sign_in(pg_temp.id('priya'));
select throws_ok($$ select * from public.ai_approve_suggestion(pg_temp.id('sugA')) $$, '23514',
                 'This suggestion was already decided.', 'approve: twice is refused');
select throws_ok($$ select public.ai_skip_suggestion(pg_temp.id('sugA')) $$, '23514',
                 'This suggestion was already decided.', 'skip: a decided one is refused');
-- Skip B.
select lives_ok($$ select public.ai_skip_suggestion(pg_temp.id('sugB')) $$, 'skip: the office skips one');
select pg_temp.sign_out();
select is((select (s.status, s.decided_by)::text from public.ai_suggestions s where s.id = pg_temp.id('sugB')),
          ('skipped', pg_temp.id('priya'))::text, 'skip: logged with who');
select ok(not exists (select 1 from public.assignments a where a.job_id = pg_temp.id('pickB')),
          'skip: nothing scheduled');

-- Nobody deletes, not even our side.
select throws_ok($$ delete from public.ai_suggestions where id = pg_temp.id('sugB') $$, '42501', null,
                 'nobody deletes a suggestion');

-- ---------------------------------------------------------------- stale on approval

-- A press with B again; then B is scheduled by hand meanwhile: approving marks it stale.
insert into pg_temp.t (name, id)
select 'press2', s.agent_log_id from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'),
  jsonb_build_array(pg_temp.pick('pickB', '13:00'))) s;
insert into pg_temp.t (name, id) select 'sugB2', s.id from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press2');
select pg_temp.sign_in(pg_temp.id('priya'));
select lives_ok($$ select public.scheduling_assign(pg_temp.id('pickB'), (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'pickB'),
                                                     (select day from pg_temp.t where name = 'pickB'), '15:00', 60) $$,
                'fixture: job B scheduled by hand meanwhile');
select is((select (r.status, r.message)::text from public.ai_approve_suggestion(pg_temp.id('sugB2')) r),
          ('stale', 'This suggestion is out of date. Press Suggest techs again.')::text,
          'approve: the job was scheduled meanwhile: stale, with the SPEC''s words');
select pg_temp.sign_out();
select is((select (a.start_time, a.expected_minutes)::text from public.assignments a where a.job_id = pg_temp.id('pickB')),
          ('15:00:00', 60)::text, 'stale: the hand-made assignment is untouched');
select is((select s.status from public.ai_suggestions s where s.id = pg_temp.id('sugB2')), 'stale', 'stale: logged');

-- Certification expired after the suggestion: certifications warn, never block (slice 5.2): approved,
-- scheduled, and the approver gets scheduling's warning.
-- (A fresh job C with a certified person; then that person's certifications end yesterday.)
insert into pg_temp.t (name, id, day, j)
select 'pickC', (jb ->> 'job_id')::uuid, (dy ->> 'day')::date, dy -> 'people' -> 0
from pg_temp.t c, jsonb_array_elements(c.j -> 'jobs') with ordinality jb(jb, jn),
     jsonb_array_elements(jb -> 'days') with ordinality dy(dy, dn)
where c.name = 'ctx' and jsonb_array_length(dy -> 'people') > 0 and (jb ->> 'expected_minutes')::integer <= 240
  and (jb ->> 'job_id')::uuid not in (pg_temp.id('pickA'), pg_temp.id('pickB'))
  and exists (select 1 from public.jobs x join public.job_type_certifications k on k.job_type_id = x.job_type_id
              where x.id = (jb ->> 'job_id')::uuid)
order by jn, dn limit 1;
insert into pg_temp.t (name, id)
select 'press3', s.agent_log_id from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'),
  jsonb_build_array(pg_temp.pick('pickC', '08:00'))) s;
select is((select count(*)::integer from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press3')), 1,
          'fixture: job C suggested');
update public.person_certifications pc set issued_on = least(pc.issued_on, public.foundation_client_today(pg_temp.id('gr')) - 30),
                                           expires_on = public.foundation_client_today(pg_temp.id('gr')) - 1
where pc.user_id = (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'pickC');
select pg_temp.sign_in(pg_temp.id('priya'));
select is((select (r.status, r.message)::text from public.ai_approve_suggestion(
             (select s.id from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press3'))) r),
          ('approved', 'Warning: ' || public.scheduling_cert_sentence(
             (select u.full_name from public.users u where u.id = (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'pickC')),
             (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'pickC'),
             (select array_agg(k.kind_id order by k.kind_id) from public.jobs x join public.job_type_certifications k on k.job_type_id = x.job_type_id
               where x.id = pg_temp.id('pickC')),
             (select day from pg_temp.t where name = 'pickC')))::text,
          'approve: the certification expired meanwhile: approved, with scheduling''s warning');
select pg_temp.sign_out();
select ok(exists (select 1 from public.assignments a where a.job_id = pg_temp.id('pickC') and a.start_time = '08:00'
                 and a.user_id = (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'pickC')),
          'approve: the person is scheduled anyway (warn, never block)');
select is((select x.status from public.jobs x where x.id = pg_temp.id('pickC')), 'scheduled', 'approve: job C is scheduled');

-- ---------------------------------------------------------------- approve all

-- One press with up to 4 jobs (each on a different work day, so none clash). Then, meanwhile:
-- job 1 is scheduled by hand, and job 2's person gets another timed job at the same time.
-- Approve all: those two are stale, the rest scheduled; another press's suggestion is untouched.
do $$
declare
  jb jsonb; dy jsonb; r integer := 0;
  -- Days already holding a timed job of this test (A approved at 08:00, B by hand, the 09:00 booking).
  used date[] := (select array_agg(x.day) from pg_temp.t x where x.name in ('pickA', 'pickB', 'booked'));
begin
  for jb in select x from pg_temp.t c, jsonb_array_elements(c.j -> 'jobs') x
            where c.name = 'ctx' and (x ->> 'expected_minutes')::integer <= 240
              and (x ->> 'job_id')::uuid not in (pg_temp.id('pickA'), pg_temp.id('pickB'), pg_temp.id('pickC')) loop
    exit when r = 4;
    for dy in select y from jsonb_array_elements(jb -> 'days') y loop
      if jsonb_array_length(dy -> 'people') > 0 and not ((dy ->> 'day')::date = any (used)) then
        r := r + 1;
        used := used || (dy ->> 'day')::date;
        insert into pg_temp.t (name, id, day, j, n)
        values ('all' || r, (jb ->> 'job_id')::uuid, (dy ->> 'day')::date, dy -> 'people' -> 0, r);
        exit;
      end if;
    end loop;
  end loop;
end $$;select ok((select count(*) from pg_temp.t where name like 'all%') >= 3, 'fixture: at least 3 jobs for approve all');
insert into pg_temp.t (name, id, n)
select 'press4', s.agent_log_id, s.saved from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'),
  (select jsonb_agg(pg_temp.pick(name, '08:00')) from pg_temp.t where name like 'all%')) s;
select is((select n from pg_temp.t where name = 'press4'), (select count(*)::integer from pg_temp.t where name like 'all%'),
          'fixture: every approve-all pick saved');
-- Another press, still proposed: a job none of the above use (job C is scheduled now, slice 5.2).
insert into pg_temp.t (name, id, day, j)
select 'pickE', (jb ->> 'job_id')::uuid, (dy ->> 'day')::date, dy -> 'people' -> 0
from pg_temp.t c, jsonb_array_elements(c.j -> 'jobs') with ordinality jb(jb, jn),
     jsonb_array_elements(jb -> 'days') with ordinality dy(dy, dn)
where c.name = 'ctx' and jsonb_array_length(dy -> 'people') > 0 and (jb ->> 'expected_minutes')::integer <= 240
  and (jb ->> 'job_id')::uuid not in (select x.id from pg_temp.t x where x.name in ('pickA', 'pickB', 'pickC') or x.name like 'all%')
  and (dy ->> 'day')::date not in (select x.day from pg_temp.t x where x.day is not null)
order by jn, dn limit 1;
insert into pg_temp.t (name, id)
select 'press5', s.agent_log_id from pg_temp.save(pg_temp.id('gr'), pg_temp.id('priya'),
  jsonb_build_array(pg_temp.pick('pickE', '08:00'))) s;

-- Meanwhile 1: job all1 scheduled by hand.
select pg_temp.sign_in(pg_temp.id('priya'));
select lives_ok($$ select public.scheduling_assign(pg_temp.id('all1'), (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'all1'),
                                                     (select day from pg_temp.t where name = 'all1'), null, null) $$,
                'fixture: job all1 scheduled by hand meanwhile');
select pg_temp.sign_out();
-- Meanwhile 2: all2's person gets another timed job at 08:30 that day.
update public.assignments a
set user_id = (select (j ->> 'user_id')::uuid from pg_temp.t where name = 'all2'),
    work_on = (select day from pg_temp.t where name = 'all2'), start_time = '08:30', expected_minutes = 30
where a.job_id = (select a2.job_id from public.assignments a2 join public.jobs x on x.id = a2.job_id
                  where a2.client_id = pg_temp.id('gr') and x.status = 'scheduled'
                    and a2.job_id not in (pg_temp.id('pickA'), pg_temp.id('pickB'), pg_temp.id('all1'))
                  order by a2.job_id limit 1);

select pg_temp.sign_in(pg_temp.id('priya'));
select is((select (r.scheduled, r.stale)::text from public.ai_approve_all(pg_temp.id('press4')) r),
          ((select count(*)::integer - 2 from pg_temp.t where name like 'all%'), 2)::text,
          'approve all: each re-checked on its own; the two out of date are stale, the rest scheduled');
select is((select (r.scheduled, r.stale)::text from public.ai_approve_all(pg_temp.id('press4')) r),
          (0, 0)::text, 'approve all: a second press does nothing (nothing still proposed)');
select pg_temp.sign_out();
select is((select s.status from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press4') and s.job_id = pg_temp.id('all1')),
          'stale', 'approve all: the job scheduled meanwhile is stale');
select is((select (a.start_time, a.expected_minutes)::text from public.assignments a where a.job_id = pg_temp.id('all1')),
          (null::time, null::integer)::text, 'approve all: the hand-made assignment is untouched');
select is((select s.status from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press4') and s.job_id = pg_temp.id('all2')),
          'stale', 'approve all: a time booked by someone else meanwhile is stale');
select ok(not exists (select 1 from public.assignments a where a.job_id = pg_temp.id('all2')),
          'approve all: the clashing one is not scheduled');
select ok((select bool_and(s.status = 'approved' and s.decided_by = pg_temp.id('priya')
                           and exists (select 1 from public.assignments a where a.job_id = s.job_id and a.start_time = '08:00'))
           from public.ai_suggestions s
           where s.agent_log_id = pg_temp.id('press4') and s.job_id not in (pg_temp.id('all1'), pg_temp.id('all2'))),
          'approve all: the rest are scheduled at their times, logged with who approved');
select is((select s.status from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press5')), 'proposed',
          'approve all: only that press''s suggestions are touched');

-- ---------------------------------------------------------------- usage

select is((select count(*)::integer from public.ai_question_v1 q where q.question = 'Suggest techs'), 0,
          'ai_question_v1 shows questions only, not presses');
select pg_temp.sign_in(pg_temp.id('dana'));
select ok((select used_cents from public.ai_my_usage()) >= 1,
          'a press counts against the allowance');
select is((select u.questions from public.ai_usage_by_person() u where u.user_id = pg_temp.id('priya')),
          (select count(*)::integer from public.agent_log l where l.user_id = pg_temp.id('priya') and l.kind = 'question'
             and l.month = date_trunc('month', public.foundation_client_today(pg_temp.id('gr')))::date),
          'usage by person: "questions" counts questions only');
select pg_temp.sign_out();

select * from finish();
rollback;