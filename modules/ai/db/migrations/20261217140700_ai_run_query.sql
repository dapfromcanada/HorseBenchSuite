-- ai slice (n): running the one checked query AS THE PERSON (modules/ai/SPEC.md, "As the person",
-- "Read-only", "Time and size").
--
-- The service checks the model's query with its guard, then:
--   1. ai_hold_query(user_id, sql), our side only: keeps the checked query for that person, for
--      one minute, and returns a ticket. The SQL itself never comes from the browser.
--   2. ai_run_query(ticket), called with the PERSON'S OWN TOKEN as a GET (the API runs a GET in a
--      READ ONLY transaction): security invoker, so the person's row rules apply to every view;
--      5 seconds at most; at most 201 rows come back (the service refuses 201 as "too big").
-- Only a ticket held for the caller works: an app user can't run SQL of their own through it.
-- Tickets live in schema ai_private, which no API exposes and no app role can read.

create schema ai_private;
revoke all on schema ai_private from public, anon, authenticated, service_role;
grant usage on schema ai_private to authenticated;

create table ai_private.query_tickets (
  id         uuid primary key default gen_random_uuid(),
  -- No foreign key to users on purpose: foundation_rows_pointing_at_user counts every row that
  -- points at a person, as our side, and our side can't read ai_private. A ticket lives a minute.
  user_id    uuid not null,
  sql        text not null check (length(sql) between 1 and 4000),
  created_at timestamptz not null default now()
);
alter table ai_private.query_tickets enable row level security;
revoke all on table ai_private.query_tickets from public, anon, authenticated, service_role;
create index query_tickets_created_idx on ai_private.query_tickets (created_at);

-- Our side only (execute granted to service_role alone): hold one checked query for one person.
create function public.ai_hold_query(user_id uuid, sql text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  t uuid;
begin
  if coalesce(btrim(ai_hold_query.sql), '') = '' then
    raise exception 'ai_hold_query: no query.' using errcode = '22023';
  end if;
  delete from ai_private.query_tickets q where q.created_at < now() - interval '1 hour';
  insert into ai_private.query_tickets (user_id, sql)
  values (ai_hold_query.user_id, ai_hold_query.sql)
  returning id into t;
  return t;
end
$$;
revoke execute on function public.ai_hold_query(uuid, text) from public, anon, authenticated;
grant execute on function public.ai_hold_query(uuid, text) to service_role;

-- The caller's own ticket, under a minute old; null otherwise.
create function ai_private.ticket_sql(ticket uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select q.sql from ai_private.query_tickets q
  where q.id = ticket and q.user_id = auth.uid() and q.created_at > now() - interval '1 minute'
$$;
revoke execute on function ai_private.ticket_sql(uuid) from public, anon, service_role;
grant execute on function ai_private.ticket_sql(uuid) to authenticated;

-- As the person: run their held query, read-only, 5 seconds, at most 201 rows, as JSON.
create function public.ai_run_query(ticket uuid)
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, pg_temp
set statement_timeout = '5s'
as $$
declare
  q    text;
  rows jsonb;
begin
  if current_setting('transaction_read_only') <> 'on' then
    raise exception 'ai_run_query runs read-only only.' using errcode = '25006';
  end if;
  q := ai_private.ticket_sql(ai_run_query.ticket);
  if q is null then
    raise exception 'ai_run_query: no such query for this person.' using errcode = '42501';
  end if;
  execute format(
    'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from (select * from (%s) s limit 201) r', q)
    into rows;
  return rows;
end
$$;
revoke execute on function public.ai_run_query(uuid) from public, anon, service_role;
grant execute on function public.ai_run_query(uuid) to authenticated;

insert into public.module_versions (module, version) values ('ai', '0.2.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();
