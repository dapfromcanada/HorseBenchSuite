-- Slice 5.9 (Derek approved 2026-12-23; oversight/SPEC_DRAFT_5_9_names_and_overlap.md): jobs carries
-- scheduling's overlap warning (scheduling_work_order_overlaps) as kind 'overlap' in
-- jobs_work_order_warnings_v1 and the tablet packet. After the certification rows, before the
-- planning ones; on both work orders; gone when the times stop overlapping (back-to-back isn't one);
-- never a block; the wall between businesses. Everything is rolled back.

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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

-- Grand River: Priya office, Sofia Duarte tech (holds Welding). Other Shop: Olive.
create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.sofia() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000004'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v jsonb);
grant select, insert, update on t_vals to public;
create function pg_temp.keep(k text, v jsonb) returns void language sql as $$
  insert into t_vals values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.got(k text) returns jsonb language sql as $$ select v from t_vals where t_vals.k = $1 $$;
create function pg_temp.id(k text) returns uuid language sql as $$ select (v #>> '{}')::uuid from t_vals where k = $1 $$;
create function pg_temp.kinds(wo uuid) returns text[] language sql as $$
  select coalesce(array_agg(x.kind order by x.position), '{}') from public.jobs_work_order_warnings_v1 x where x.work_order_id = wo $$;
create function pg_temp.overlaps(wo uuid) returns text[] language sql as $$
  select coalesce(array_agg(x.message order by x.position), '{}') from public.jobs_work_order_warnings_v1 x
  where x.work_order_id = wo and x.kind = 'overlap' $$;

select is((select version from public.module_versions where module = 'jobs'), '0.10.10', 'version: jobs 0.10.10 (booked before the work order it waits for ends, explore #16)');

-- ---------------------------------------------------------------- the job (Priya)
-- Sofia on two work orders 40 days out (clear of her seeded work), 9:00 for 2 hours and 10:00 for 1 hour; the second also
-- waits for the first (a planning line, to check the order: overlap before planning).

select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Overlap check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', to_jsonb(j.id) from j;
select pg_temp.keep('a', to_jsonb(public.jobs_save_work_order(null, pg_temp.id('job'), 'Lift', pg_temp.shop_today() + 40, '09:00', 120, null, '{}')));
select pg_temp.keep('b', to_jsonb(public.jobs_save_work_order(null, pg_temp.id('job'), 'Weld frame', pg_temp.shop_today() + 40, '10:00', 60, null, '{}')));
select pg_temp.keep('c', to_jsonb(public.jobs_save_work_order(null, pg_temp.id('job'), 'Paint', pg_temp.shop_today() + 40, '14:00', 60, null, '{}')));
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.id('a'), pg_temp.sofia()),
                'never a block: Sofia on the first');
select lives_ok(format('select public.scheduling_set_supervisor(%L, %L)', pg_temp.id('b'), pg_temp.sofia()),
                'never a block: Sofia on the second, whose time overlaps');
select public.scheduling_set_supervisor(pg_temp.id('c'), pg_temp.sofia());
select public.jobs_set_waits_for(pg_temp.id('b'), array[pg_temp.id('a')]);

-- ---------------------------------------------------------------- the warning, on both
select ok(cardinality(public.scheduling_work_order_overlaps(pg_temp.id('a'))) > 0, 'setup: scheduling finds the overlap');
select is(pg_temp.overlaps(pg_temp.id('a')), public.scheduling_work_order_overlaps(pg_temp.id('a')),
          'overlap: the first work order carries scheduling''s sentences, word for word');
select is(pg_temp.overlaps(pg_temp.id('b')), public.scheduling_work_order_overlaps(pg_temp.id('b')),
          'overlap: and the second');
select ok((pg_temp.overlaps(pg_temp.id('a')))[1] like 'Sofia Duarte is also on Job % · WO %', 'overlap: it names Sofia and the other work order');
select ok(not (pg_temp.overlaps(pg_temp.id('a')))[1] like 'Warning:%', 'overlap: no "Warning: " in front, like the others in the view');
select is(pg_temp.overlaps(pg_temp.id('c')), '{}'::text[], 'overlap: none on the 14:00 one');
select is((select array_agg(position order by position) from public.jobs_work_order_warnings_v1
           where work_order_id = pg_temp.id('a') and kind = 'overlap'),
          (select array_agg(500 + n order by n) from generate_series(1, cardinality(public.scheduling_work_order_overlaps(pg_temp.id('a')))) n),
          'order: overlap rows at 500 and up');
select ok(not exists (select 1 from public.jobs_work_order_warnings_v1 a, public.jobs_work_order_warnings_v1 b
                      where a.work_order_id = b.work_order_id and a.kind = 'overlap' and b.kind = 'certification'
                        and a.position < b.position),
          'order: after every certification row');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the tablet packet (Sofia takes B out)
select pg_temp.sign_in(pg_temp.sofia());
select pg_temp.keep('packet', public.jobs_check_out_work_order(pg_temp.id('b'), 'tablet-O'));
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.priya());
select is((select array(select jsonb_array_elements_text(pg_temp.got('packet') -> 'warnings'))),
          public.scheduling_work_order_overlaps(pg_temp.id('b'))
            || array['Waits for WO ' || (select number from public.work_orders where id = pg_temp.id('a')) || ' Lift, which isn''t done yet.',
                     -- explore #16 (jobs 0.10.10): B starts at 10:00, before A's booked end (11:00)
                     'Waits for WO ' || (select number from public.work_orders where id = pg_temp.id('a')) || ' Lift, which is booked until 11:00 AM on '
                       || to_char(pg_temp.shop_today() + 40, 'Mon FMDD, YYYY') || '.'],
          'packet: the overlap sentence, then the waits-for ones (no certification warning here)');
select is(pg_temp.kinds(pg_temp.id('b')), array['overlap', 'waits_for', 'waits_for'], 'view: the same order while it''s out, overlap then waits_for');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the wall
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.jobs_work_order_warnings_v1 where kind = 'overlap'), 0::bigint,
          'wall: Other Shop sees no Grand River overlap');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- moved apart: gone
-- The first moves to 8:00 for 2 hours: back-to-back with the second (10:00), not an overlap.
select pg_temp.sign_in(pg_temp.priya());
select public.jobs_save_work_order(pg_temp.id('a'), pg_temp.id('job'), 'Lift', pg_temp.shop_today() + 40, '08:00', 120, null, '{}');
select is(pg_temp.overlaps(pg_temp.id('a')), '{}'::text[], 'back-to-back: no overlap on the first');
select is(pg_temp.overlaps(pg_temp.id('b')), '{}'::text[], 'back-to-back: nor on the second');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- the seed's own overlap (job 1352)
-- Shell's 5.9 seed puts Sofia on two overlapping work orders of job 1352. Whatever the seed holds,
-- each of its work orders carries exactly scheduling's overlap sentences, in order.
select pg_temp.sign_in(pg_temp.priya());
select is((select count(*) from public.work_order_v1 w join public.jobs j on j.id = w.job_id
           where j.client_id = 'd1000000-0000-4000-8000-000000000000' and j.number = 1352
             and pg_temp.overlaps(w.id) is distinct from coalesce(public.scheduling_work_order_overlaps(w.id), '{}'::text[])), 0::bigint,
          'seed: job 1352''s work orders carry exactly scheduling''s overlap sentences');
select pg_temp.sign_out();

select * from finish();
rollback;
