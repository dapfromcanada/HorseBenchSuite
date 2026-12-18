-- ai: Suggest techs refusals the overseer's audit found untested (oversight/AUDIT_LOG.md T5, T6,
-- T7, T11), on the seed's own suggestions (shell's seed: one press per shop).
--   T5  AI off: the context, approve, skip and approve all are refused; nothing changes.
--   T6  Another business's suggestion: skip, approve and approve all are refused; nothing changes.
--   T7  The job was cancelled after the press (SPEC "Still valid"): approve marks it stale, with
--       the SPEC's words, and schedules nothing; approve all counts it stale.
--   T11 Every ai client table has seed rows for BOTH fake shops (foundation's isolation test
--       skips Other Shop for ai tables, because AI is off there, so a lost row would go unnoticed).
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

create table pg_temp.t (name text primary key, id uuid);
grant all on pg_temp.t to public;
insert into pg_temp.t (name, id) values
  ('gr', 'd1000000-0000-4000-8000-000000000000'), ('priya', 'd1000000-0000-4000-8000-000000000002'),
  ('dana', 'd1000000-0000-4000-8000-000000000001'),
  ('os', 'd2000000-0000-4000-8000-000000000000'), ('olive', 'd2000000-0000-4000-8000-000000000001');
create function pg_temp.id(p_name text) returns uuid language sql as $$ select x.id from pg_temp.t x where x.name = p_name $$;

-- Grand River's seeded press and one of its proposals.
insert into pg_temp.t (name, id)
select 'press', l.id from public.agent_log l where l.client_id = pg_temp.id('gr') and l.kind = 'suggest'
order by l.created_at limit 1;
insert into pg_temp.t (name, id)
select 'sug', s.id from public.ai_suggestions s
where s.agent_log_id = pg_temp.id('press') and s.status = 'proposed' order by s.work_on, s.start_time limit 1;
select isnt(pg_temp.id('sug'), null, 'the seed has a proposed Grand River suggestion to work on');

-- ---------------------------------------------------------------- T11: seed rows in both shops

select ok(exists (select 1 from public.agent_log x where x.client_id = pg_temp.id(s.shop))
          and exists (select 1 from public.ai_settings x where x.client_id = pg_temp.id(s.shop))
          and exists (select 1 from public.ai_suggestions x where x.client_id = pg_temp.id(s.shop)),
          format('the seed has agent_log, ai_settings and ai_suggestions rows for %s', s.label))
from (values ('gr', 'Grand River'), ('os', 'Other Shop')) s(shop, label);

-- Every ai client table, including any added later, has rows for both shops.
select ok(public.foundation_client_today(pg_temp.id('gr')) is not null, 'Grand River has a today');
create function pg_temp.ai_client_tables() returns setof regclass language sql as $$
  select c.oid::regclass from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r'
    and (c.relname like 'ai\_%' or c.relname = 'agent_log')
    and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
$$;
select is((select count(*)::integer from pg_temp.ai_client_tables()), 3,
          'ai has 3 client tables (agent_log, ai_settings, ai_suggestions); a new one needs seed rows here');
create function pg_temp.has_rows(tbl regclass, client uuid) returns boolean language plpgsql as $$
declare found boolean;
begin
  execute format('select exists (select 1 from %s where client_id = $1)', tbl) into found using client;
  return found;
end $$;
select ok(pg_temp.has_rows(t, pg_temp.id(s.shop)), format('%s has seed rows for %s', t, s.label))
from pg_temp.ai_client_tables() t
cross join (values ('gr', 'Grand River'), ('os', 'Other Shop')) s(shop, label)
order by t::text, s.label;

-- ---------------------------------------------------------------- T5: AI off

select public.foundation_turn_module_off(pg_temp.id('gr'), 'ai');
select pg_temp.sign_in(pg_temp.id('priya'));
select throws_ok($$ select public.ai_suggest_context(10) $$, '42501',
                 'AI help isn''t turned on for this business.', 'AI off: the context is refused');
select throws_ok(format('select * from public.ai_approve_suggestion(%L)', pg_temp.id('sug')), '42501',
                 'AI help isn''t turned on for this business.', 'AI off: approve is refused');
select throws_ok(format('select public.ai_skip_suggestion(%L)', pg_temp.id('sug')), '42501',
                 'AI help isn''t turned on for this business.', 'AI off: skip is refused');
select throws_ok(format('select * from public.ai_approve_all(%L)', pg_temp.id('press')), '42501',
                 'AI help isn''t turned on for this business.', 'AI off: approve all is refused');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.id('dana'));
select throws_ok(format('select * from public.ai_approve_all(%L)', pg_temp.id('press')), '42501',
                 'AI help isn''t turned on for this business.', 'AI off: the admin is refused too');
select pg_temp.sign_out();
select is((select count(*)::integer from public.ai_suggestions s
           where s.agent_log_id = pg_temp.id('press') and s.status <> 'proposed'), 0,
          'AI off: every suggestion of the press is still proposed');
select is((select count(*)::integer from public.assignments a
           where a.job_id in (select s.job_id from public.ai_suggestions s where s.agent_log_id = pg_temp.id('press'))), 0,
          'AI off: nothing scheduled');
select public.foundation_turn_module_on(pg_temp.id('gr'), 'ai');

-- ---------------------------------------------------------------- T6: another business's suggestion

-- Olive is Other Shop's admin; AI on there for this test, so only the business stops her.
select public.foundation_turn_module_on(pg_temp.id('os'), 'ai')
where not exists (select 1 from public.client_modules m where m.client_id = pg_temp.id('os') and m.module = 'ai' and m.is_on);
select pg_temp.sign_in(pg_temp.id('olive'));
select throws_ok(format('select public.ai_skip_suggestion(%L)', pg_temp.id('sug')), '42501',
                 'This record belongs to another business.', 'another business: skip is refused');
select throws_ok(format('select * from public.ai_approve_suggestion(%L)', pg_temp.id('sug')), '42501',
                 'This record belongs to another business.', 'another business: approve is refused');
select throws_ok(format('select * from public.ai_approve_all(%L)', pg_temp.id('press')), '42501',
                 'This record belongs to another business.', 'another business: approve all is refused');
select is((select count(*)::integer from public.ai_suggestions s where s.id = pg_temp.id('sug')), 0,
          'another business: Olive can''t even read it');
select pg_temp.sign_out();
select is((select (s.status, s.decided_by)::text from public.ai_suggestions s where s.id = pg_temp.id('sug')),
          ('proposed', null::uuid)::text, 'another business: the suggestion is untouched');

-- ---------------------------------------------------------------- T7: the job was cancelled after the press

insert into pg_temp.t (name, id) select 'job', s.job_id from public.ai_suggestions s where s.id = pg_temp.id('sug');
select pg_temp.sign_in(pg_temp.id('priya'));
select lives_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.id('job'), 'Customer called it off.'),
                'the office cancels the suggested job');
select is((select (r.status, r.message)::text from public.ai_approve_suggestion(pg_temp.id('sug')) r),
          ('stale', 'This suggestion is out of date. Press Suggest techs again.')::text,
          'approve after the job was cancelled: stale, with the SPEC''s words');
select pg_temp.sign_out();
select is((select count(*)::integer from public.assignments a where a.job_id = pg_temp.id('job')), 0,
          'cancelled job: nothing scheduled');
select is((select j.status from public.jobs j where j.id = pg_temp.id('job')), 'cancelled',
          'cancelled job: still cancelled');
select is((select s.status from public.ai_suggestions s where s.id = pg_temp.id('sug')), 'stale',
          'cancelled job: the suggestion is marked stale');

-- Approve all on the seed press after its other suggestion's job is cancelled too: counted stale,
-- nothing scheduled.
insert into pg_temp.t (name, id)
select 'sug2', s.id from public.ai_suggestions s
where s.agent_log_id = pg_temp.id('press') and s.status = 'proposed' order by s.work_on, s.start_time limit 1;
insert into pg_temp.t (name, id) select 'job2', s.job_id from public.ai_suggestions s where s.id = pg_temp.id('sug2');
select isnt(pg_temp.id('sug2'), null, 'the seed press has a second proposed suggestion');
select pg_temp.sign_in(pg_temp.id('priya'));
select lives_ok(format('select public.jobs_cancel(%L, %L)', pg_temp.id('job2'), 'Customer called it off.'),
                'the office cancels the second suggested job');
select is((select (r.scheduled, r.stale)::text from public.ai_approve_all(pg_temp.id('press')) r),
          (0, 1)::text, 'approve all after the job was cancelled: 0 scheduled, 1 stale');
select pg_temp.sign_out();
select is((select count(*)::integer from public.assignments a where a.job_id = pg_temp.id('job2')), 0,
          'approve all: the cancelled job is not scheduled');
select is((select s.status from public.ai_suggestions s where s.id = pg_temp.id('sug2')), 'stale',
          'approve all: its suggestion is marked stale');

select * from finish();
rollback;