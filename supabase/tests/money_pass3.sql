-- Click-through pass 3, item 2 (Derek approved 2026-12-19): drafting an invoice from another
-- business's job names the job, not an invoice: "That job isn't in this business." Nothing is
-- made. Olive Other (owner of Other Shop) tries one of Grand River's jobs. Everything is rolled back.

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

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;
insert into t select 'gr_job', id from public.jobs
  where client_id = 'd1000000-0000-4000-8000-000000000000' and status = 'done' order by number limit 1;
select isnt((select id from t where name = 'gr_job'), null, 'Grand River has a done job to try');
create temp table counts as select count(*)::int as n from public.money_invoices;

select pg_temp.sign_in('d2000000-0000-4000-8000-000000000001');
select throws_ok($$select public.money_draft_from_job((select id from t where name = 'gr_job'))$$,
                 '42501', 'That job isn''t in this business.', 'another business''s job: the refusal names the job');
select pg_temp.sign_out();

select is((select count(*)::int from public.money_invoices), (select n from counts), 'no invoice was made');

select * from finish();
rollback;
