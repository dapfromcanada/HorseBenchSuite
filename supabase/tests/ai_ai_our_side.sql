-- ai: "our side" from the request, not current_user (oversight/AUDIT_LOG.md P5-3; foundation's
-- foundation_request_is_app(), 0.14.0). Inside a security definer function current_user is the
-- owner (postgres), so a guard asking "current_user in (anon, authenticated)" let an app user's
-- request through. Here a definer function (standing in for any future one) is run:
--   - as Tom (claims role authenticated): adding to agent_log, changing ai_settings and adding to
--     ai_suggestions are refused, with the guards' own words;
--   - with the service key (claims role service_role) and with no claims (migrations, the seed):
--     they still work;
--   - deciding a suggestion still works through ai's own definer functions (they check the person
--     first): Priya skips one.
-- Everything is rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.as_claims(role text, uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', role)::text, true);
  execute format('set local role %I', role);
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

-- Grand River: Dana admin ...0001, Priya office ...0002, Tom tech ...0005.
create table pg_temp.t (name text primary key, id uuid);
grant all on pg_temp.t to public;
insert into pg_temp.t (name, id) values
  ('gr', 'd1000000-0000-4000-8000-000000000000'), ('priya', 'd1000000-0000-4000-8000-000000000002'),
  ('tom', 'd1000000-0000-4000-8000-000000000005');
create function pg_temp.id(p_name text) returns uuid language sql as $$ select x.id from pg_temp.t x where x.name = p_name $$;
insert into pg_temp.t (name, id)
select 'press', l.id from public.agent_log l where l.client_id = pg_temp.id('gr') and l.kind = 'suggest'
order by l.created_at limit 1;
insert into pg_temp.t (name, id)
select 'sug', s.id from public.ai_suggestions s
where s.agent_log_id = pg_temp.id('press') and s.status = 'proposed' order by s.work_on, s.start_time, s.id limit 1;
insert into pg_temp.t (name, id)
select 'job', s.job_id from public.ai_suggestions s where s.id = pg_temp.id('sug');

-- Definer functions owned by postgres: inside them current_user is postgres, whoever calls.
create function pg_temp.add_log(note text) returns void language sql security definer set search_path = '' as $$
  insert into public.agent_log (client_id, user_id, kind, question, status)
  values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005', 'question', note, 'answered')
$$;
create function pg_temp.raise_allowance() returns void language sql security definer set search_path = '' as $$
  update public.ai_settings set monthly_allowance_cents = monthly_allowance_cents + 1
  where client_id = 'd1000000-0000-4000-8000-000000000000'
$$;
create function pg_temp.add_suggestion() returns void language sql security definer set search_path = '' as $$
  insert into public.ai_suggestions (client_id, agent_log_id, job_id, user_id, work_on, start_time, expected_minutes, reason)
  select s.client_id, s.agent_log_id, s.job_id, s.user_id, s.work_on, s.start_time, s.expected_minutes, 'Planted.'
  from public.ai_suggestions s where s.id = (select x.id from pg_temp.t x where x.name = 'sug')
$$;
grant execute on function pg_temp.add_log(text), pg_temp.raise_allowance(), pg_temp.add_suggestion()
  to authenticated, service_role;

create temporary table before as select
  (select count(*) from public.agent_log) as logs,
  (select monthly_allowance_cents from public.ai_settings where client_id = 'd1000000-0000-4000-8000-000000000000') as allowance,
  (select count(*) from public.ai_suggestions) as sugs;
grant select on before to public;

-- ---------------------------------------------------------------- an app user, inside a definer

select pg_temp.as_claims('authenticated', pg_temp.id('tom'));
select throws_ok($$select pg_temp.add_log('Planted by Tom.')$$,
  '42501', 'The AI log can''t be changed.', 'Tom, through a definer function, can''t add to the AI log');
select throws_ok('select pg_temp.raise_allowance()',
  '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.', 'nor change the AI allowance');
select throws_ok('select pg_temp.add_suggestion()',
  '42501', 'Use Suggest techs to change suggestions.', 'nor add a suggestion');
select pg_temp.sign_out();

-- Claims with no role, or a role we don't know: app (fail closed).
select set_config('request.jwt.claims', json_build_object('sub', pg_temp.id('tom'))::text, true);
select throws_ok($$select pg_temp.add_log('No role.')$$,
  '42501', 'The AI log can''t be changed.', 'claims with no role count as an app user');
select pg_temp.sign_out();

select is((select count(*) from public.agent_log), (select logs from before), 'nothing was added to the AI log');
select is((select monthly_allowance_cents from public.ai_settings where client_id = pg_temp.id('gr')),
          (select allowance from before), 'the allowance is unchanged');
select is((select count(*) from public.ai_suggestions), (select sugs from before), 'no suggestion was added');

-- ---------------------------------------------------------------- our side still works

select pg_temp.as_claims('service_role', null);
select lives_ok($$select pg_temp.add_log('By our side (service key).')$$, 'the service key adds to the AI log');
select lives_ok('select pg_temp.add_suggestion()', 'and adds a suggestion');
select lives_ok('select pg_temp.raise_allowance()', 'and changes the allowance');
select pg_temp.sign_out();
select lives_ok($$select pg_temp.add_log('By our side (no claims).')$$, 'no claims (migrations, the seed) adds to the AI log');
select is((select count(*) from public.agent_log), (select logs from before) + 2, 'both our-side rows are there');

-- ---------------------------------------------------------------- deciding still works

select pg_temp.as_claims('authenticated', pg_temp.id('priya'));
select lives_ok(format('select public.ai_skip_suggestion(%L)', pg_temp.id('sug')),
  'Priya still skips a suggestion through ai''s own definer function');
select pg_temp.sign_out();
select is((select status from public.ai_suggestions where id = pg_temp.id('sug')), 'skipped', 'saved as skipped');

select * from finish();
rollback;
