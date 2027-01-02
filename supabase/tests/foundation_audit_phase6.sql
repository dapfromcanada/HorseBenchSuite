-- Audit rows of the Phase 6 tables (Phase 6 outside audit, E11; overseer 2027-01-01).
--
-- Each table has a rule that matches who may read the table itself:
--   manuals, stations, mfg_products, mfg_bom_lines, mfg_routing_steps, mfg_orders: the office.
--   badges: the stations permission (a badge code is for people who manage stations).
--   mfg_order_steps: its warnings can name a person's certification gap, so an admin, the
--   certifications permission, or the person named (Derek, 2026-12-24). That table calls the person
--   person_id, not user_id.
-- A device key's hash (key_hash, any table) is never kept or shown, like an account number.
--
-- Uses the seed (Grand River: Dana admin, Priya office, Tom tech; Other Shop: Olive admin) and a
-- scratch table. Everything is rolled back.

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
create function pg_temp.gr() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000000'::uuid $$;
create function pg_temp.dana() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.priya() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000002'::uuid $$;
create function pg_temp.tom() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000005'::uuid $$;
create function pg_temp.olive() returns uuid language sql immutable as $$ select 'd2000000-0000-4000-8000-000000000001'::uuid $$;
create function pg_temp.switch(perm text, is_on boolean) returns void language plpgsql as $$
begin
  perform pg_temp.sign_in(pg_temp.dana());
  perform public.foundation_set_person_permission(pg_temp.priya(), perm, is_on);
  perform pg_temp.sign_out();
end $$;

-- Only the rows this test adds count, whatever the seed wrote.
create temp table mark as select coalesce(max(id), 0) as id from public.audit_log;
create function pg_temp.add_row(tbl text, act text, old_row jsonb, new_row jsonb) returns void language sql as $$
  insert into public.audit_log (client_id, table_name, row_id, action, changes)
  values (pg_temp.gr(), tbl, null, act, jsonb_build_object('old', old_row, 'new', new_row))
$$;
create function pg_temp.reads_new(uid uuid, tbl text) returns bigint language plpgsql as $$
declare n bigint; from_id bigint := (select id from mark);
begin
  perform pg_temp.sign_in(uid);
  select count(*) into n from public.audit_log where table_name = tbl and id > from_id;
  perform pg_temp.sign_out();
  return n;
end $$;

-- ================================================================ 1. each table's rule

create temp table rules (tbl text, rule text);
insert into rules values
  ('manuals', 'office'), ('stations', 'office'), ('mfg_products', 'office'), ('mfg_bom_lines', 'office'),
  ('mfg_routing_steps', 'office'), ('mfg_orders', 'office'),
  ('badges', 'stations'), ('mfg_order_steps', 'certifications');
select is(public.foundation_audit_rule(tbl), rule, tbl || ' has the ' || rule || ' rule') from rules order by tbl;

-- ================================================================ 2. who reads them

select pg_temp.add_row(tbl, 'insert', null, '{"id": "p6"}') from rules where rule = 'office';
select pg_temp.switch(p, false) from unnest(array['stations', 'manufacturing', 'manuals', 'certifications']) p;
select is(pg_temp.reads_new(pg_temp.priya(), tbl), 1::bigint,
          'Priya (office) reads a ' || tbl || ' audit row, every Phase 6 switch off')
from rules where rule = 'office' order by tbl;

-- Badges: the stations permission.
select pg_temp.add_row('badges', 'insert', null, jsonb_build_object('person_id', pg_temp.tom(), 'code', 'P6CODE'));
select is(pg_temp.reads_new(pg_temp.priya(), 'badges'), 0::bigint, 'stations off: Priya reads no badge audit row');
select is(pg_temp.reads_new(pg_temp.dana(), 'badges'), 1::bigint, 'Dana (admin) reads it');
select pg_temp.switch('stations', true);
select is(pg_temp.reads_new(pg_temp.priya(), 'badges'), 1::bigint, 'stations on: Priya reads it');

-- A production order's steps: certifications, or the row is about the caller.
create function pg_temp.step(who uuid) returns jsonb language sql as $$
  select jsonb_build_object('person_id', who, 'warnings', jsonb_build_array(jsonb_build_object('text', 'A named gap.')))
$$;
select pg_temp.add_row('mfg_order_steps', 'update', pg_temp.step(null), pg_temp.step(pg_temp.tom()));
select is(pg_temp.reads_new(pg_temp.priya(), 'mfg_order_steps'), 0::bigint,
          'certifications off: Priya doesn''t read the step that names Tom');
select pg_temp.add_row('mfg_order_steps', 'insert', null, pg_temp.step(null));
select is(pg_temp.reads_new(pg_temp.priya(), 'mfg_order_steps'), 0::bigint, 'nor one that names nobody');
select pg_temp.add_row('mfg_order_steps', 'update', pg_temp.step(pg_temp.tom()), pg_temp.step(pg_temp.priya()));
select pg_temp.add_row('mfg_order_steps', 'update', pg_temp.step(pg_temp.priya()), pg_temp.step(pg_temp.tom()));
select is(pg_temp.reads_new(pg_temp.priya(), 'mfg_order_steps'), 0::bigint, 'nor a change that also names Tom');
select pg_temp.add_row('mfg_order_steps', 'update', pg_temp.step(null), pg_temp.step(pg_temp.priya()));
select is(pg_temp.reads_new(pg_temp.priya(), 'mfg_order_steps'), 1::bigint, 'she reads the step she did herself');
select is(pg_temp.reads_new(pg_temp.dana(), 'mfg_order_steps'), 5::bigint, 'Dana reads them all');
select pg_temp.switch('certifications', true);
select is(pg_temp.reads_new(pg_temp.priya(), 'mfg_order_steps'), 5::bigint, 'certifications on: Priya does too');

select is(pg_temp.reads_new(pg_temp.tom(), tbl), 0::bigint, 'Tom (tech) reads no ' || tbl || ' audit row')
from rules order by tbl;
select is(pg_temp.reads_new(pg_temp.olive(), tbl), 0::bigint,
          'Olive (Other Shop admin) reads none of Grand River''s ' || tbl || ' audit rows')
from rules order by tbl;

-- Another tech (overseer, 2027-01-01): Marcus and Tom's step, Sofia and Tom's badge. Each row is
-- there, and even with the table's own permission on a tech reads no audit rows.
create function pg_temp.marcus() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000003'::uuid $$;
create function pg_temp.sofia() returns uuid language sql immutable as $$ select 'd1000000-0000-4000-8000-000000000004'::uuid $$;
select is((select count(*) from public.audit_log where id > (select id from mark) and table_name = 'mfg_order_steps'
           and changes -> 'new' ->> 'person_id' = pg_temp.tom()::text), 2::bigint, 'there are step audit rows that name Tom');
select is((select count(*) from public.audit_log where id > (select id from mark) and table_name = 'badges'
           and changes -> 'new' ->> 'person_id' = pg_temp.tom()::text), 1::bigint, 'there is an audit row of Tom''s badge');
select is(pg_temp.reads_new(pg_temp.marcus(), 'mfg_order_steps'), 0::bigint, 'Marcus (tech) can''t read Tom''s step audit row');
select is(pg_temp.reads_new(pg_temp.sofia(), 'badges'), 0::bigint, 'Sofia (tech) can''t read Tom''s badge audit row');
select pg_temp.sign_in(pg_temp.dana());
select public.foundation_set_person_permission(pg_temp.marcus(), 'certifications', true);
select public.foundation_set_person_permission(pg_temp.sofia(), 'stations', true);
select pg_temp.sign_out();
select is(pg_temp.reads_new(pg_temp.marcus(), 'mfg_order_steps'), 0::bigint, 'nor with the certifications permission on');
select is(pg_temp.reads_new(pg_temp.sofia(), 'badges'), 0::bigint, 'nor with the stations permission on');
-- ================================================================ 3. a key's hash: never

create table public.audit_phase6_probe (
  id             uuid primary key,
  client_id      uuid not null references public.clients (id),
  key_hash       text,
  account_number text,
  label          text
);
create trigger foundation_audit after insert or update or delete on public.audit_phase6_probe
  for each row execute function public.foundation_audit();
insert into public.audit_phase6_probe values
  ('76000000-0000-4000-8000-000000000001', pg_temp.gr(), 'HASH-SECRET-1', 'ACCT-SECRET-1', 'a');
update public.audit_phase6_probe set key_hash = 'HASH-SECRET-2';
update public.audit_phase6_probe set label = 'b';
update public.audit_phase6_probe set key_hash = null;
update public.audit_phase6_probe set key_hash = 'HASH-SECRET-3';
delete from public.audit_phase6_probe;
select results_eq(
  $$select action, changes -> 'old' ->> 'key_hash', changes -> 'new' ->> 'key_hash'
    from public.audit_log where table_name = 'audit_phase6_probe' order by id$$,
  $$values ('insert', null, '(hidden)'), ('update', '(hidden)', '(hidden, changed)'),
           ('update', '(hidden)', '(hidden)'), ('update', '(hidden)', null),
           ('update', null, '(hidden)'), ('delete', '(hidden)', null)$$,
  'the log says a key hash was set, changed or cleared, never what it is');
select is((select count(*) from public.audit_log where changes::text ~ '(HASH|ACCT)-SECRET'), 0::bigint,
          'no audit row holds the hash, nor the account number beside it');
select is((select count(*) from public.audit_log where table_name = 'audit_phase6_probe'
           and coalesce(changes -> 'new', 'null') <> 'null'
           and (changes -> 'new' ->> 'account_number' is distinct from '(hidden)'
                or changes -> 'new' ->> 'label' is null)),
          0::bigint, 'the account number is still hidden, and the other columns are kept');
select is(pg_temp.reads_new(pg_temp.dana(), 'audit_phase6_probe'), 6::bigint,
          'Dana reads the six rows, with the hash hidden');

-- A row that holds a hash some other way: no app user reads it, admins included.
insert into public.audit_log (client_id, table_name, row_id, action, changes)
values (pg_temp.gr(), 'stations', 'p6-hash', 'insert', '{"old": null, "new": {"key_hash": "HASH-OLD"}}'),
       (pg_temp.gr(), 'stations', 'p6-hash', 'delete', '{"old": {"key_hash": "HASH-OLD"}, "new": null}');
select pg_temp.sign_in(pg_temp.dana());
select is((select count(*) from public.audit_log where row_id = 'p6-hash'), 0::bigint,
          'an audit row that holds a hash is read by no one, Dana included');
select pg_temp.sign_out();

select * from finish();
rollback;