-- jobs_work_order_warnings_v1 made fast (overseer, 2026-12-23). Two things are checked:
-- 1. The same rows as before: the old logic (jobs_planning_warnings_for and the view as of 5.7,
--    copied here word for word as pg_temp functions) and the new one give the same warnings, kinds,
--    words and positions, for every work order of the business, read as the office, a tech on the
--    work, a tech who isn't, and another business; and the same packet lines (as_out).
--    Every kind is made: certification, waits-for (while out), permit (not approved, runs out,
--    starts later), vendor (none picked, quote too old) and to_buy (two lines; one line).
--    Overlap rows (slice 5.9, added after this fix, positions 500+) are left out of the comparison;
--    db/tests/overlap.sql checks them. Every other row and its position is still compared.
--    Explore #16 (jobs 0.10.10): the reference also makes the new "..., which is booked ..." line,
--    so it is compared too (db/tests/booked_waits_for.sql checks its rules). Explore #16 follow-up
--    (jobs 0.10.11): that line is left out once the work order is out or going out, in both.
-- 2. Fast: the whole view for Grand River in under 1 s on the seed (was 4-6 s), one work order in
--    under 0.2 s.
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

create temp table shop_day as
  select (now() at time zone time_zone)::date as d from public.clients where id = 'd1000000-0000-4000-8000-000000000000';
grant select on shop_day to public;
create function pg_temp.shop_today() returns date language sql as $$ select d from shop_day $$;

create function pg_temp.priya() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.tom() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.aaron() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000006'::uuid $$;
create function pg_temp.jordan() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000008'::uuid $$;
create function pg_temp.olive() returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

create temp table t_vals (k text primary key, v jsonb);
grant select, insert, update on t_vals to public;
create function pg_temp.keep(k text, v jsonb) returns void language sql as $$
  insert into t_vals values (k, v) on conflict (k) do update set v = excluded.v $$;
create function pg_temp.id(k text) returns uuid language sql as $$ select (v #>> '{}')::uuid from t_vals where k = $1 $$;
create function pg_temp.wo(n integer) returns uuid language sql as $$
  select w.id from public.work_orders w where w.job_id = pg_temp.id('job') and w.number = n $$;

-- ---------------------------------------------------------------- the old logic, word for word
-- jobs_planning_warnings_for as of 20261223160000_jobs_to_buy_warning.sql.
create function pg_temp.old_planning(work_order_id uuid, as_out boolean)
returns text[]
language sql
stable
as $$
  with w as (
    select x.id, x.job_id, x.status, x.work_on, x.start_time, o.kind, o.vendor_id, o.vendor_quote_good_until, o.client_id,
           old_planning.as_out
           or exists (select 1 from public.job_checkouts c where c.work_order_id = x.id and c.state = 'out') as is_out
    from public.work_order_v1 x
    join public.work_orders o on o.id = x.id
    where x.id = old_planning.work_order_id
  ), buy as (
    select b.what, b.status, b.requested_at, b.id
    from w
    join public.inventory_buy_v1 b on b.work_order_id = w.id
    where b.status in ('requested', 'ordered')
      and public.foundation_module_is_on('inventory')
  ), lines as (
    select 1 as grp, b.number as n1, ''::text as n2,
           format('Waits for WO %s %s, which isn''t done yet.', b.number, b.title) as message
    from w
    join public.work_order_waits_for f on f.work_order_id = w.id
    join public.work_orders b on b.id = f.waits_for_id
    where (w.is_out or w.status = 'done') and b.status not in ('done', 'cancelled')
    union all
    select 2, 0, p.kind || p.id::text,
           case when p.status <> 'approved' then format('%s isn''t approved yet.', p.kind)
                when p.valid_to is not null and w.work_on > p.valid_to
                  then format('%s runs out on %s, before this work order''s day.', p.kind, to_char(p.valid_to, 'YYYY-MM-DD'))
                else format('%s starts on %s, after this work order''s day.', p.kind, to_char(p.valid_from, 'YYYY-MM-DD')) end
    from w
    join public.job_permit_work_orders pw on pw.work_order_id = w.id
    join public.job_permits p on p.id = pw.permit_id
    where w.status in ('open', 'scheduled')
      and (p.status <> 'approved'
           or (w.work_on is not null and p.valid_to is not null and w.work_on > p.valid_to)
           or (w.work_on is not null and p.valid_from is not null and w.work_on < p.valid_from))
    union all
    select 3, 0, '', 'Pick the vendor for this outside work.'
    from w
    where w.kind = 'outside' and w.status in ('open', 'scheduled') and w.vendor_id is null
    union all
    select 3, 1, '', format('%s''s quote was good until %s.', v.name, to_char(w.vendor_quote_good_until, 'YYYY-MM-DD'))
    from w
    join public.customers_vendor_v1 v on v.id = w.vendor_id
    where w.kind = 'outside' and w.status in ('open', 'scheduled')
      and w.vendor_quote_good_until < public.foundation_client_today(w.client_id)
    union all
    select 4, 0, '',
           format('%s %s still to buy: %s.', count(*), case when count(*) = 1 then 'thing' else 'things' end,
                  string_agg(format('%s (%s)', buy.what, buy.status), ', ' order by buy.requested_at, buy.what, buy.id))
    from buy
    having count(*) > 0
    union all
    -- Explore #16 (jobs 0.10.10, overseer 2026-12-30: the reference gets the new line too, so the
    -- whole list is still compared): booked to start before the work order it waits for ends.
    select 5, b.number, 'booked',
           case when b.start_time is not null and b.expected_minutes is not null
                then format('Waits for WO %s %s, which is booked until %s on %s.', b.number, b.title,
                            to_char(b.work_on + b.start_time + make_interval(mins => b.expected_minutes), 'FMHH12:MI AM'),
                            to_char(b.work_on + b.start_time + make_interval(mins => b.expected_minutes), 'Mon FMDD, YYYY'))
                else format('Waits for WO %s %s, which is booked on %s.', b.number, b.title, to_char(b.work_on, 'Mon FMDD, YYYY'))
           end
    from w
    join public.work_order_waits_for f on f.work_order_id = w.id
    join public.work_order_v1 b on b.id = f.waits_for_id
    where w.status not in ('done', 'cancelled') and b.status not in ('done', 'cancelled')
      and not w.is_out  -- explore #16 follow-up (jobs 0.10.11): out or going out, "isn't done yet" only
      and w.work_on is not null and b.work_on is not null
      and (w.work_on < b.work_on
           or (w.work_on = b.work_on and w.start_time is not null and b.start_time is not null
               and b.expected_minutes is not null
               and w.work_on + w.start_time < b.work_on + b.start_time + make_interval(mins => b.expected_minutes)))
  )
  select coalesce(array_agg(message order by grp, n1, n2), '{}') from lines
$$;

-- jobs_work_order_warnings_v1 as of the same migration, as rows (the caller's own work orders).
create function pg_temp.old_view()
returns table (work_order_id uuid, job_id uuid, number integer, kind text, message text, "position" integer)
language sql
stable
as $$
  select w.id as work_order_id, w.job_id, w.number, x.kind, x.message, x.position
  from public.work_order_v1 w
  cross join lateral (
    select 'certification'::text as kind, regexp_replace(m.message, '^Warning: ', '') as message, m.position::integer
    from unnest(coalesce(public.scheduling_work_order_warnings(w.id), '{}'::text[])) with ordinality as m(message, position)
    union all
    select case when m.message like 'Waits for %' then 'waits_for'
                when m.message = 'Pick the vendor for this outside work.'
                  or m.message like '%''s quote was good until %' then 'vendor'
                when m.message ~ '^[0-9]+ things? still to buy: ' then 'to_buy'
                else 'permit' end,
           m.message, 1000 + m.position::integer
    from unnest(pg_temp.old_planning(w.id, false)) with ordinality as m(message, position)
  ) x
$$;

-- The same rows, both ways, for whoever is signed in.
create function pg_temp.same_rows(who text) returns setof text language plpgsql as $$
begin
  return next set_eq('select work_order_id, job_id, number, kind, message, "position" from public.jobs_work_order_warnings_v1 where kind <> ''overlap''',
                     'select * from pg_temp.old_view()',
                     format('same rows: %s sees the same warnings, kinds, words and positions as before', who));
end $$;

-- ---------------------------------------------------------------- every kind of warning (Priya)
-- WO 1 ours, today: two permits on it (not approved; ran out yesterday) and two things to buy.
-- WO 2 outside, tomorrow, no vendor. WO 3 outside, a vendor whose quote ran out yesterday.
-- WO 4 ours, today, needs Welding; Aaron supervises, Jordan crew (nobody holds Welding); waits for
--   WO 1 and WO 2; a permit that starts in 5 days; Aaron takes it out on a tablet.
-- WO 5 ours, no day, waits for WO 4; one thing to buy.

select pg_temp.sign_in(pg_temp.priya());
with j as (
  insert into public.jobs (customer_id, site_id, job_type_id, description)
  select c.id, s.id, t.id, 'Warnings speed check' from public.customers c
  join public.customer_sites s on s.customer_id = c.id and s.name = 'Pump shop'
  join public.job_types t on t.client_id = c.client_id and t.name = 'Inspection'
  where c.name = 'Brant Valley Pumps' returning id)
insert into t_vals (k, v) select 'job', to_jsonb(j.id) from j;
select pg_temp.keep('vendor', to_jsonb((select id from public.customers_vendor_v1 order by name limit 1)));

select public.jobs_save_work_order(pg_temp.wo(1), pg_temp.id('job'), 'Prepare base', pg_temp.shop_today(), null, null, null, '{}');
select public.jobs_save_work_order_plan(null, pg_temp.id('job'), 'Crane lift', pg_temp.shop_today() + 1, null, null, null, '{}',
                                        'outside', null, null, null, null);
select public.jobs_save_work_order_plan(null, pg_temp.id('job'), 'Haul away', pg_temp.shop_today() + 2, null, null, null, '{}',
                                        'outside', null, pg_temp.id('vendor'), null, pg_temp.shop_today() - 1);
select public.jobs_save_work_order(null, pg_temp.id('job'), 'Rig and move', pg_temp.shop_today(), '07:00', 240, null,
                                   array(select id from public.people_certification_kind_v1 where name = 'Welding'));
select public.jobs_save_work_order(null, pg_temp.id('job'), 'Set and level', null, null, null, null, '{}');
select public.scheduling_set_supervisor(pg_temp.wo(4), pg_temp.aaron());
select public.scheduling_add_crew(pg_temp.wo(4), pg_temp.jordan());
select public.jobs_set_waits_for(pg_temp.wo(4), array[pg_temp.wo(1), pg_temp.wo(2)]);
select public.jobs_set_waits_for(pg_temp.wo(5), array[pg_temp.wo(4)]);
select public.jobs_save_permit(null, pg_temp.id('job'), 'Hot work', null, null, null, 'needed', null, null, null,
                               array[pg_temp.wo(1)]);
select public.jobs_save_permit(null, pg_temp.id('job'), 'Building permit', null, null, null, 'approved',
                               pg_temp.shop_today() - 30, pg_temp.shop_today() - 1, null, array[pg_temp.wo(1)]);
select public.jobs_save_permit(null, pg_temp.id('job'), 'Road closure', null, null, null, 'approved',
                               pg_temp.shop_today() + 5, pg_temp.shop_today() + 9, null, array[pg_temp.wo(4)]);
select public.inventory_buy_request(pg_temp.wo(1), null, 'Shims', 1, 'pack', null, null);
select public.inventory_buy_request(pg_temp.wo(1), null, 'Anchor bolts', 8, null, null, null);
select public.inventory_buy_request(pg_temp.wo(5), null, 'Grout', 2, 'bag', null, null);
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.aaron());
select public.jobs_check_out_work_order(pg_temp.wo(4), 'tablet-S');
select pg_temp.sign_out();

-- ---------------------------------------------------------------- every kind shows (Priya)
select pg_temp.sign_in(pg_temp.priya());
select is((select array_agg(distinct kind order by kind) from public.jobs_work_order_warnings_v1 where job_id = pg_temp.id('job')),
          array['certification', 'permit', 'to_buy', 'vendor', 'waits_for'],
          'setup: the job has every kind of warning');
select is((select array_agg(message order by position) from public.jobs_work_order_warnings_v1 where work_order_id = pg_temp.wo(1)),
          pg_temp.old_planning(pg_temp.wo(1), false),
          'WO 1: both permits, then the to-buy line, in the old order');
select * from pg_temp.same_rows('the office (Priya)');
select is(public.jobs_planning_warnings_for(w.id, false), pg_temp.old_planning(w.id, false),
          format('planning, WO %s: the same lines as before', w.number))
from public.work_orders w where w.job_id = pg_temp.id('job') order by w.number;
select is(public.jobs_planning_warnings_for(w.id, true), pg_temp.old_planning(w.id, true),
          format('packet (as out), WO %s: the same lines as before', w.number))
from public.work_orders w where w.job_id = pg_temp.id('job') order by w.number;
select is(public.jobs_work_order_planning_warnings(pg_temp.wo(4)), pg_temp.old_planning(pg_temp.wo(4), false),
          'jobs_work_order_planning_warnings: WO 4 (out) the same');
select pg_temp.sign_out();

select pg_temp.sign_in(pg_temp.aaron());
select * from pg_temp.same_rows('a tech on the work (Aaron)');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select * from pg_temp.same_rows('a tech who isn''t on it (Tom)');
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.olive());
select * from pg_temp.same_rows('another business (Olive)');
select is((select count(*) from public.jobs_work_order_planning_lines_v1 where work_order_id = pg_temp.wo(1)), 0::bigint,
          'wall: Olive reads none of Grand River''s planning lines');
select pg_temp.sign_out();

-- The inventory add-on off: still the same both ways (the to-buy lines hide in both).
-- Manufacturing needs inventory, so it goes off first and back as it was after, whatever the seed has.
create temp table t_mfg_was as select is_on from public.client_modules
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'manufacturing';
update public.client_modules set is_on = false
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'manufacturing';
update public.client_modules set is_on = false
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'inventory';
select pg_temp.sign_in(pg_temp.priya());
select * from pg_temp.same_rows('the office, inventory add-on off');
select is((select count(*) from public.jobs_work_order_warnings_v1 where job_id = pg_temp.id('job') and kind = 'to_buy'), 0::bigint,
          'add-on off: no to_buy warning');
select pg_temp.sign_out();
update public.client_modules set is_on = true
where client_id = 'd1000000-0000-4000-8000-000000000000' and module = 'inventory';
update public.client_modules c set is_on = w.is_on from t_mfg_was w
where c.client_id = 'd1000000-0000-4000-8000-000000000000' and c.module = 'manufacturing';

-- ---------------------------------------------------------------- fast
create temp table t_time (k text primary key, ms numeric);
grant select, insert on t_time to public;
create function pg_temp.time_it(k text, q text) returns void language plpgsql as $$
declare t0 timestamptz := clock_timestamp();
begin
  execute q;
  insert into t_time values (k, extract(epoch from clock_timestamp() - t0) * 1000);
end $$;

select pg_temp.sign_in(pg_temp.priya());
select pg_temp.time_it('office_all', 'select count(*) from public.jobs_work_order_warnings_v1');
select pg_temp.time_it('office_one', format('select count(*) from public.jobs_work_order_warnings_v1 where work_order_id = %L', pg_temp.wo(4)));
select pg_temp.sign_out();
select pg_temp.sign_in(pg_temp.tom());
select pg_temp.time_it('tech_all', 'select count(*) from public.jobs_work_order_warnings_v1');
select pg_temp.sign_out();

select cmp_ok((select ms from t_time where k = 'office_all'), '<', 1000::numeric,
              'fast: the whole view for Grand River, as the office, in under 1 s (was 4-6 s)');
select cmp_ok((select ms from t_time where k = 'tech_all'), '<', 1000::numeric,
              'fast: the whole view, as a tech, in under 1 s');
select cmp_ok((select ms from t_time where k = 'office_one'), '<', 200::numeric,
              'fast: one work order in under 0.2 s');
select diag(format('timings (ms): %s', (select string_agg(format('%s %s', k, round(ms)), ', ' order by k) from t_time)));

select * from finish();
rollback;
