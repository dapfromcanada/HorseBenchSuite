-- Overseer's own probes of slice (k): money and inventory. Everything rolls back.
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
create or replace function pg_temp.expect_none(label text, sql text) returns void language plpgsql as $$
declare got bigint;
begin
  begin
    execute sql into got;
    insert into probe_result (check_name, ok, detail) values (label, got = 0, format('got %s rows', got));
  exception when others then
    insert into probe_result (check_name, ok, detail) values (label, true, 'refused: ' || sqlerrm);
  end;
end $$;
grant execute on all functions in schema pg_temp to authenticated, anon;


create temp table ids as
select
  'd1000000-0000-4000-8000-000000000000'::uuid as gr,
  'd2000000-0000-4000-8000-000000000000'::uuid as os,
  (select id from public.customers where client_id='d1000000-0000-4000-8000-000000000000' and name='Paris Plains Dairy') as ppd,
  (select s.id from public.customer_sites s join public.customers c on c.id=s.customer_id where c.name='Paris Plains Dairy' and s.name='Main barn') as barn,
  (select id from public.job_types where client_id='d1000000-0000-4000-8000-000000000000' and name='Hydraulic pump rebuild') as hpr,
  public.foundation_client_today('d1000000-0000-4000-8000-000000000000') as today;
grant select on ids to authenticated, anon;
grant all on probe_result to service_role; grant usage on sequence probe_result_n_seq to service_role; grant execute on all functions in schema pg_temp to service_role; grant select on ids to service_role;

-- ==== slice (k) probes: money and inventory ====
create temp table k as select
  (select j.id from public.jobs j where j.client_id='d1000000-0000-4000-8000-000000000000' and j.status='done'
     and not exists (select 1 from public.money_invoices i where i.job_id=j.id and i.status<>'void') order by j.number limit 1) as done1,
  (select j.id from public.jobs j where j.client_id='d1000000-0000-4000-8000-000000000000' and j.status='done'
     and not exists (select 1 from public.money_invoices i where i.job_id=j.id and i.status<>'void') order by j.number offset 1 limit 1) as done2,
  (select j.id from public.jobs j where j.client_id='d1000000-0000-4000-8000-000000000000' and j.status='done'
     and not exists (select 1 from public.money_invoices i where i.job_id=j.id and i.status<>'void') order by j.number offset 2 limit 1) as done3,
  (select j.id from public.jobs j where j.client_id='d1000000-0000-4000-8000-000000000000' and j.status='scheduled' order by j.number limit 1) as sched,
  (select j.id from public.jobs j where j.client_id='d1000000-0000-4000-8000-000000000000' and j.number=1350) as out1350,
  (select j.id from public.jobs j where j.client_id='d2000000-0000-4000-8000-000000000000' and j.status='scheduled' order by j.number limit 1) as os_sched,
  (select id from public.inventory_items where client_id='d1000000-0000-4000-8000-000000000000' and part_number='SK-220') as sk220,
  (select id from public.inventory_items where client_id='d1000000-0000-4000-8000-000000000000' and part_number='HYD-OIL-46') as oil,
  (select id from public.inventory_locations where client_id='d1000000-0000-4000-8000-000000000000' and name='Shop') as shop;
grant select on k to authenticated, anon, service_role;
create temp table kv (name text primary key, v text);
grant all on kv to authenticated, anon, service_role;

select pg_temp.expect_rows('setup: 3 uninvoiced done GR jobs to use', $q$select count(*) from (select done1 x from k union all select done2 from k union all select done3 from k) s where x is not null$q$, 3);
select pg_temp.expect_rows('seed: GR next invoice number is 2326', $q$select next_invoice_number from public.money_settings where client_id='d1000000-0000-4000-8000-000000000000'$q$, 2326);
select pg_temp.expect_rows('seed: 325 GR invoices, all paid', $q$select count(*) from public.money_invoice_v1 v join public.money_invoices i using (id) where i.client_id='d1000000-0000-4000-8000-000000000000' and v.status='approved' and v.balance_cents=0$q$, 325);

-- ---- Priya, office ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
insert into kv values ('inv1', public.money_draft_from_job((select done1 from k))::text);
select pg_temp.expect_refused('a second invoice for the same job', $q$select public.money_draft_from_job((select done1 from k))$q$);
select pg_temp.expect_refused('no invoice from a job not done', $q$select public.money_draft_from_job((select sched from k))$q$);
select pg_temp.expect_rows('draft has no number', $q$select count(*) from public.money_invoices where id=(select v::uuid from kv where name='inv1') and number is null$q$, 1);
select pg_temp.expect_rows('totals: subtotal = sum of lines', $q$select (select subtotal_cents from public.money_invoices where id=(select v::uuid from kv where name='inv1')) - (select sum(amount_cents) from public.money_invoice_lines where invoice_id=(select v::uuid from kv where name='inv1'))$q$, 0);
select pg_temp.expect_rows('totals: tax is 13% rounded half up', $q$select (select tax_cents - floor(subtotal_cents*13/100.0 + 0.5) from public.money_invoices where id=(select v::uuid from kv where name='inv1'))$q$, 0);
select pg_temp.expect_rows('totals: total = subtotal + tax', $q$select (select total_cents - subtotal_cents - tax_cents from public.money_invoices where id=(select v::uuid from kv where name='inv1'))$q$, 0);
select pg_temp.expect_refused('a line of qty 0', $q$select public.money_add_line((select v::uuid from kv where name='inv1'),'other','probe',0,100,null)$q$);
select pg_temp.expect_refused('a negative price', $q$select public.money_add_line((select v::uuid from kv where name='inv1'),'other','probe',1,-1,null)$q$);
select pg_temp.expect_refused('direct write of invoice totals', $q$update public.money_invoices set total_cents=1 where id=(select v::uuid from kv where name='inv1') returning 1$q$);
select pg_temp.expect_rows('totals unchanged after the attempt', $q$select count(*) from public.money_invoices where id=(select v::uuid from kv where name='inv1') and total_cents=1$q$, 0);
select pg_temp.expect_refused('payment on a draft', $q$select public.money_record_payment((select v::uuid from kv where name='inv1'),100,current_date,'cash',null)$q$);
select pg_temp.expect_rows('approve gives 2326', $q$select public.money_approve((select v::uuid from kv where name='inv1'))$q$, 2326);
select pg_temp.expect_refused('approved invoice is locked', $q$select public.money_add_line((select v::uuid from kv where name='inv1'),'other','probe',1,100,null)$q$);
select pg_temp.expect_refused('approve twice', $q$select public.money_approve((select v::uuid from kv where name='inv1'))$q$);
select pg_temp.expect_refused('pay more than owing', $q$select public.money_record_payment((select v::uuid from kv where name='inv1'),(select total_cents+1 from public.money_invoices where id=(select v::uuid from kv where name='inv1'))::int,public.foundation_client_today(),'cash',null)$q$);
select pg_temp.expect_refused('void with no reason', $q$select public.money_void((select v::uuid from kv where name='inv1'), '  ')$q$);
select public.money_void((select v::uuid from kv where name='inv1'), 'probe void');
insert into kv values ('inv1b', public.money_draft_from_job((select done1 from k))::text);
select pg_temp.expect_rows('after a void the job can be invoiced again; next number is 2327, 2326 not reused', $q$select public.money_approve((select v::uuid from kv where name='inv1b'))$q$, 2327);
select public.money_record_payment((select v::uuid from kv where name='inv1b'),100,public.foundation_client_today(),'cash','probe');
select pg_temp.expect_rows('balance down by the payment', $q$select (select total_cents from public.money_invoices where id=(select v::uuid from kv where name='inv1b')) - (select balance_cents from public.money_invoice_v1 where id=(select v::uuid from kv where name='inv1b'))$q$, 100);
select pg_temp.expect_refused('void a paid invoice (X1, Derek 2026-12-18)', $q$select public.money_void((select v::uuid from kv where name='inv1b'), 'probe void paid')$q$);
select pg_temp.expect_rows('paid invoice still approved after the refused void', $q$select count(*) from public.money_invoices where id=(select v::uuid from kv where name='inv1b') and status<>'void'$q$, 1);
select pg_temp.expect_refused('payment dated tomorrow (X3, Derek 2026-12-18)', $q$select public.money_record_payment((select v::uuid from kv where name='inv1b'),1,public.foundation_client_today()+1,'cash',null)$q$);
insert into kv values ('inv2', public.money_draft_from_job((select done2 from k))::text);
insert into kv values ('inv3', public.money_draft_from_job((select done3 from k))::text);
select pg_temp.expect_refused('direct delete of a payment', $q$delete from public.money_payments where invoice_id=(select v::uuid from kv where name='inv1b') returning 1$q$);
reset role;

-- ---- Tom, tech ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000005","role":"authenticated"}', true);
select pg_temp.expect_none('a tech sees no invoices', $q$select count(*) from public.money_invoices$q$);
select pg_temp.expect_none('a tech sees no invoice view rows', $q$select count(*) from public.money_invoice_v1$q$);
select pg_temp.expect_refused('a tech cannot approve', $q$select public.money_approve((select v::uuid from kv where name='inv2'))$q$);
select pg_temp.expect_refused('a tech cannot draft', $q$select public.money_draft_from_job((select done3 from k))$q$);
select pg_temp.expect_refused('a tech cannot allocate parts', $q$select public.inventory_allocate((select sched from k),(select sk220 from k),1,(select shop from k))$q$);
reset role;

-- ---- an agent token (Priya's user, marked as agent) ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated","app_metadata":{"hbs_agent":"true"}}', true);
select pg_temp.expect_refused('an agent cannot approve', $q$select public.money_approve((select v::uuid from kv where name='inv2'))$q$);
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated","hbs_agent":true}', true);
select pg_temp.expect_refused('an agent (top-level claim) cannot approve', $q$select public.money_approve((select v::uuid from kv where name='inv2'))$q$);
reset role;

-- ---- our side ----
set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select pg_temp.expect_refused('our side (service role) cannot approve', $q$select public.money_approve((select v::uuid from kv where name='inv2'))$q$);
reset role;
select pg_temp.expect_refused('postgres with no person cannot approve', $q$select public.money_approve((select v::uuid from kv where name='inv2'))$q$);
select pg_temp.expect_rows('inv2 still a draft with no number', $q$select count(*) from public.money_invoices where id=(select v::uuid from kv where name='inv2') and status='draft' and number is null$q$, 1);

-- ---- Inventory, as Priya ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d1000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
insert into kv values ('sk_before', (select on_hand from public.inventory_item_v1 where id=(select sk220 from k) and location_id=(select shop from k))::text);
select pg_temp.expect_refused('allocate to a job out on a tablet', $q$select public.inventory_allocate((select out1350 from k),(select sk220 from k),1,(select shop from k))$q$);
-- Slice 5.8 (Derek 2026-12-23): a short shelf is saved and flagged "Count this part", not refused.
-- The step is undone (raise and catch) so the later on-hand checks see the same stock as before;
-- the results are written after the undo so they stay.
do $do$
declare below bigint := -1; flagged bigint := -1; err text := null;
begin
  begin
    perform public.inventory_allocate((select sched from k),(select sk220 from k),100000,(select shop from k));
    select count(*) filter (where on_hand < 0), count(*) filter (where warning like 'Count this part%')
      into below, flagged
      from public.inventory_item_v1 where id=(select sk220 from k) and location_id=(select shop from k);
    raise exception 'probe undo';
  exception when others then
    if sqlerrm <> 'probe undo' then err := sqlerrm; end if;
  end;
  insert into probe_result (check_name, ok, detail) values
    ('allocate more than on hand is saved: shop now below zero', err is null and below = 1, coalesce('error: ' || err, format('got %s, want 1', below))),
    ('the short part is flagged Count this part', err is null and flagged = 1, coalesce('error: ' || err, format('got %s, want 1', flagged)));
end $do$;
select pg_temp.expect_refused('half of an each item', $q$select public.inventory_allocate((select sched from k),(select sk220 from k),0.5,(select shop from k))$q$);
select pg_temp.expect_refused('allocate to a done job', $q$select public.inventory_allocate((select done3 from k),(select sk220 from k),1,(select shop from k))$q$);
select public.inventory_allocate((select sched from k),(select sk220 from k),1,(select shop from k));
select pg_temp.expect_rows('on hand down by 1 after allocate', $q$select (select v::numeric from kv where name='sk_before') - (select on_hand from public.inventory_item_v1 where id=(select sk220 from k) and location_id=(select shop from k))$q$, 1);
select pg_temp.expect_refused('return more than allocated', $q$select public.inventory_return((select sched from k),(select sk220 from k),2)$q$);
select public.inventory_allocate((select sched from k),(select oil from k),2.5,(select shop from k));
select pg_temp.expect_rows('litres can be parts of a unit (2.5 L allocated)', $q$select (sum(qty)*10)::bigint from public.inventory_moves where job_id=(select sched from k) and item_id=(select oil from k) and kind='allocate'$q$, 25);
select pg_temp.expect_refused('edit a stock move', $q$update public.inventory_moves set qty=99 where job_id=(select sched from k) returning 1$q$);
select pg_temp.expect_refused('delete a stock move', $q$delete from public.inventory_moves where job_id=(select sched from k) returning 1$q$);
select pg_temp.expect_refused('direct allocate move written by an app user', $q$insert into public.inventory_moves (client_id,item_id,kind,qty,location_id,job_id,by_user_id,at) values ('d1000000-0000-4000-8000-000000000000',(select sk220 from k),'allocate',1,(select shop from k),(select sched from k),'d1000000-0000-4000-8000-000000000002',now()) returning 1$q$);
select pg_temp.expect_refused('a second part with the same number', $q$insert into public.inventory_items (client_id,part_number,name,unit,cost_cents,price_cents,currency,reorder_level) values ('d1000000-0000-4000-8000-000000000000','SK-220','dup','each',1,1,'CAD',0) returning 1$q$);
reset role;

-- ---- Other Shop ----
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"d2000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
select pg_temp.expect_rows('Olive sees no Grand River invoices', $q$select count(*) from public.money_invoices where client_id='d1000000-0000-4000-8000-000000000000'$q$, 0);
select pg_temp.expect_rows('Olive sees only her 3 seeded invoices', $q$select count(*) from public.money_invoices$q$, 3);
select pg_temp.expect_refused('Olive cannot approve a Grand River draft', $q$select public.money_approve((select v::uuid from kv where name='inv3'))$q$);
select pg_temp.expect_refused('Olive cannot draft from a Grand River job', $q$select public.money_draft_from_job((select done3 from k))$q$);
select pg_temp.expect_refused('Olive cannot pay a Grand River invoice', $q$select public.money_record_payment((select v::uuid from kv where name='inv1b'),1,current_date,'cash',null)$q$);
select pg_temp.expect_rows('Olive sees no Grand River parts or moves', $q$select (select count(*) from public.inventory_items) + (select count(*) from public.inventory_moves) + (select count(*) from public.inventory_locations)$q$, 0);
select pg_temp.expect_refused('Olive cannot allocate Grand River parts', $q$select public.inventory_allocate((select os_sched from k),(select sk220 from k),1,(select shop from k))$q$);
select pg_temp.expect_refused('Other Shop: parts add-on off', $q$select public.inventory_use((select os_sched from k),'[]'::jsonb)$q$);
reset role;
select pg_temp.expect_rows('inv3 untouched by Olive', $q$select count(*) from public.money_invoices where id=(select v::uuid from kv where name='inv3') and status='draft'$q$, 1);

-- ---- Anonymous ----
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select pg_temp.expect_none('anonymous sees no invoices', $q$select count(*) from public.money_invoices$q$);
select pg_temp.expect_none('anonymous sees no parts', $q$select count(*) from public.inventory_items$q$);
select pg_temp.expect_refused('anonymous cannot draft', $q$select public.money_draft_from_job((select done2 from k))$q$);
reset role;

select format('%s %s  %s  (%s)', n, case when ok then 'PASS' else 'FAIL' end, check_name, detail) from probe_result order by n;
select format('PROBES: %s passed, %s failed', count(*) filter (where ok), count(*) filter (where not ok)) from probe_result;
rollback;
