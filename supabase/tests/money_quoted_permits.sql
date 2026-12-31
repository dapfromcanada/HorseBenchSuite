-- Explore fix #17 (Derek, 2026-12-30; SPEC "Explore fix #17"): Make job passes the quote's permit lines
-- to jobs, which adds each as a needed permit on the new job. Job 1361 from Q-1004 had no permit for its
-- quoted "Building permit" line. Grand River: Dana (admin). Other Shop: Olive's business is untouched.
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

create temp table t (name text primary key, id uuid);
grant all on t to authenticated;

insert into t (name, id) select 'cust', c.id from public.customers c
  where c.client_id = 'd1000000-0000-4000-8000-000000000000' and c.archived_at is null
    and exists (select 1 from public.customer_sites s where s.customer_id = c.id and s.archived_at is null)
  order by c.name limit 1;
insert into t (name, id) select 'site', s.id from public.customer_sites s
  where s.customer_id = (select id from t where name = 'cust') and s.archived_at is null order by s.name limit 1;
insert into t (name, id) select 'jtype', x.id from public.job_types x
  where x.client_id = 'd1000000-0000-4000-8000-000000000000' and x.archived_at is null order by x.name limit 1;

create temp table before_make as
  select (select count(*) from public.job_permits) as permits,
         (select count(*) from public.job_permits where client_id = 'd2000000-0000-4000-8000-000000000000') as other_shop;
grant select on before_make to authenticated;

-- ---------------------------------------------------------------- three accepted quotes

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');   -- Dana, admin

-- "permits": two permit lines, one of them under the second expected work order, beside other kinds.
-- "none": no permit line. "fails": a permit line that jobs will refuse.
with x as (insert into public.money_quotes (customer_id, site_id, job_type_id, title, style)
  select (select id from t where name = 'cust'), (select id from t where name = 'site'), (select id from t where name = 'jtype'), q, 'full'
  from unnest(array['Permits quote', 'No permits quote', 'Failing quote']) q
  returning id, title)
insert into t (name, id)
select case title when 'Permits quote' then 'permits' when 'No permits quote' then 'none' else 'fails' end, id from x;

insert into public.money_planned_work_orders (quote_id, title, kind, position)
values ((select id from t where name = 'permits'), 'Prepare the pad', 'ours', 1),
       ((select id from t where name = 'permits'), 'Lift the press', 'ours', 2),
       ((select id from t where name = 'none'), 'Level the lathe', 'ours', 1);

insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents, planned_work_order_id, position)
values ((select id from t where name = 'permits'), 'labour', 'Riggers', 10, 15000, null, 1),
       ((select id from t where name = 'permits'), 'permit', 'Building permit', 1, 40000, null, 2),
       ((select id from t where name = 'permits'), 'permit', 'Crane permit', 1.5, 3333,
        (select id from public.money_planned_work_orders where quote_id = (select id from t where name = 'permits') and position = 2), 3),
       ((select id from t where name = 'permits'), 'other', 'Permit paperwork', 1, 5000, null, 4),
       ((select id from t where name = 'none'), 'labour', 'Millwright', 4, 11000, null, 1),
       ((select id from t where name = 'fails'), 'permit', 'Refused permit', 1, 10000, null, 1);

select public.money_approve_quote(id) from t where name in ('permits', 'none', 'fails');
select public.money_record_quote_answer(id, true, 'Sam Ortiz',
         public.foundation_client_today('d1000000-0000-4000-8000-000000000000'), 'signed')
from t where name in ('permits', 'none', 'fails');

-- ---------------------------------------------------------------- permit lines go across

select lives_ok($$insert into t (name, id) select 'permits job', public.money_make_job((select id from t where name = 'permits'))$$,
                'a quote with permit lines makes a job');
select pg_temp.sign_out();

select results_eq($$select p.kind, p.status, c.cost_cents, p.created_by
                    from public.job_permits p left join public.job_permit_costs c on c.permit_id = p.id
                    where p.job_id = (select id from t where name = 'permits job') order by p.kind$$,
                  $$values ('Building permit'::text, 'needed'::text, 40000, 'd1000000-0000-4000-8000-000000000001'::uuid),
                           ('Crane permit', 'needed', 5000, 'd1000000-0000-4000-8000-000000000001')$$,
                  'each permit line is a needed permit: its words, qty times price rounded to the cent, made by Dana; no other kind goes across');
select results_eq($$select p.kind, w.title
                    from public.job_permits p join public.job_permit_work_orders x on x.permit_id = p.id
                    join public.work_orders w on w.id = x.work_order_id
                    where p.job_id = (select id from t where name = 'permits job')$$,
                  $$values ('Crane permit'::text, 'Lift the press'::text)$$,
                  'only the line under an expected work order is tied, to the work order made from it');
select is((select count(*)::int from public.money_planned_work_orders
           where quote_id = (select id from t where name = 'permits') and work_order_id is not null), 2,
          'the expected work orders still point at the ones made');

-- ---------------------------------------------------------------- no permit lines, no permits

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select lives_ok($$insert into t (name, id) select 'none job', public.money_make_job((select id from t where name = 'none'))$$,
                'a quote without permit lines makes a job');
select pg_temp.sign_out();
select is((select count(*)::int from public.job_permits where job_id = (select id from t where name = 'none job')), 0,
          'and no permits');

-- ---------------------------------------------------------------- one step: a refused permit leaves no job

create function pg_temp.refuse_permit() returns trigger language plpgsql as $$
begin
  if new.kind = 'Refused permit' then
    raise exception 'Test: permit refused.' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger quoted_permits_test_refuse before insert on public.job_permits
  for each row execute function pg_temp.refuse_permit();

select pg_temp.sign_in('d1000000-0000-4000-8000-000000000001');
select throws_ok($$select public.money_make_job((select id from t where name = 'fails'))$$,
                 '23514', 'Test: permit refused.', 'when the permit part fails, Make job fails');
select pg_temp.sign_out();
select is((select count(*)::int from public.jobs where quote_id = (select id from t where name = 'fails')), 0, 'and no job is made');
select is((select job_id from public.money_quotes where id = (select id from t where name = 'fails')), null,
          'and the quote still has no job, so it can be tried again');

-- ---------------------------------------------------------------- nothing else changed

select is((select count(*) from public.job_permits), (select permits + 2 from before_make), 'two permits made in all');
select is((select count(*) from public.job_permits where client_id = 'd2000000-0000-4000-8000-000000000000'),
          (select other_shop from before_make), 'Other Shop has no new permit');

select * from finish();
rollback;
