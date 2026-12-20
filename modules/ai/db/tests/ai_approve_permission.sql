-- ai, Phase 5 slice 5.1 (Derek, 2026-12-19; SPEC "Phase 5, slice 5.1: roles and switches"):
-- approving and skipping AI suggestions ask foundation_caller_can('ai_approve') instead of "is this
-- person admin or office?". With no switches set, everyone can do what they could before (the
-- other test files, unchanged, prove that). Here, both ways, on the seed's own Grand River press:
--   - a tech switched on may skip; approving also books the job, so it needs scheduling's own
--     check too, and without it is refused first (the suggestion stays Suggested, not "out of date");
--   - an office person switched off (their own switch, or the shop's default for office) is refused
--     approve, skip and approve all, with a plain sentence, and nothing changes;
--   - an admin always may;
--   - what doesn't move: pressing Suggest techs and reading suggestions stay admin and office.
-- Switches are put in as postgres (the database's own path); everything is rolled back.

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

create table pg_temp.t (name text primary key, id uuid);
grant all on pg_temp.t to public;
insert into pg_temp.t (name, id) values
  ('gr', 'd1000000-0000-4000-8000-000000000000'), ('dana', 'd1000000-0000-4000-8000-000000000001'),
  ('priya', 'd1000000-0000-4000-8000-000000000002'), ('tom', 'd1000000-0000-4000-8000-000000000005');
create function pg_temp.id(p_name text) returns uuid language sql as $$ select x.id from pg_temp.t x where x.name = p_name $$;
create function pg_temp.status(p_name text) returns text language sql security definer as $$
  select s.status from public.ai_suggestions s where s.id = pg_temp.id(p_name) $$;
grant execute on function pg_temp.status(text) to public;

-- Grand River's seeded press and its two proposals.
insert into pg_temp.t (name, id)
select 'press', l.id from public.agent_log l where l.client_id = pg_temp.id('gr') and l.kind = 'suggest'
order by l.created_at limit 1;
insert into pg_temp.t (name, id)
select 'sug' || row_number() over (order by s.work_on, s.start_time, s.id), s.id from public.ai_suggestions s
where s.agent_log_id = pg_temp.id('press') and s.status = 'proposed';
select isnt(pg_temp.id('sug2'), null, 'the seed has two proposed Grand River suggestions');

select is((select count(*) from public.person_permissions
           where client_id = pg_temp.id('gr') and permission = 'ai_approve')
          + (select count(*) from public.client_role_permissions
           where client_id = pg_temp.id('gr') and permission = 'ai_approve'),
          0::bigint, 'the fake shop starts with no ai_approve switches or shop defaults');

-- ---------------------------------------------------------------- a tech: off by default, then on

select pg_temp.sign_in(pg_temp.id('tom'));
select ok(not public.foundation_caller_can('ai_approve'), 'Tom (tech) has ai_approve off by default');
select throws_ok(format('select public.ai_skip_suggestion(%L)', pg_temp.id('sug1')),
  '42501', 'Only an admin or office staff can change the schedule.', 'Tom (tech, default) is refused Skip, as before');
select pg_temp.sign_out();

insert into public.person_permissions (client_id, user_id, permission, is_on)
values (pg_temp.id('gr'), pg_temp.id('tom'), 'ai_approve', true);

select pg_temp.sign_in(pg_temp.id('tom'));
select ok(public.foundation_caller_can('ai_approve'), 'Tom (tech) has ai_approve switched on');
select lives_ok(format('select public.ai_skip_suggestion(%L)', pg_temp.id('sug1')),
  'Tom (tech, switched on) skips a suggestion');
select ok(not public.scheduling_caller_can_change(), 'Tom may not change the schedule (scheduling''s own check)');
select throws_ok(format('select * from public.ai_approve_suggestion(%L)', pg_temp.id('sug2')),
  '42501', 'Only an admin or office staff can change the schedule.',
  'Tom (switched on, but not for the schedule) is refused Approve before anything is booked');
select throws_ok(format('select * from public.ai_approve_all(%L)', pg_temp.id('press')),
  '42501', 'Only an admin or office staff can change the schedule.',
  'and Approve all the same way');
-- What doesn't move: pressing and reading stay admin and office.
select throws_ok('select public.ai_suggest_context(10)',
  '42501', 'Only an admin or office staff can change the schedule.', 'Tom (switched on) still can''t press Suggest techs');
select is((select count(*) from public.ai_suggestion_v1), 0::bigint, 'Tom (switched on) still reads no suggestions');
select pg_temp.sign_out();

select is(pg_temp.status('sug1'), 'skipped', 'the skip was saved');
select is((select decided_by from public.ai_suggestions where id = pg_temp.id('sug1')), pg_temp.id('tom'),
          'and names Tom');
select is(pg_temp.status('sug2'), 'proposed', 'the refused approve left the other one Suggested, not out of date');

-- ---------------------------------------------------------------- an office person switched off

insert into public.person_permissions (client_id, user_id, permission, is_on)
values (pg_temp.id('gr'), pg_temp.id('priya'), 'ai_approve', false);

select pg_temp.sign_in(pg_temp.id('priya'));
select ok(not public.foundation_caller_can('ai_approve'), 'Priya (office) has ai_approve switched off');
select throws_ok(format('select * from public.ai_approve_suggestion(%L)', pg_temp.id('sug2')),
  '42501', 'You can''t approve AI suggestions. Ask an admin to turn it on for you.', 'Priya (switched off) is refused Approve');
select throws_ok(format('select public.ai_skip_suggestion(%L)', pg_temp.id('sug2')),
  '42501', 'You can''t approve AI suggestions. Ask an admin to turn it on for you.', 'and Skip');
select throws_ok(format('select * from public.ai_approve_all(%L)', pg_temp.id('press')),
  '42501', 'You can''t approve AI suggestions. Ask an admin to turn it on for you.', 'and Approve all');
select lives_ok('select public.ai_suggest_context(10)', 'Priya (switched off) can still press Suggest techs (SPEC: unchanged)');
select is((select count(*) from public.ai_suggestion_v1 where id = pg_temp.id('sug2')), 1::bigint,
          'and still reads the suggestions');
select pg_temp.sign_out();
select is(pg_temp.status('sug2'), 'proposed', 'nothing changed');

-- The shop's default for office, with Priya's own switch back to "use the default".
delete from public.person_permissions where user_id = pg_temp.id('priya') and permission = 'ai_approve';
insert into public.client_role_permissions (client_id, role, permission, is_on)
values (pg_temp.id('gr'), 'office', 'ai_approve', false);
select pg_temp.sign_in(pg_temp.id('priya'));
select throws_ok(format('select public.ai_skip_suggestion(%L)', pg_temp.id('sug2')),
  '42501', 'You can''t approve AI suggestions. Ask an admin to turn it on for you.',
  'Priya is refused when the shop''s default for office is off');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- an admin always may

select pg_temp.sign_in(pg_temp.id('dana'));
select ok(public.foundation_caller_can('ai_approve'), 'Dana (admin) has ai_approve');
select is((select status from public.ai_approve_suggestion(pg_temp.id('sug2'))), 'approved',
          'Dana (admin) approves: the job is booked');
select pg_temp.sign_out();
select is(pg_temp.status('sug2'), 'approved', 'saved as approved');

select is((select version from public.module_versions where module = 'ai'), '0.5.0', 'module_versions: ai 0.5.0 (slice 5.2)');

select * from finish();
rollback;
