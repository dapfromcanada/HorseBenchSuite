-- Overseer's own probes of slice (f): people's cert check and customers' rules. Everything rolls back.
\set ON_ERROR_STOP off
\pset tuples_only on
begin;

create temp table probe_result (n serial, check_name text, ok boolean, detail text);
grant all on probe_result to authenticated, anon;
grant usage on sequence probe_result_n_seq to authenticated, anon;

create or replace function pg_temp.expect_refused(label text, sql text) returns void language plpgsql as $$
begin
  begin
    execute sql;
    insert into probe_result (check_name, ok, detail) values (label, false, 'NOT refused');
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, true, sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_rows(label text, sql text, want bigint) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got = want, format('got %s, want %s', got, want));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
create or replace function pg_temp.expect_text(label text, sql text, want text) returns void language plpgsql as $$
declare got text;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got is not distinct from want, format('got %s | want %s', got, want));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, false, 'error: ' || sqlerrm);
  end;
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Ids looked up as postgres before switching role.
create temp table ids as
select
  (select id from public.certification_kinds where client_id='d1000000-0000-4000-8000-000000000000' and name='Hydraulics repair') as hyd,
  (select id from public.certification_kinds where client_id='d1000000-0000-4000-8000-000000000000' and name='Lockout/tagout') as lot,
  (select id from public.certification_kinds where client_id='d1000000-0000-4000-8000-000000000000' and name='CNC lathe') as lathe,
  (select id from public.certification_kinds where client_id='d2000000-0000-4000-8000-000000000000' limit 1) as other_kind,
  (select id from public.customers where client_id='d1000000-0000-4000-8000-000000000000' and name='Paris Plains Dairy') as ppd,
  (select id from public.customers where client_id='d1000000-0000-4000-8000-000000000000' and name='Brant Valley Pumps') as bvp,
  (select s.id from public.customer_sites s join public.customers c on c.id=s.customer_id where c.name='Paris Plains Dairy' and s.name='Main barn') as barn,
  (select s.id from public.customer_sites s join public.customers c on c.id=s.customer_id where c.name='Brant Valley Pumps' limit 1) as bvp_site,
  (select e.id from public.customer_equipment e join public.customer_sites s on s.id=e.site_id where s.name='Main barn' and e.name='Milk pump #2') as pump2,
  (select e.id from public.customer_equipment e where e.name ilike 'Feed mixer%' limit 1) as mixer,
  (select id from public.customer_sites where client_id='d2000000-0000-4000-8000-000000000000' limit 1) as other_site,
  (select id from public.customers where client_id='d2000000-0000-4000-8000-000000000000' limit 1) as other_cust,
  (select id from public.person_certifications where user_id='d1000000-0000-4000-8000-000000000003' limit 1) as marcus_cert,
  (select (now() at time zone coalesce((select time_zone from public.clients where id='d1000000-0000-4000-8000-000000000000'),'America/Toronto'))::date) as today;
grant select on ids to authenticated, anon;
select 'ids: ' || row_to_json(ids)::text from ids;

-- ---- As Priya (office, Grand River) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
select pg_temp.expect_rows('Tom hyd+LOTO today+2: no problems', $q$select count(*) from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[hyd,lot], today+2)$q$, 0);
select pg_temp.expect_rows('Tom hyd+LOTO today+7 (expiry day): no problems', $q$select count(*) from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[hyd,lot], today+7)$q$, 0);
select pg_temp.expect_text('Tom hyd+LOTO today+8: LOTO expired', $q$select string_agg(kind_name||':'||problem||':'||(expires_on - (select today from ids)),',') from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[hyd,lot], today+8)$q$, 'Lockout/tagout:expired:7');
select pg_temp.expect_text('Jordan hyd+LOTO: both missing', $q$select string_agg(kind_name||':'||problem,',' order by kind_name) from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000008', array[hyd,lot], today+2)$q$, 'Hydraulics repair:missing,Lockout/tagout:missing');
select pg_temp.expect_text('Mei CNC lathe today: expired', $q$select string_agg(problem,',') from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000007', array[lathe], today)$q$, 'expired');
select pg_temp.expect_rows('Unknown kind id counts as a problem (never a silent OK)', $q$select count(*) from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[gen_random_uuid()], current_date)$q$, 1);
select pg_temp.expect_rows('Other business kind id counts as a problem', $q$select count(*) from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[other_kind], today) where other_kind is not null$q$, 1);
select pg_temp.expect_text('Other Shop person: not_active, no kind names', $q$select string_agg(problem||':'||coalesce(kind_name,''),',') from ids, public.people_missing_certifications('d2000000-0000-4000-8000-000000000002', array[hyd], today)$q$, 'not_active:');
select pg_temp.expect_refused('Null day refused', $q$select * from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[hyd], null)$q$);
select pg_temp.expect_rows('Office sees no Other Shop cert kinds', $q$select count(*) from public.certification_kinds where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop person certs', $q$select count(*) from public.person_certifications where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop customers', $q$select count(*) from public.customers where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop sites', $q$select count(*) from public.customer_sites where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop equipment', $q$select count(*) from public.customer_equipment where client_id='d2000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Office sees no Other Shop rows in views', $q$select (select count(*) from public.customers_customer_v1 c where c.id=(select other_cust from ids)) + (select count(*) from public.people_certification_v1 v where v.user_id::text like 'd2%')$q$, 0);
select pg_temp.expect_rows('Office: update of Other Shop customer changes 0 rows', $q$with u as (update public.customers set name='hacked' where client_id='d2000000-0000-4000-8000-000000000000' returning 1) select count(*) from u$q$, 0);
select pg_temp.expect_refused('Office cannot add a cert row in Other Shop', $q$insert into public.person_certifications (client_id, user_id, kind_id, issued_on) select 'd2000000-0000-4000-8000-000000000000', 'd2000000-0000-4000-8000-000000000002', hyd, today from ids$q$);
select pg_temp.expect_refused('Office cannot give Tom another business''s kind', $q$insert into public.person_certifications (user_id, kind_id, issued_on) select 'd1000000-0000-4000-8000-000000000005', other_kind, today from ids$q$);
select pg_temp.expect_rows('Place fits: Paris Plains / Main barn / Milk pump #2', $q$select count(*) from ids, lateral (select public.customers_check_place(ppd, barn, pump2)) x$q$, 1);
select pg_temp.expect_refused('Place: Main barn with Feed mixer refused', $q$select public.customers_check_place(ppd, barn, mixer) from ids where mixer is not null$q$);
select pg_temp.expect_refused('Place: Brant site with Paris customer refused', $q$select public.customers_check_place(ppd, bvp_site, null) from ids$q$);
select pg_temp.expect_refused('Place: Other Shop site refused', $q$select public.customers_check_place(other_cust, other_site, null) from ids where other_site is not null$q$);
select pg_temp.expect_refused('Equipment cannot move to another customer''s site', $q$update public.customer_equipment set site_id=(select bvp_site from ids) where id=(select pump2 from ids)$q$);
select pg_temp.expect_refused('Site cannot move to another customer', $q$update public.customer_sites set customer_id=(select bvp from ids) where id=(select barn from ids)$q$);
select pg_temp.expect_refused('Kinds cannot be deleted', $q$delete from public.certification_kinds where id=(select lathe from ids)$q$);
select pg_temp.expect_refused('Expiry before issue refused', $q$update public.person_certifications set expires_on = issued_on - 1 where id=(select marcus_cert from ids)$q$);
-- Archive LOTO, then the check must say archived (not a silent pass).
update public.certification_kinds set archived_at = now() where id = (select lot from ids);
select pg_temp.expect_text('Archived kind is a problem in the check', $q$select string_agg(problem,',') from ids, public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[lot], today+2)$q$, 'archived');
select pg_temp.expect_refused('Archived kind cannot be given out', $q$insert into public.person_certifications (user_id, kind_id, issued_on) select 'd1000000-0000-4000-8000-000000000008', lot, today from ids$q$);
reset role;

-- ---- As Marcus (tech, Grand River) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
select pg_temp.expect_refused('Tech cannot extend own cert', $q$update public.person_certifications set expires_on = expires_on + 1000 where id=(select marcus_cert from ids)$q$);
select pg_temp.expect_refused('Tech cannot give self a cert', $q$insert into public.person_certifications (user_id, kind_id, issued_on) select 'd1000000-0000-4000-8000-000000000003', hyd, today from ids$q$);
select pg_temp.expect_refused('Tech cannot delete own cert', $q$delete from public.person_certifications where id=(select marcus_cert from ids)$q$);
select pg_temp.expect_refused('Tech cannot add a cert kind', $q$insert into public.certification_kinds (name) values ('Probe kind')$q$);
select pg_temp.expect_refused('Tech cannot add a customer', $q$select public.customers_add_customer('Probe Co', null, null, null, null, 'Yard', null, null, null, null, null)$q$);
select pg_temp.expect_refused('Tech cannot rename a customer', $q$update public.customers set name='x' where id=(select ppd from ids)$q$);
select pg_temp.expect_refused('Tech cannot delete a customer', $q$select public.customers_delete('customer', (select bvp from ids))$q$);
select pg_temp.expect_rows('Tech can read Grand River''s 5 customers', $q$select count(*) from public.customers$q$, 5);
reset role;

-- ---- Not signed in ----
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.expect_refused('Nobody signed in: check refused', $q$select * from public.people_missing_certifications('d1000000-0000-4000-8000-000000000005', array[]::uuid[], current_date)$q$);
select pg_temp.expect_rows('Nobody signed in: no customers', $q$select count(*) from public.customers$q$, 0);
reset role;

select n || '. ' || case when ok then 'PASS' else 'FAIL' end || ' ' || check_name || ' -- ' || coalesce(detail,'') from probe_result order by n;
select 'TOTAL ' || count(*) filter (where ok) || ' pass, ' || count(*) filter (where not ok) || ' fail' from probe_result;
rollback;


