-- The ai tables hold rows for both fake shops (outside audit T11).
--
-- isolation.sql's "has rows for each shop" check excuses a shop whose module is off. AI is off for
-- Other Shop, so its seed rows in the ai tables could vanish and nothing would notice, and the wall
-- checks for those tables would then have nothing of Other Shop's to protect. The ai SPEC keeps rows
-- for both shops on purpose (one ai_settings row per shop; agent_log and ai_suggestions rows saved
-- for each). This sweep finds every client table of the ai module itself (ai_... plus agent_log) and
-- needs rows for Grand River and for Other Shop in each. Read as postgres. Nothing is changed.

begin;
create extension if not exists pgtap with schema extensions;
select no_plan();

create temp table ai_tables as
  select c.relname::text as t
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  join pg_attribute a on a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped
  where n.nspname = 'public' and c.relkind in ('r', 'p')
    and (c.relname like 'ai\_%' or c.relname = 'agent_log');

select cmp_ok((select count(*) from ai_tables), '>=', 3::bigint,
              'the sweep finds the ai client tables (at least ai_settings, agent_log, ai_suggestions)');

create function pg_temp.rows_for(t text, client uuid) returns bigint language plpgsql as $$
declare n bigint;
begin
  execute format('select count(*) from public.%I where client_id = $1', t) into n using client;
  return n;
end $$;

select cmp_ok(pg_temp.rows_for(a.t, s.client), '>', 0::bigint,
              format('%s has rows for %s (AI off there too: the wall needs its rows to check)', a.t, s.shop))
from ai_tables a
cross join (values ('d1000000-0000-4000-8000-000000000000'::uuid, 'Grand River'),
                   ('d2000000-0000-4000-8000-000000000000'::uuid, 'Other Shop')) s(client, shop)
order by a.t, s.shop;

select * from finish();
rollback;
