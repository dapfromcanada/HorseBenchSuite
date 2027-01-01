-- Second exploratory pass, 2026-12-31. #1: a quote save is all or nothing (money_save_quote): a refused
-- one left an empty draft behind (Q-1005, Q-1006). #5: a quote's title is at most 120 characters.
-- Priya (office), Marcus (tech, no quotes), Olive (Other Shop). Rolled back.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create function pg_temp.sign_in(uid uuid, agent boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'hbs_agent', agent)::text, true);
  execute 'set local role authenticated';
end $$;
create function pg_temp.sign_out() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create temp table t (name text primary key, id uuid, n integer);
grant all on t to authenticated;
insert into t (name, id) select 'site', s.id from public.customer_sites s
  where s.client_id = 'd1000000-0000-4000-8000-000000000000' and s.archived_at is null
    and exists (select 1 from public.customers c where c.id = s.customer_id and c.archived_at is null) order by s.name limit 1;
insert into t (name, id) select 'cust', customer_id from public.customer_sites where id = (select id from t where name = 'site');
create function pg_temp.save(quote text, new_title text, new_style text, price bigint, rate bigint default null, estimate bigint default null)
returns uuid language plpgsql as $$
begin
  return public.money_save_quote((select id from t where name = quote), (select id from t where name = 'cust'),
                                 (select id from t where name = 'site'), null, null, new_title, new_style,
                                 rate, estimate, null, null, price);
end $$;
create function pg_temp.lines(title text) returns table (description text, price integer, total integer) language sql as $$
  select l.description, l.unit_price_cents, q.total_cents from public.money_quotes q
  join public.money_quote_lines l on l.quote_id = q.id where q.title = lines.title $$;

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');   -- Priya, office

-- #1: a good save, new and changed.
select lives_ok($$insert into t (name, id) select 'q', pg_temp.save(null, 'Move a press', 'one_line', 903000)$$, 'a one-line quote saves');
select results_eq($$select * from pg_temp.lines('Move a press')$$, $$values ('Price', 903000, 903000)$$, 'with its one Price line and total');
select is((select status from public.money_quotes where title = 'Move a press'), 'draft', 'as a draft');
select lives_ok($$insert into t (name, id) select 'q again', pg_temp.save('q', 'Move two presses', 'one_line', 99999999)$$, 'a change saves');
select is((select id from t where name = 'q again'), (select id from t where name = 'q'), 'to the same quote');
select results_eq($$select * from pg_temp.lines('Move two presses')$$, $$values ('Price', 99999999, 99999999)$$,
                  'its Price line is changed, not added; 999,999.99 is allowed');
select lives_ok($$select pg_temp.save(null, 'By the hour', 'time_and_materials', null, 12000, 240000)$$, 'time and materials saves');
select results_eq($$select hourly_rate_cents, estimate_cents, total_cents from public.money_quotes where title = 'By the hour'$$,
                  $$values (12000, 240000, 0)$$, 'with its rate and estimate');
select is((select count(*)::integer from pg_temp.lines('By the hour')), 0, 'and no line');

-- #1: refused saves leave nothing: no quote, no number used.
insert into t (name, n) select 'count', count(*) from public.money_quotes;
insert into t (name, n) select 'top', max(number) from public.money_quotes;
select throws_ok($$select pg_temp.save(null, 'Too big', 'one_line', 9999999999900)$$, '22003', 'Enter an amount up to 999,999.99.',
                 'a price past the limit says so');
select throws_ok($$select pg_temp.save(null, 'Too big', 'one_line', 100000000)$$, '22003', 'Enter an amount up to 999,999.99.',
                 '1,000,000.00 is past the limit');
select throws_ok($$select pg_temp.save(null, 'Too big', 'time_and_materials', null, 100000000)$$, '22003',
                 'Enter an amount up to 999,999.99.', 'so is an hourly rate');
select throws_ok($$select pg_temp.save(null, 'Too big', 'time_and_materials', null, 100, 100000000)$$, '22003',
                 'Enter an amount up to 999,999.99.', 'and an estimate');
select throws_ok($$select pg_temp.save(null, 'Bad line', 'one_line', -1)$$, '23514', 'A price can''t be below 0.',
                 'a price line the database refuses');
select is((select count(*)::integer from public.money_quotes), (select n from t where name = 'count'), 'no refused save left a quote');
select throws_ok($$select pg_temp.save('q', 'Half changed', 'one_line', -1)$$, '23514', 'A price can''t be below 0.', 'a refused change');
select is((select title from public.money_quotes where id = (select id from t where name = 'q')), 'Move two presses',
          'leaves the quote as it was');
select lives_ok($$select pg_temp.save(null, 'Next one', 'full', null)$$, 'a good save after them');
select is((select number from public.money_quotes where title = 'Next one'), (select n + 1 from t where name = 'top'),
          'gets the very next number');

-- #5: the title.
select throws_ok(format('select pg_temp.save(null, %L, ''full'', null)', repeat('a', 121)), '23514',
                 'Keep the title to 120 characters or fewer.', '121 characters is refused');
select lives_ok(format('select pg_temp.save(null, %L, ''full'', null)', '  ' || repeat('b', 120) || '  '),
                '120 is fine, spaces around it not counted');
select throws_ok(format('update public.money_quotes set title = %L where id = (select id from t where name = ''q'')', repeat('c', 121)),
                 '23514', 'Keep the title to 120 characters or fewer.', 'a direct change to a longer one is refused too');
select throws_ok(format('insert into public.money_quotes (title) values (%L)', repeat('d', 121)), '23514',
                 'Keep the title to 120 characters or fewer.', 'and a direct add');
select pg_temp.sign_out();

-- A quote that already had a longer title keeps working: only a new or changed title is checked.
alter table public.money_quotes disable trigger user;
insert into public.money_quotes (client_id, number, title, style, currency)
values ('d1000000-0000-4000-8000-000000000000', 90001, repeat('e', 121), 'full', 'CAD');
alter table public.money_quotes enable trigger user;
insert into t (name, id) select 'old', id from public.money_quotes where number = 90001 and title = repeat('e', 121);
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select lives_ok($$update public.money_quotes set notes = 'Still works' where id = (select id from t where name = 'old')$$,
                'an old long title doesn''t block another change');
select lives_ok($$select public.money_copy_quote((select id from t where name = 'old'))$$, 'nor a copy');
select pg_temp.sign_out();

-- Who: the same rules as before. Another business's quote, and a tech without quotes.
select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');   -- Olive, Other Shop
select throws_ok($$select pg_temp.save('q', 'Mine now', 'one_line', 100)$$, '42501', 'That quote isn''t in this business.',
                 'Other Shop can''t change Grand River''s quote');
select throws_ok($$select pg_temp.save(null, 'On their site', 'one_line', 100)$$, '42501', null,
                 'nor write one for Grand River''s customer');
select pg_temp.sign_out();
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000003');   -- Marcus, tech
select throws_ok($$select pg_temp.save(null, 'A tech''s', 'one_line', 100)$$, '42501',
                 'You can''t work on quotes. Ask an admin to turn it on for you.', 'a tech can''t save one');
select pg_temp.sign_out();
select is((select count(*)::integer from public.money_quotes where title in ('Mine now', 'On their site', 'A tech''s')), 0,
          'nothing of theirs was saved');
select ok(coalesce((select not has_function_privilege('anon', p.oid, 'execute') from pg_proc p
                    where p.pronamespace = 'public'::regnamespace and p.proname = 'money_save_quote'), false),
          'nobody signed out can call it');

-- An agent may draft and change a draft this way, as it may by direct writes (audit D3, agent.sql).
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002', true);
select lives_ok($$insert into t (name, id) select 'agent', pg_temp.save(null, 'Agent draft', 'one_line', 100)$$, 'an agent drafts a quote');
select lives_ok($$select pg_temp.save('agent', 'Agent draft 2', 'one_line', 200)$$, 'and changes it');
select pg_temp.sign_out();
select is((select status from public.money_quotes where title = 'Agent draft 2'), 'draft', 'it is only a draft');

-- An approved quote stays as it was.
update public.money_quotes set status = 'approved' where id = (select id from t where name = 'q');
select pg_temp.sign_in('d1000000-0000-4000-8000-000000000002');
select throws_ok($$select pg_temp.save('q', 'After approval', 'one_line', 100)$$, '23514',
                 'This quote was approved. Make a new version instead.', 'an approved quote can''t be changed');
select pg_temp.sign_out();

-- What lets an agent use it (overseer, 2026-12-31): drafts only, never the status, under the caller's own row rules.
select ok(not (select p.prosecdef from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'money_save_quote'),
          'it runs as the caller, not as its owner');
select ok(not (select 'status' = any (p.proargnames) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'money_save_quote'),
          'it takes no status');
create function pg_temp.agent_refused(new_status text) returns setof text language plpgsql as $$
begin
  update public.money_quotes set status = new_status where id = (select id from t where name = 'q');
  perform pg_temp.sign_in('d1000000-0000-4000-8000-000000000002', true);
  return next throws_ok($q$select pg_temp.save('q', 'By an agent', 'one_line', 100)$q$, '23514',
                        'This quote was approved. Make a new version instead.', 'an agent can''t change one that is ' || new_status);
  perform pg_temp.sign_out();
  return next results_eq($q$select title, status, total_cents from public.money_quotes where id = (select id from t where name = 'q')$q$,
                         format('values (%L::text, %L::text, 99999999)', 'Move two presses', new_status), 'and it stays as it was');
end $$;
select pg_temp.agent_refused(s) from unnest(array['approved', 'accepted', 'declined']) s;

select * from finish();
rollback;
