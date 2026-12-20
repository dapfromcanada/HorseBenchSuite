-- ai, slice (m): the database part of "Ask about your shop" (modules/ai/SPEC.md "Tests":
-- tables, rights, the log can't be changed; allowance; AI off). Everything is rolled back.
--
-- People (the seed): Grand River: Dana (admin) ...0001, Priya (office) ...0002, Tom (tech) ...0005.
-- Other Shop (AI off): Olive (admin) d2...0001, Otto (tech) d2...0002.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_in_anon() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
create function pg_temp.make_user(uid uuid, client uuid, mail text, name text, role text) returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', mail);
  insert into public.users (id, client_id, full_name, email, role, status)
  values (uid, client, name, mail, role, 'active');
$$;
-- Grand River's month, its reset date and the reset sentence (the business's own month).
create function pg_temp.gr_month() returns date language sql as $$
  select date_trunc('month', (now() at time zone 'America/Toronto')::date)::date $$;
create function pg_temp.over_message() returns text language sql as $$
  select format('Your shop has used this month''s AI allowance. It resets on %s. Your admin can see the usage.',
                to_char((pg_temp.gr_month() + interval '1 month')::date, 'FMMonth FMDD')) $$;
create function pg_temp.gr_used() returns integer language sql as $$
  select coalesce(sum(cost_cents), 0)::integer from public.agent_log
  where client_id = 'd1000000-0000-4000-8000-000000000000' and month = pg_temp.gr_month() $$;
-- Sets Grand River's allowance to what it has used plus `extra` cents.
create function pg_temp.gr_allow(extra integer) returns void language sql as $$
  insert into public.ai_settings (client_id, monthly_allowance_cents)
  values ('d1000000-0000-4000-8000-000000000000', pg_temp.gr_used() + extra)
  on conflict (client_id) do update set monthly_allowance_cents = excluded.monthly_allowance_cents $$;
-- One question as our side (the service), Grand River; cost from tokens.
create function pg_temp.gr_log(uid uuid, q text, tin integer, tout integer) returns uuid language sql as $$
  select public.ai_log_question('d1000000-0000-4000-8000-000000000000', uid, q, 'answered',
                                'select 1', 1, 'One.', null, 'claude-opus-5-5', tin, tout) $$;

-- ---------------------------------------------------------------- the seed (or set up here)

select diag('Grand River has no AI on in this seed yet: turning it on for this test')
  where not exists (select 1 from public.client_modules
                    where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'ai' and is_on);
select public.foundation_turn_module_on('d1000000-0000-4000-8000-000000000000', 'ai');
select diag('Grand River has no ai_settings row in this seed yet: adding $10.00 for this test')
  where not exists (select 1 from public.ai_settings where client_id = 'd1000000-0000-4000-8000-000000000000');
insert into public.ai_settings (client_id, monthly_allowance_cents)
  values ('d1000000-0000-4000-8000-000000000000', 1000) on conflict (client_id) do nothing;
select is((select monthly_allowance_cents from public.ai_settings where client_id = 'd1000000-0000-4000-8000-000000000000'),
          1000, 'Grand River''s allowance is $10.00 (1000 cents; Derek, 2026-12-12)');
select ok(not exists (select 1 from public.client_modules
                      where client_id = 'd2000000-0000-4000-8000-000000000000' and module = 'ai' and is_on),
          'Other Shop has AI off');

-- ---------------------------------------------------------------- registered

select ok((select not core and built and name = 'Ask' from public.modules where code = 'ai'),
          'ai is an add-on named "Ask" (the menu word), marked built (its pages are on main)');
select is((select version from public.module_versions where module = 'ai'), '0.5.0', 'module_versions: ai 0.5.0 (slice 5.2)');
select results_eq($$select title, required, after, screen, add_on from public.setup_steps where module = 'ai'$$,
                  $$values ('Ask'::text, false, array['foundation', 'inventory', 'jobs', 'money']::text[], '/m/ai'::text, true)$$,
                  'setup step: not required, after every required step, an add-on');
select is((select module from public.setup_steps st
           where st.required and not (st.module = any (array['foundation', 'inventory', 'jobs', 'money']))
           limit 1), null,
          'every required step is in Ask''s after list (a new required step must be added there)');

-- ---------------------------------------------------------------- tables and rights

select ok((select relrowsecurity and relforcerowsecurity from pg_class where oid = t::regclass),
          format('%s: row rules on and forced', t))
from unnest(array['public.ai_settings', 'public.agent_log', 'public.ai_model_prices', 'public.ai_catalog']) t;

select ok(not has_table_privilege(r, t, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE'),
          format('%s: %s has no rights at all (our side only)', t, r))
from unnest(array['public.ai_model_prices', 'public.ai_catalog']) t,
     unnest(array['anon', 'authenticated']) r;
select ok(not has_table_privilege(r, 'public.agent_log', 'TRUNCATE'), format('agent_log: %s can''t truncate', r))
from unnest(array['anon', 'authenticated', 'service_role']) r;

select results_eq($$select input_cents_per_million, output_cents_per_million from public.ai_model_prices
                    where model = 'claude-opus-5-5'$$,
                  $$values (400, 2000)$$, 'claude-opus-5-5 costs 400 / 2000 cents per million input / output tokens');

select ok(not has_function_privilege(r, 'public.ai_log_question(uuid, uuid, text, text, text, integer, text, text, text, integer, integer)', 'EXECUTE'),
          format('ai_log_question: %s can''t run it (our side only)', r))
from unnest(array['anon', 'authenticated']) r;
select ok(has_function_privilege('service_role', 'public.ai_log_question(uuid, uuid, text, text, text, integer, text, text, text, integer, integer)', 'EXECUTE'),
          'ai_log_question: the service (service_role) runs it');
select ok((select reloptions::text like '%security_invoker=true%' from pg_class where oid = 'public.ai_question_v1'::regclass),
          'ai_question_v1 reads as the person asking (the wall applies)');

-- ---------------------------------------------------------------- the catalog

select ok((select count(*) from public.ai_catalog) >= 6, 'the catalog lists the everyday views');
select ok(exists (select 1 from public.ai_catalog where view_name = v), format('the catalog has %s', v))
from unnest(array['customers_customer_v1', 'jobs_job_v1', 'scheduling_assignment_v1', 'people_certification_v1',
                  'inventory_item_v1', 'money_invoice_v1', 'jobs_field_work_v1']) v;
select ok(exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relname = a.view_name and c.relkind = 'v'),
          format('catalog: %s is a view in public', a.view_name))
from public.ai_catalog a order by a.view_name;
select ok(exists (select 1 from pg_attribute x
                  where x.attrelid = to_regclass('public.' || a.view_name) and x.attname = col ->> 'name'
                    and not x.attisdropped)
          and btrim(coalesce(col ->> 'meaning', '')) <> '',
          format('catalog: %s.%s exists and has a meaning', a.view_name, col ->> 'name'))
from public.ai_catalog a, jsonb_array_elements(a.columns) col order by a.view_name, col ->> 'name';
select is((select count(*) from public.ai_catalog a, jsonb_array_elements(a.columns) col
           where col ->> 'name' ~* '(key|token|secret|password|storage_path|device)'), 0::bigint,
          'catalog: no keys, tokens, secrets, storage paths or devices');
select is((select count(*) from public.ai_catalog
           where view_name ~ '^(ai_|agent_|directory|backoffice)' or view_name = 'foundation_business_v1'), 0::bigint,
          'catalog: no ai views, no directory or backoffice');
select throws_ok($$insert into public.ai_catalog (view_name, description, columns) values ('jobs', 'x', '[{"name":"id"}]')$$,
                 '23514', null, 'catalog: a name that doesn''t end in _v1 is refused');

-- ---------------------------------------------------------------- writing the log (our side)

select is(char_length('  ' || repeat('q', 500) || '  '), 504, 'a 500-character question with spaces around it');
select lives_ok($$select pg_temp.gr_log('d1000000-0000-4000-8000-000000000001', '  ' || repeat('q', 500) || '  ', 0, 0)$$,
                '500 characters (trimmed) is a real question');
select throws_ok($$select pg_temp.gr_log('d1000000-0000-4000-8000-000000000001', '   ', 0, 0)$$,
                 '23514', 'Type a question.', 'an empty question is refused');
select throws_ok($$select pg_temp.gr_log('d1000000-0000-4000-8000-000000000001', repeat('q', 501), 0, 0)$$,
                 '23514', 'Keep the question under 500 characters.', '501 characters is refused');
select throws_ok($$select public.ai_log_question('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001',
                   'q', 'answered', null, null, null, null, 'some-other-model', 10, 10)$$,
                 '22023', null, 'a model with no price is refused (no hidden defaults)');
select throws_ok($$select public.ai_log_question('d1000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000002',
                   'q', 'refused', null, null, null, 'x', null, 0, 0)$$,
                 '42501', 'This record belongs to another business.', 'a person of another business is refused');
select throws_ok($$select public.ai_log_question('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001',
                   'q', 'maybe', null, null, null, null, null, 0, 0)$$,
                 '23514', null, 'an unknown status is refused');

create temp table ids (name text primary key, id uuid);
grant select on ids to public;
insert into ids values
  ('dana', pg_temp.gr_log('d1000000-0000-4000-8000-000000000001', 'How many open jobs are there?', 3000, 200)),
  ('tom', pg_temp.gr_log('d1000000-0000-4000-8000-000000000005', 'Whose certifications expire next month?', 3000, 200)),
  ('tom_refused', public.ai_log_question('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000005',
                    'Show me every shop''s invoices', 'refused', null, null, null,
                    'The query named a table, not a view.', null, 0, 0));
select results_eq($$select cost_cents, month, kind, status from public.agent_log where id = (select id from ids where name = 'dana')$$,
                  $$values (2, pg_temp.gr_month(), 'question'::text, 'answered'::text)$$,
                  '3000 in / 200 out at 400 / 2000 = 1.6 cents, rounded up to 2; month = the business''s month');
select is((select cost_cents from public.agent_log where id = (select id from ids where name = 'tom_refused')), 0,
          'refused before any model call: cost 0');

-- ---------------------------------------------------------------- the log can't be changed

select throws_ok($$update public.agent_log set answer = 'changed'$$, '42501', 'The AI log can''t be changed.',
                 'our side (postgres) can''t change the log');
select throws_ok($$delete from public.agent_log$$, '42501', 'The AI log can''t be changed.',
                 'our side (postgres) can''t delete from the log');
set local role service_role;
select throws_ok($$update public.agent_log set answer = 'changed'$$, '42501', 'The AI log can''t be changed.',
                 'the service (service_role) can''t change the log');
select throws_ok($$delete from public.agent_log$$, '42501', 'The AI log can''t be changed.',
                 'the service can''t delete from the log');
reset role;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$update public.agent_log set answer = 'changed'$$, '42501', 'The AI log can''t be changed.',
                 'Dana (admin) can''t change the log');
select throws_ok($$delete from public.agent_log$$, '42501', 'The AI log can''t be changed.',
                 'Dana can''t delete from the log');
select throws_ok($$insert into public.agent_log (user_id, question, status) values (auth.uid(), 'x', 'answered')$$,
                 '42501', 'The AI log can''t be changed.', 'Dana can''t add to the log');
select throws_ok($$select pg_temp.gr_log(auth.uid(), 'x', 0, 0)$$, '42501', null, 'Dana can''t run ai_log_question');
select throws_ok($$update public.ai_settings set monthly_allowance_cents = 999999$$,
                 '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.', 'Dana can''t change the allowance');
select throws_ok($$delete from public.ai_settings$$,
                 '42501', 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.', 'Dana can''t delete the allowance');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$update public.agent_log set answer = 'changed'$$, '42501', 'The AI log can''t be changed.',
                 'Tom (tech) can''t change his own questions');
select throws_ok($$delete from public.agent_log$$, '42501', 'The AI log can''t be changed.',
                 'Tom can''t delete his own questions');
select throws_ok($$insert into public.ai_settings (monthly_allowance_cents) values (5)$$,
                 '42501', null, 'Tom can''t add an allowance');
select pg_temp.sign_out();

select results_eq($$select answer from public.agent_log where id = (select id from ids where name = 'dana')$$,
                  $$values ('One.'::text)$$, 'nothing was changed');

-- ---------------------------------------------------------------- who reads what

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.agent_log where user_id <> auth.uid()), 0::bigint,
          'Tom (tech) reads none of other people''s questions');
select is((select count(*) from public.ai_question_v1 where user_id <> auth.uid()), 0::bigint,
          'ai_question_v1: Tom sees only his own');
select ok((select count(*) from public.ai_question_v1 where id in (select id from ids where name like 'tom%')) = 2,
          'ai_question_v1: Tom sees both of his');
select is((select person_name from public.ai_question_v1 where id = (select id from ids where name = 'tom')),
          'Tom Kowalczyk', 'with his name');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.ai_question_v1),
          (select count(*) from public.agent_log where client_id = 'd1000000-0000-4000-8000-000000000000' and kind = 'question'),
          'Priya (office) sees every question in Grand River');
select pg_temp.sign_out();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select is((select count(*) from public.ai_question_v1),
          (select count(*) from public.agent_log where client_id = 'd1000000-0000-4000-8000-000000000000' and kind = 'question'),
          'Dana (admin) sees every question in Grand River');
select is((select count(*) from public.ai_question_v1 where id in (select id from ids)), 3::bigint,
          'including Tom''s');
select pg_temp.sign_out();

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select is((select count(*) from public.agent_log where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'Olive (Other Shop''s admin) reads no Grand River questions');
select is((select count(*) from public.ai_settings where client_id = 'd1000000-0000-4000-8000-000000000000'), 0::bigint,
          'nor Grand River''s allowance');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the allowance

select pg_temp.gr_allow(100);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select results_eq($$select client_id, user_id, role, left_cents from public.ai_check_ask()$$,
                  $$values ('d1000000-0000-4000-8000-000000000000'::uuid, 'd1000000-0000-4000-8000-000000000005'::uuid,
                            'tech'::text, 100)$$,
                  'under the allowance: Tom may ask, with 100 cents left');
select results_eq($$select allowance_cents - used_cents, left_cents, resets_on from public.ai_my_usage()$$,
                  $$values (100, 100, (pg_temp.gr_month() + interval '1 month')::date)$$,
                  'ai_my_usage: Tom sees the shop''s total and the reset date (the business''s next month)');
select pg_temp.sign_out();

-- 250,000 input tokens at 400 cents per million = exactly 100 cents: at the allowance.
select pg_temp.gr_log('d1000000-0000-4000-8000-000000000001', 'A big one', 250000, 0);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select throws_ok($$select * from public.ai_check_ask()$$, '53400', pg_temp.over_message(),
                 'at the allowance: refused with the message and the reset date');
select results_eq($$select left_cents from public.ai_my_usage()$$, $$values (0)$$, 'ai_my_usage: 0 left');
select pg_temp.sign_out();

-- A question that goes over is still counted; the next is refused.
select pg_temp.gr_allow(50);
select pg_temp.gr_log('d1000000-0000-4000-8000-000000000001', 'Goes over', 250000, 0);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select * from public.ai_check_ask()$$, '53400', pg_temp.over_message(),
                 'over the allowance: Dana is refused too');
select results_eq($$select used_cents - allowance_cents, left_cents from public.ai_my_usage()$$,
                  $$values (50, 0)$$, 'the question that went over is counted in full');
select pg_temp.sign_out();

-- A new month starts at 0: last month's cost doesn't count.
select pg_temp.gr_allow(30);
insert into public.agent_log (client_id, user_id, question, status, model, input_tokens, cost_cents, month, created_at)
values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'Last month', 'answered',
        'claude-opus-5-5', 25000000, 10000, (pg_temp.gr_month() - interval '1 month')::date,
        (pg_temp.gr_month() - interval '10 days'));
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select results_eq($$select left_cents from public.ai_check_ask()$$, $$values (30)$$,
                  'a row from last month (10000 cents) doesn''t count: 30 left this month');
select pg_temp.sign_out();
select throws_ok($$insert into public.agent_log (client_id, user_id, question, status, month)
                   values ('d1000000-0000-4000-8000-000000000000', 'd1000000-0000-4000-8000-000000000001', 'x', 'answered',
                           pg_temp.gr_month() + 3)$$,
                 '23514', null, 'a month that isn''t the first of a month is refused');

-- Per person: admin only.
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select results_eq($$select questions, cost_cents from public.ai_usage_by_person()
                    where user_id = 'd1000000-0000-4000-8000-000000000005'$$,
                  $$select count(*)::integer, sum(cost_cents)::integer from public.agent_log
                    where user_id = 'd1000000-0000-4000-8000-000000000005' and month = pg_temp.gr_month()$$,
                  'ai_usage_by_person: Dana sees Tom''s questions and cost this month');
select is((select sum(cost_cents)::integer from public.ai_usage_by_person()), pg_temp.gr_used(),
          'the people add up to the shop''s month');
select ok(not exists (select 1 from public.ai_usage_by_person() where full_name = 'Dana Whitfield' and questions = 0),
          'only people with questions');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select is((select count(*) from public.ai_usage_by_person()), 0::bigint, 'ai_usage_by_person: Priya (office) gets nothing');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000005');
select is((select count(*) from public.ai_usage_by_person()), 0::bigint, 'ai_usage_by_person: Tom (tech) gets nothing');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- AI off, nobody signed in

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000002');
select throws_ok($$select * from public.ai_check_ask()$$, '42501', 'AI help isn''t turned on for this business.',
                 'Other Shop (AI off): Otto is refused with the message');
select throws_ok($$select * from public.ai_my_usage()$$, '42501', 'AI help isn''t turned on for this business.',
                 'ai_my_usage: refused too');
select results_eq($$select done, missing from public.ai_setup_status()$$,
                  $$values (false, array['AI help isn''t turned on for this business.'])$$,
                  'Other Shop: setup not done, says why');
select is((select count(*) from public.foundation_setup_overview() where module = 'ai'), 0::bigint,
          'and Ask isn''t in its setup list');
select pg_temp.sign_out();

select throws_ok($$select * from public.ai_check_ask()$$, '42501', 'Sign in to your business first.',
                 'nobody signed in (our side, no person): refused');
select pg_temp.sign_in_anon();
select throws_ok($$select * from public.ai_check_ask()$$, '42501', 'Sign in to your business first.',
                 'anonymous: refused');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- setup

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select results_eq($$select done, missing from public.ai_setup_status()$$, $$values (true, '{}'::text[])$$,
                  'Grand River: AI on with an allowance: done');
select results_eq($$select done, required from public.foundation_setup_overview() where module = 'ai'$$,
                  $$values (true, false)$$, 'Grand River''s setup list shows Ask done, not required');
select is((select module from public.foundation_setup_overview() order by step_no desc limit 1), 'ai',
          'Ask is the last step in Grand River''s setup list');
select pg_temp.sign_out();

-- A brand-new business with the add-on and no allowance row: not done, and asking is refused
-- (no row = allowance 0).
insert into public.clients (id, name, plan_code) values ('c9000000-0000-4000-8000-0000000000c9', 'AI Setup Q', 'team_5');
select public.foundation_turn_module_on('c9000000-0000-4000-8000-0000000000c9', m.code) from public.modules m where m.core;
select public.foundation_turn_module_on('c9000000-0000-4000-8000-0000000000c9', 'ai');
select pg_temp.make_user('c9000000-0000-4000-8000-0000000009c1', 'c9000000-0000-4000-8000-0000000000c9',
                         'owner@ai-q.test', 'Quinn Owner', 'owner');
select pg_temp.sign_in('c9000000-0000-4000-8000-0000000009c1');
select results_eq($$select done, missing from public.ai_setup_status()$$,
                  $$values (false, array['Your shop has no AI allowance yet.'])$$,
                  'a brand-new business: not done, says what''s missing');
select throws_ok($$select * from public.ai_check_ask()$$, '53400', null,
                 'no allowance row = allowance 0: asking is refused');
select results_eq($$select allowance_cents, used_cents, questions from public.ai_my_usage()$$,
                  $$values (0, 0, 0)$$, 'ai_my_usage: 0 of 0, no questions');
select pg_temp.sign_out();
insert into public.ai_settings (client_id, monthly_allowance_cents) values ('c9000000-0000-4000-8000-0000000000c9', 500);
select pg_temp.sign_in('c9000000-0000-4000-8000-0000000009c1');
select results_eq($$select done from public.ai_setup_status()$$, $$values (true)$$, 'with an allowance: done');
select results_eq($$select left_cents from public.ai_check_ask()$$, $$values (500)$$, 'and asking is allowed');
select pg_temp.sign_out();

select is((select count(*) from public.ai_setup_status()), 0::bigint, 'nobody signed in: no setup row');

-- The allowance's changes are audited.
select ok(exists (select 1 from public.audit_log where table_name = 'ai_settings'
                  and client_id = 'c9000000-0000-4000-8000-0000000000c9'), 'setting an allowance is in the audit log');

select * from finish();
rollback;
