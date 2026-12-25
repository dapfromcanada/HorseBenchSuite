-- Slice 5.9 (Derek approved 2026-12-23; oversight/SPEC_DRAFT_5_9_names_and_overlap.md): a tech
-- sees other people's names on the schedule, where they saw no name before. Names come from
-- foundation_person_name_v1: the name only, own shop only. Checked on every scheduling view that
-- carries a name: scheduling_assignment_v1 and v2, scheduling_work_order_people_v1 and
-- scheduling_work_order_v1's supervisor. Seed only; rolled back.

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

create function pg_temp.priya()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.marcus() returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.sofia()  returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000004'::uuid $$;
create function pg_temp.tom()    returns uuid language sql as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.olive()  returns uuid language sql as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;

-- Rows naming someone other than the signed-in person, and how many of them have no name.
create function pg_temp.others(uid uuid, out v text, out n bigint, out unnamed bigint) returns setof record language sql as $$
  select 'scheduling_assignment_v1', count(*), count(*) filter (where person_name is null)
    from public.scheduling_assignment_v1 where user_id <> uid
  union all
  select 'scheduling_assignment_v2', count(*), count(*) filter (where person_name is null)
    from public.scheduling_assignment_v2 where user_id <> uid
  union all
  select 'scheduling_work_order_people_v1', count(*), count(*) filter (where person_name is null)
    from public.scheduling_work_order_people_v1 where user_id <> uid
  union all
  select 'scheduling_work_order_v1 supervisor', count(*), count(*) filter (where supervisor_name is null)
    from public.scheduling_work_order_v1 where supervisor_id <> uid $$;

-- 1. Tom, a tech, sees everyone else's name on each view.
select pg_temp.sign_in(pg_temp.tom());
create temp table tom_sees as select * from pg_temp.others(pg_temp.tom());
select cmp_ok(n, '>', 0::bigint, 'Tom sees other people''s rows on ' || v) from tom_sees;
select is(unnamed, 0::bigint, 'Tom sees a name on every other person''s row on ' || v) from tom_sees;

-- 2. The name is the person's full name, e.g. Sofia Duarte.
select is((select distinct person_name from public.scheduling_assignment_v1 where user_id = pg_temp.sofia()),
          'Sofia Duarte', 'Tom sees "Sofia Duarte" on her assignments');
select is((select distinct person_name from public.scheduling_work_order_people_v1 where user_id = pg_temp.sofia()),
          'Sofia Duarte', 'Tom sees "Sofia Duarte" on her work orders');

-- 3. Marcus, another tech, too.
select is(sum(unnamed), 0::numeric, 'Marcus sees a name on every other person''s row') from pg_temp.others(pg_temp.marcus());
select pg_temp.sign_out();

-- 4. The office still sees every name.
select pg_temp.sign_in(pg_temp.priya());
select is(sum(unnamed), 0::numeric, 'Priya sees a name on every other person''s row') from pg_temp.others(pg_temp.priya());
select pg_temp.sign_out();

-- 5. Another shop sees none of Grand River's rows, and so none of its names.
select pg_temp.sign_in(pg_temp.olive());
select is((select count(*) from public.scheduling_assignment_v2 where user_id::text like 'd1000000-%')
          + (select count(*) from public.scheduling_work_order_people_v1 where user_id::text like 'd1000000-%')
          + (select count(*) from public.scheduling_work_order_v1 where supervisor_id::text like 'd1000000-%'),
          0::bigint, 'Olive (Other Shop) sees no Grand River person, so no Grand River name');
select pg_temp.sign_out();

-- 6. Version.
select is((select version from public.module_versions where module = 'scheduling'), '0.9.1', 'version: scheduling 0.9.1');

select * from finish();
rollback;