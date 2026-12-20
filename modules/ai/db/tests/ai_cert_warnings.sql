-- ai, Phase 5 slice 5.2 (Derek approved 2026-12-20): certifications warn, never block. Approving a
-- suggestion whose person's certification expired after the press goes ahead, and the person who
-- approved sees scheduling's warning:
--   - Approve all schedules it (counted as scheduled, not out of date);
--   - ai_suggestion_warnings(press) gives that suggestion's warning, word for word scheduling's;
--   - a suggestion with nothing wrong gives no warning;
--   ("out of date" for what really is, such as the job scheduled meanwhile, stays tested in ai_suggest.sql);
--   - a tech reads no warnings (the row rules of ai_suggestion_v1).
-- On the seed's own Grand River press (two proposals). Everything is rolled back.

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
  ('tom', 'd1000000-0000-4000-8000-000000000005');
create function pg_temp.id(p_name text) returns uuid language sql as $$ select x.id from pg_temp.t x where x.name = p_name $$;

insert into pg_temp.t (name, id)
select 'press', l.id from public.agent_log l where l.client_id = pg_temp.id('gr') and l.kind = 'suggest'
order by l.created_at limit 1;
insert into pg_temp.t (name, id)
select 'sug' || row_number() over (order by s.work_on, s.start_time, s.id), s.id from public.ai_suggestions s
where s.agent_log_id = pg_temp.id('press') and s.status = 'proposed';
select isnt(pg_temp.id('sug2'), null, 'the seed has two proposed Grand River suggestions');

create temporary table sug as
select s.id, s.job_id, s.user_id, s.work_on, u.full_name,
       (select array_agg(k.kind_id order by k.kind_id) from public.jobs x
          join public.job_type_certifications k on k.job_type_id = x.job_type_id where x.id = s.job_id) as kinds
from public.ai_suggestions s join public.users u on u.id = s.user_id
where s.id in (pg_temp.id('sug1'), pg_temp.id('sug2'));
grant select on sug to public;
select ok((select kinds is not null from sug where id = pg_temp.id('sug1')),
          'fixture: the first suggestion''s job needs a certification');
select isnt((select user_id from sug where id = pg_temp.id('sug1')), (select user_id from sug where id = pg_temp.id('sug2')),
            'fixture: the two suggestions name different people');

-- Meanwhile: the first one's person's certifications all ended yesterday.
update public.person_certifications pc
set issued_on = least(pc.issued_on, public.foundation_client_today(pg_temp.id('gr')) - 30),
    expires_on = public.foundation_client_today(pg_temp.id('gr')) - 1
where pc.user_id = (select user_id from sug where id = pg_temp.id('sug1'));

select pg_temp.sign_in(pg_temp.id('priya'));
select is((select (r.scheduled, r.stale)::text from public.ai_approve_all(pg_temp.id('press')) r), (2, 0)::text,
          'Approve all: both scheduled, the expired one too (warn, never block)');
select is((select array_agg(w.warning) from public.ai_suggestion_warnings(pg_temp.id('press')) w
           where w.suggestion_id = pg_temp.id('sug1')),
          (select array['Warning: ' || public.scheduling_cert_sentence(full_name, user_id, kinds, work_on)]
           from sug where id = pg_temp.id('sug1')),
          'its warning, word for word scheduling''s, for whoever approved');
select ok((select bool_and(w.warning like 'Warning: % can''t do this job on %expired on %')
           from public.ai_suggestion_warnings(pg_temp.id('press')) w where w.suggestion_id = pg_temp.id('sug1')),
          'the warning says who, which day, and what expired');
select pg_temp.sign_out();
select ok(exists (select 1 from public.assignments a where a.job_id = (select job_id from sug where id = pg_temp.id('sug1'))
                    and a.user_id = (select user_id from sug where id = pg_temp.id('sug1'))),
          'the person is on the schedule');
select is((select s.status from public.ai_suggestions s where s.id = pg_temp.id('sug1')), 'approved',
          'the suggestion is approved, not out of date');

select pg_temp.sign_in(pg_temp.id('tom'));
select is((select count(*) from public.ai_suggestion_warnings(pg_temp.id('press'))), 0::bigint,
          'a tech reads no warnings');
select pg_temp.sign_out();

-- Nothing wrong: no warning. (The second one, if its job needs certifications its person holds.)
select pg_temp.sign_in(pg_temp.id('priya'));
select is((select count(*) from public.ai_suggestion_warnings(pg_temp.id('press')) w where w.suggestion_id = pg_temp.id('sug2')),
          (select case when public.scheduling_cert_sentence(full_name, user_id, coalesce(kinds, '{}'), work_on) is null
                       then 0 else 1 end::bigint from sug where id = pg_temp.id('sug2')),
          'a suggestion with nothing wrong has no warning');
select pg_temp.sign_out();

select * from finish();
rollback;
