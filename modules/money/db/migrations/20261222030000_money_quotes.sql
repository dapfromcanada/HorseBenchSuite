-- money: quotes and change orders (Phase 5 slice 5.5, approved by Derek 2026-12-21; SPEC "Slice
-- 5.5: quotes and change orders"; oversight/SPEC_DRAFT_5_5_quotes.md). Tests: db/tests/quotes.sql.
--
-- 1. money_settings: quotes_required (default on), next_quote_number (default 1001)
-- 2. Tables (client data, audited, row rules): money_quotes, money_change_orders,
--    money_planned_work_orders, money_quote_lines, money_quote_documents (+ bucket quote-documents)
-- 3. Who: reading and writing need foundation_caller_can('quotes'); without it no row is seen,
--    prices included. A tech has it off by default.
-- 4. Row rules: drafts are written directly by app users (an AI agent may draft too); once approved,
--    accepted or declined nothing changes. Totals are worked out, never typed.
-- 5. Functions: approve (approve_quotes, a person), record the answer (quotes, a person), make job
--    (accepted, once; jobs makes it), copy to a new draft.
-- 6. Views: money_quote_v1, money_change_order_v1, money_job_agreed_v1; money_quotes_required().
-- 7. Version 0.5.0.
--
-- Invoices don't change. Every existing job keeps a blank quote.

-- ---------------------------------------------------------------------------------------------
-- 1. Settings
-- ---------------------------------------------------------------------------------------------

alter table public.money_settings add column quotes_required boolean not null default true;
alter table public.money_settings add column next_quote_number integer not null default 1001;
alter table public.money_settings add constraint money_settings_next_quote_number check (next_quote_number > 0);

-- "Quotes required" is changed by an admin only; the next quote number as the other settings.
-- Before money_rules ("money_quote_" sorts after "money_next_"; both before "money_rules").
create function public.money_quote_settings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user not in ('anon', 'authenticated') then
    return new;                                   -- our side (the seed) isn't checked
  end if;
  if (tg_op = 'INSERT' and new.quotes_required is distinct from true)
     or (tg_op = 'UPDATE' and new.quotes_required is distinct from old.quotes_required) then
    if not public.foundation_caller_is_admin() then
      raise exception 'Only an admin can change this.' using errcode = '42501';
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.money_quote_settings_rules() from public, anon, authenticated, service_role;

create trigger money_quote_settings before insert or update on public.money_settings
  for each row execute function public.money_quote_settings_rules();

-- Is "Quotes required" on for the signed-in person's business? For everyone in the business (the
-- Jobs page asks it for "New quote"); false with nobody signed in. No settings row: on (default).
create function public.money_quotes_required()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select s.quotes_required from public.money_settings s
                   where s.client_id = public.foundation_current_client_id()), true)
         and public.foundation_current_client_id() is not null
$$;
revoke execute on function public.money_quotes_required() from public, anon;
grant execute on function public.money_quotes_required() to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. Tables
-- ---------------------------------------------------------------------------------------------

create table public.money_quotes (
  id                uuid primary key default gen_random_uuid(),
  client_id         uuid not null references public.clients (id),
  number            integer not null,
  customer_id       uuid references public.customers (id),
  site_id           uuid references public.customer_sites (id),
  equipment_id      uuid references public.customer_equipment (id),
  job_type_id       uuid references public.job_types (id),
  title             text not null default '',
  style             text not null default 'one_line',
  hourly_rate_cents integer,
  estimate_cents    integer,
  good_until        date,
  notes             text,
  status            text not null default 'draft',
  total_cents       integer not null default 0,
  currency          text,
  approved_by       uuid references public.users (id),
  approved_at       timestamptz,
  answer_by_name    text,
  answered_on       date,
  answer_how        text,
  recorded_by       uuid references public.users (id),
  recorded_at       timestamptz,
  job_id            uuid references public.jobs (id),
  copied_from       uuid references public.money_quotes (id),
  created_by        uuid references public.users (id),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint money_quotes_number_key unique (client_id, number),
  constraint money_quotes_number_positive check (number > 0),
  constraint money_quotes_style check (style in ('one_line', 'time_and_materials', 'full')),
  constraint money_quotes_status check (status in ('draft', 'approved', 'accepted', 'declined')),
  constraint money_quotes_rate check (hourly_rate_cents is null or hourly_rate_cents >= 0),
  constraint money_quotes_estimate check (estimate_cents is null or estimate_cents >= 0),
  constraint money_quotes_how check (answer_how is null or answer_how in ('signed', 'email', 'phone', 'in_person')),
  constraint money_quotes_job_once unique (job_id)
);
create index money_quotes_client_idx on public.money_quotes (client_id);
create index money_quotes_customer_idx on public.money_quotes (customer_id);

create table public.money_change_orders (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null references public.clients (id),
  job_id         uuid not null references public.jobs (id),
  number         integer not null,
  title          text not null default '',
  reason         text,
  good_until     date,
  status         text not null default 'draft',
  total_cents    integer not null default 0,
  currency       text,
  approved_by    uuid references public.users (id),
  approved_at    timestamptz,
  answer_by_name text,
  answered_on    date,
  answer_how     text,
  recorded_by    uuid references public.users (id),
  recorded_at    timestamptz,
  created_by     uuid references public.users (id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint money_change_orders_number_key unique (job_id, number),
  constraint money_change_orders_number_positive check (number > 0),
  constraint money_change_orders_status check (status in ('draft', 'approved', 'accepted', 'declined')),
  constraint money_change_orders_how check (answer_how is null or answer_how in ('signed', 'email', 'phone', 'in_person'))
);
create index money_change_orders_client_idx on public.money_change_orders (client_id);
create index money_change_orders_job_idx on public.money_change_orders (job_id);

create table public.money_planned_work_orders (
  id              uuid primary key default gen_random_uuid(),
  client_id       uuid not null references public.clients (id),
  quote_id        uuid references public.money_quotes (id) on delete cascade,
  change_order_id uuid references public.money_change_orders (id) on delete cascade,
  title           text not null,
  kind            text not null default 'ours',
  vendor_id       uuid references public.vendors (id),
  position        integer not null default 1,
  work_order_id   uuid references public.work_orders (id),
  created_at      timestamptz not null default now(),
  constraint money_planned_work_orders_one_parent check ((quote_id is null) <> (change_order_id is null)),
  constraint money_planned_work_orders_kind check (kind in ('ours', 'outside', 'client'))
);
create index money_planned_work_orders_client_idx on public.money_planned_work_orders (client_id);
create index money_planned_work_orders_quote_idx on public.money_planned_work_orders (quote_id);
create index money_planned_work_orders_co_idx on public.money_planned_work_orders (change_order_id);

create table public.money_quote_lines (
  id                    uuid primary key default gen_random_uuid(),
  client_id             uuid not null references public.clients (id),
  quote_id              uuid references public.money_quotes (id) on delete cascade,
  change_order_id       uuid references public.money_change_orders (id) on delete cascade,
  kind                  text not null default 'other',
  description           text not null default '',
  qty                   numeric not null default 1,
  unit_price_cents      integer not null default 0,
  amount_cents          integer not null default 0,
  vendor_id             uuid references public.vendors (id),
  planned_work_order_id uuid references public.money_planned_work_orders (id) on delete set null,
  position              integer not null default 1,
  created_at            timestamptz not null default now(),
  constraint money_quote_lines_one_parent check ((quote_id is null) <> (change_order_id is null)),
  constraint money_quote_lines_kind check (kind in ('labour', 'material', 'outside', 'permit', 'other'))
);
create index money_quote_lines_client_idx on public.money_quote_lines (client_id);
create index money_quote_lines_quote_idx on public.money_quote_lines (quote_id);
create index money_quote_lines_co_idx on public.money_quote_lines (change_order_id);

-- One private bucket. Path: <client_id>/<quote or change order id>/<document id>.<pdf|jpg|png>.
-- PDF, JPEG or PNG, up to 20 MB, as 5.4's documents.
insert into storage.buckets (id, name, public, allowed_mime_types, file_size_limit)
values ('quote-documents', 'quote-documents', false, array['application/pdf', 'image/jpeg', 'image/png'], 20971520)
on conflict (id) do update set allowed_mime_types = excluded.allowed_mime_types,
                               file_size_limit = excluded.file_size_limit;

create table public.money_quote_documents (
  id              uuid primary key default gen_random_uuid(),
  client_id       uuid not null references public.clients (id),
  quote_id        uuid references public.money_quotes (id) on delete cascade,
  change_order_id uuid references public.money_change_orders (id) on delete cascade,
  file_name       text not null,
  storage_path    text not null,
  uploaded_by     uuid references public.users (id),
  uploaded_at     timestamptz not null default now(),
  constraint money_quote_documents_one_parent check ((quote_id is null) <> (change_order_id is null)),
  constraint money_quote_documents_path_key unique (storage_path)
);
create index money_quote_documents_client_idx on public.money_quote_documents (client_id);

select public.foundation_protect_table('public.money_quotes');
select public.foundation_protect_table('public.money_change_orders');
select public.foundation_protect_table('public.money_planned_work_orders');
select public.foundation_protect_table('public.money_quote_lines');
select public.foundation_protect_table('public.money_quote_documents');

-- ---------------------------------------------------------------------------------------------
-- 3. Who
-- ---------------------------------------------------------------------------------------------

create function public.money_require_quotes()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_caller_can('quotes') then
    raise exception 'You can''t work on quotes. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
end
$$;
revoke execute on function public.money_require_quotes() from public;
grant execute on function public.money_require_quotes() to anon, authenticated, service_role;

do $$
declare
  t text;
begin
  foreach t in array array['money_quotes', 'money_change_orders', 'money_planned_work_orders',
                           'money_quote_lines', 'money_quote_documents'] loop
    execute format('create policy money_quotes_only on public.%I as restrictive for all to anon, authenticated '
                   'using ((select public.foundation_caller_can(''quotes''))) '
                   'with check ((select public.foundation_caller_can(''quotes'')))', t);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 4. Row rules
-- ---------------------------------------------------------------------------------------------

-- "Q-2031" / "CO-1".
create function public.money_quote_label(number integer)
returns text language sql immutable set search_path = '' as $$ select 'Q-' || number $$;
create function public.money_change_order_label(number integer)
returns text language sql immutable set search_path = '' as $$ select 'CO-' || number $$;
grant execute on function public.money_quote_label(integer) to authenticated, service_role;
grant execute on function public.money_change_order_label(integer) to authenticated, service_role;

-- The words for a quote or change order that can no longer change.
create function public.money_locked_words(is_change_order boolean)
returns text language sql immutable set search_path = '' as $$
  select case when is_change_order then 'This change order was approved. Make a new one instead.'
              else 'This quote was approved. Make a new version instead.' end
$$;
revoke execute on function public.money_locked_words(boolean) from public, anon;
grant execute on function public.money_locked_words(boolean) to authenticated, service_role;

-- The next quote number for the caller's business (or the given business, our side), and move the
-- setting past it. Never one already given. Runs as its owner: a person with `quotes` may not
-- change money settings. A signed-in person only for their own business, with `quotes`.
create function public.money_take_quote_number(client uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n   integer;
  top integer;
begin
  if auth.uid() is not null
     and (client is distinct from public.foundation_current_client_id() or not public.foundation_caller_can('quotes')) then
    raise exception 'You can''t work on quotes. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  insert into public.money_settings (client_id) values (client) on conflict (client_id) do nothing;
  select s.next_quote_number into n from public.money_settings s where s.client_id = client for update;
  select max(q.number) into top from public.money_quotes q where q.client_id = client;
  n := greatest(coalesce(n, 1001), coalesce(top, 0) + 1);
  update public.money_settings s set next_quote_number = n + 1 where s.client_id = client;
  return n;
end
$$;
revoke execute on function public.money_take_quote_number(uuid) from public, anon;
grant execute on function public.money_take_quote_number(uuid) to authenticated, service_role;

-- The job a change order is on: this business's, with its number and status. Runs as its owner (the
-- caller may have `quotes` without reading the job); only the caller's own business, or any for
-- our side.
create function public.money_job_for_change_order(job_id uuid, client uuid)
returns table (number integer, status text)
language sql
stable
security definer
set search_path = ''
as $$
  select j.number, j.status from public.jobs j
  where j.id = money_job_for_change_order.job_id and j.client_id = money_job_for_change_order.client
    and (auth.uid() is null or money_job_for_change_order.client = public.foundation_current_client_id())
$$;
revoke execute on function public.money_job_for_change_order(uuid, uuid) from public, anon;
grant execute on function public.money_job_for_change_order(uuid, uuid) to authenticated, service_role;

-- A sum of lines, in cents. Runs as the caller (their own rows).
create function public.money_quote_lines_total(quote_id uuid, change_order_id uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select coalesce(sum(l.amount_cents), 0)::integer from public.money_quote_lines l
  where (money_quote_lines_total.quote_id is not null and l.quote_id = money_quote_lines_total.quote_id)
     or (money_quote_lines_total.change_order_id is not null and l.change_order_id = money_quote_lines_total.change_order_id)
$$;
revoke execute on function public.money_quote_lines_total(uuid, uuid) from public, anon;
grant execute on function public.money_quote_lines_total(uuid, uuid) to authenticated, service_role;

-- money_quotes.
--   App users (people and agents) with `quotes`: add a draft, change or delete a draft. The number,
--   status, approval, answer, job and copy fields are kept as they were (only the functions set
--   them). Customer and site, when given, through customers' check (as the caller: another
--   business's row is never seen); machine with them; job type from this business.
--   Everyone: the total is the sum of its lines; an approved, accepted or declined quote changes
--   only through the functions (our side).
create function public.money_quotes_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app boolean := current_user in ('anon', 'authenticated');
begin
  if app then
    perform public.money_require_quotes();
    if tg_op = 'DELETE' then
      if old.status <> 'draft' then
        raise exception '%', public.money_locked_words(false) using errcode = '23514';
      end if;
      return old;
    end if;
    if tg_op = 'UPDATE' then
      if old.status <> 'draft' then
        raise exception '%', public.money_locked_words(false) using errcode = '23514';
      end if;
      new.number := old.number;
      new.status := old.status;
      new.approved_by := old.approved_by;  new.approved_at := old.approved_at;
      new.answer_by_name := old.answer_by_name;  new.answered_on := old.answered_on;
      new.answer_how := old.answer_how;
      new.recorded_by := old.recorded_by;  new.recorded_at := old.recorded_at;
      new.job_id := old.job_id;  new.copied_from := old.copied_from;
      new.created_by := old.created_by;  new.created_at := old.created_at;
    else
      new.status := 'draft';
      new.approved_by := null;  new.approved_at := null;
      new.answer_by_name := null;  new.answered_on := null;  new.answer_how := null;
      new.recorded_by := null;  new.recorded_at := null;
      new.job_id := null;  new.copied_from := null;
      new.created_by := auth.uid();
      new.created_at := now();
    end if;
    if new.customer_id is not null or new.site_id is not null or new.equipment_id is not null then
      perform public.customers_check_place(new.customer_id, new.site_id, new.equipment_id);
    end if;
    if new.job_type_id is not null
       and not exists (select 1 from public.jobs_job_type_v1 t where t.id = new.job_type_id) then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  if tg_op = 'INSERT' then
    new.number := public.money_take_quote_number(new.client_id);
  end if;
  if new.currency is null then
    select c.currency into new.currency from public.clients c where c.id = new.client_id;
  end if;
  new.title := btrim(coalesce(new.title, ''));
  new.notes := nullif(btrim(coalesce(new.notes, '')), '');
  if new.style <> 'time_and_materials' then
    new.hourly_rate_cents := null;
  end if;
  new.total_cents := case when tg_op = 'INSERT' then 0 else public.money_quote_lines_total(new.id, null) end;
  new.updated_at := now();
  return new;
end
$$;
revoke execute on function public.money_quotes_rules() from public, anon, authenticated, service_role;

-- money_change_orders: as quotes, on a job of this business that isn't done or cancelled. Its
-- number is the job's next (CO-1 up). The job never changes.
create function public.money_change_orders_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app boolean := current_user in ('anon', 'authenticated');
  j   record;
begin
  if app then
    perform public.money_require_quotes();
    if tg_op = 'DELETE' then
      if old.status <> 'draft' then
        raise exception '%', public.money_locked_words(true) using errcode = '23514';
      end if;
      return old;
    end if;
    if tg_op = 'UPDATE' then
      if old.status <> 'draft' then
        raise exception '%', public.money_locked_words(true) using errcode = '23514';
      end if;
      new.job_id := old.job_id;  new.number := old.number;  new.status := old.status;
      new.approved_by := old.approved_by;  new.approved_at := old.approved_at;
      new.answer_by_name := old.answer_by_name;  new.answered_on := old.answered_on;
      new.answer_how := old.answer_how;
      new.recorded_by := old.recorded_by;  new.recorded_at := old.recorded_at;
      new.created_by := old.created_by;  new.created_at := old.created_at;
    else
      new.status := 'draft';
      new.approved_by := null;  new.approved_at := null;
      new.answer_by_name := null;  new.answered_on := null;  new.answer_how := null;
      new.recorded_by := null;  new.recorded_at := null;
      new.created_by := auth.uid();
      new.created_at := now();
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  if tg_op = 'INSERT' then
    select * into j from public.money_job_for_change_order(new.job_id, new.client_id);
    if not found then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
    if j.status = 'done' then
      raise exception 'Job % is done. A change order can''t be added.', j.number using errcode = '23514';
    end if;
    if j.status = 'cancelled' then
      raise exception 'Job % is cancelled. A change order can''t be added.', j.number using errcode = '23514';
    end if;
    select coalesce(max(c.number), 0) + 1 into new.number
    from public.money_change_orders c where c.job_id = new.job_id;
  end if;
  if new.currency is null then
    select c.currency into new.currency from public.clients c where c.id = new.client_id;
  end if;
  new.title := btrim(coalesce(new.title, ''));
  new.reason := nullif(btrim(coalesce(new.reason, '')), '');
  new.total_cents := case when tg_op = 'INSERT' then 0 else public.money_quote_lines_total(null, new.id) end;
  new.updated_at := now();
  return new;
end
$$;
revoke execute on function public.money_change_orders_rules() from public, anon, authenticated, service_role;

-- The parent of a line, expected work order or document: this business's, and (app users) still a
-- draft. Returns nothing; refuses with the owner's words.
create function public.money_check_quote_parent(client uuid, quote_id uuid, change_order_id uuid, app boolean)
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  st text;
  c  uuid;
begin
  if quote_id is not null then
    select q.status, q.client_id into st, c from public.money_quotes q where q.id = money_check_quote_parent.quote_id;
  else
    select o.status, o.client_id into st, c from public.money_change_orders o where o.id = money_check_quote_parent.change_order_id;
  end if;
  if c is null or c <> client then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if app and st <> 'draft' then
    raise exception '%', public.money_locked_words(change_order_id is not null) using errcode = '23514';
  end if;
end
$$;
revoke execute on function public.money_check_quote_parent(uuid, uuid, uuid, boolean) from public, anon;
grant execute on function public.money_check_quote_parent(uuid, uuid, uuid, boolean) to authenticated, service_role;

-- money_planned_work_orders: on a draft (app users); a title; ours, outside or client; vendor from
-- this business (customers' check). The parent never changes.
create function public.money_planned_work_orders_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app boolean := current_user in ('anon', 'authenticated');
begin
  if app then
    perform public.money_require_quotes();
  end if;
  if tg_op = 'DELETE' then
    if app then
      perform public.money_check_quote_parent(old.client_id, old.quote_id, old.change_order_id, true);
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE' then
    new.quote_id := old.quote_id;  new.change_order_id := old.change_order_id;
    if app then
      new.work_order_id := old.work_order_id;
    end if;
  elsif app then
    new.work_order_id := null;
  end if;
  perform public.money_check_quote_parent(new.client_id, new.quote_id, new.change_order_id, app);
  new.title := btrim(coalesce(new.title, ''));
  if new.title = '' then
    raise exception 'Give the work order a title.' using errcode = '23514';
  end if;
  perform public.customers_check_vendor(new.client_id, new.vendor_id);
  return new;
end
$$;
revoke execute on function public.money_planned_work_orders_rules() from public, anon, authenticated, service_role;

-- money_quote_lines: on a draft (app users); said what it's for; more than 0; price not below 0;
-- the amount is qty x price, rounded half up; vendor from this business; its expected work order
-- on the same quote or change order. The parent never changes.
create function public.money_quote_lines_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app boolean := current_user in ('anon', 'authenticated');
begin
  if app then
    perform public.money_require_quotes();
  end if;
  if tg_op = 'DELETE' then
    if app then
      perform public.money_check_quote_parent(old.client_id, old.quote_id, old.change_order_id, true);
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE' then
    new.quote_id := old.quote_id;  new.change_order_id := old.change_order_id;
  end if;
  perform public.money_check_quote_parent(new.client_id, new.quote_id, new.change_order_id, app);
  new.description := btrim(coalesce(new.description, ''));
  if new.description = '' then
    raise exception 'Say what this line is for.' using errcode = '23514';
  end if;
  if new.qty is null or new.qty <= 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  if new.unit_price_cents is null or new.unit_price_cents < 0 then
    raise exception 'A price can''t be below 0.' using errcode = '23514';
  end if;
  perform public.customers_check_vendor(new.client_id, new.vendor_id);
  if new.planned_work_order_id is not null and not exists (
       select 1 from public.money_planned_work_orders p
       where p.id = new.planned_work_order_id
         and p.quote_id is not distinct from new.quote_id
         and p.change_order_id is not distinct from new.change_order_id) then
    raise exception 'That work order isn''t on this quote.' using errcode = '23514';
  end if;
  new.amount_cents := public.money_line_amount(new.qty, new.unit_price_cents);   -- as invoices: half up
  return new;
end
$$;
revoke execute on function public.money_quote_lines_rules() from public, anon, authenticated, service_role;

-- After a line changes: the parent's total follows (as our side: the parent's own rule works it out).
create function public.money_quote_lines_totals()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.money_quotes q set updated_at = now()
  where q.id = coalesce(new.quote_id, old.quote_id) and q.status = 'draft';
  update public.money_change_orders c set updated_at = now()
  where c.id = coalesce(new.change_order_id, old.change_order_id) and c.status = 'draft';
  return null;
end
$$;
revoke execute on function public.money_quote_lines_totals() from public, anon, authenticated, service_role;

-- Is the file in storage, in the signed-in person's business's folder?
create function public.money_quote_file_exists(path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from storage.objects o where o.bucket_id = 'quote-documents' and o.name = money_quote_file_exists.path)
         and split_part(money_quote_file_exists.path, '/', 1) = public.foundation_current_client_id()::text
$$;
revoke execute on function public.money_quote_file_exists(text) from public, anon;
grant execute on function public.money_quote_file_exists(text) to authenticated, service_role;

-- money_quote_documents: `quotes`; any status (the signed quote comes after the answer); a PDF, JPG
-- or PNG name; the file already in this business's folder for this quote or change order (app).
-- The parent and file never change; the name may.
create function public.money_quote_documents_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app    boolean := current_user in ('anon', 'authenticated');
  parent uuid;
begin
  if app then
    perform public.money_require_quotes();
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  perform public.money_check_quote_parent(new.client_id, new.quote_id, new.change_order_id, false);
  new.file_name := btrim(coalesce(new.file_name, ''));
  if new.file_name !~* '\.(pdf|jpe?g|png)$' then
    raise exception 'Only PDF, JPG or PNG files can be added, up to 20 MB.' using errcode = '23514';
  end if;
  if tg_op = 'UPDATE' then
    if new.quote_id is distinct from old.quote_id or new.change_order_id is distinct from old.change_order_id
       or new.storage_path is distinct from old.storage_path then
      raise exception 'Remove it and add the right one instead.' using errcode = '42501';
    end if;
    new.uploaded_by := old.uploaded_by;
    new.uploaded_at := old.uploaded_at;
  else
    parent := coalesce(new.quote_id, new.change_order_id);
    if new.storage_path is null
       or new.storage_path !~* ('^' || new.client_id::text || '/' || parent::text || '/[0-9a-f-]{36}\.(pdf|jpe?g|png)$') then
      raise exception 'That document''s file is in another quote''s folder.' using errcode = '42501';
    end if;
    if app then
      if not public.money_quote_file_exists(new.storage_path) then
        raise exception 'The file didn''t upload. Try again.' using errcode = 'P0002';
      end if;
      new.uploaded_by := auth.uid();
      new.uploaded_at := now();
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.money_quote_documents_rules() from public, anon, authenticated, service_role;

create trigger money_rules before insert or update or delete on public.money_quotes
  for each row execute function public.money_quotes_rules();
create trigger money_rules before insert or update or delete on public.money_change_orders
  for each row execute function public.money_change_orders_rules();
create trigger money_rules before insert or update or delete on public.money_planned_work_orders
  for each row execute function public.money_planned_work_orders_rules();
create trigger money_rules before insert or update or delete on public.money_quote_lines
  for each row execute function public.money_quote_lines_rules();
create trigger money_totals after insert or update or delete on public.money_quote_lines
  for each row execute function public.money_quote_lines_totals();
create trigger money_rules before insert or update or delete on public.money_quote_documents
  for each row execute function public.money_quote_documents_rules();

do $$
declare
  t text;
begin
  foreach t in array array['money_quotes', 'money_change_orders', 'money_planned_work_orders',
                           'money_quote_lines', 'money_quote_documents'] loop
    execute format('create trigger foundation_audit after insert or update or delete on public.%I '
                   'for each row execute function public.foundation_audit()', t);
  end loop;
end
$$;

-- The bucket's rules: own business's folder, with `quotes`. No one in the app changes or deletes a
-- file (no rule).
create policy money_quote_documents_read on storage.objects for select to authenticated
  using (bucket_id = 'quote-documents'
         and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text
         and (select public.foundation_caller_can('quotes')));
create policy money_quote_documents_add on storage.objects for insert to authenticated
  with check (bucket_id = 'quote-documents'
              and (storage.foldername(name))[1] = (select public.foundation_current_client_id())::text
              and (select public.foundation_caller_can('quotes')));

-- ---------------------------------------------------------------------------------------------
-- 5. Functions (security definer: they check the caller, then write as our side)
-- ---------------------------------------------------------------------------------------------

-- The caller's business, for a person (never an agent or our side's scripts) with the permission.
create function public.money_quote_client(permission text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or not public.foundation_caller_can(permission) then
    if permission = 'approve_quotes' then
      raise exception 'You can''t approve quotes. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'You can''t work on quotes. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  perform public.money_require_person();
  return me;
end
$$;
revoke execute on function public.money_quote_client(text) from public, anon, authenticated, service_role;

-- Can it be priced? One line or full: at least one line and a total above $0. Time and materials:
-- an hourly rate.
create function public.money_quote_priced(style text, total_cents integer, hourly_rate_cents integer, has_lines boolean)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case when style = 'time_and_materials' then coalesce(hourly_rate_cents, 0) > 0
              else has_lines and total_cents > 0 end
$$;

-- Approve to send: `approve_quotes`, a person, a draft with a customer and site and a price.
create function public.money_approve_quote(quote_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.money_quote_client('approve_quotes');
  q  public.money_quotes;
begin
  select * into q from public.money_quotes x where x.id = money_approve_quote.quote_id and x.client_id = me for update;
  if not found then
    raise exception 'That quote isn''t in this business.' using errcode = '42501';
  end if;
  if q.status <> 'draft' then
    raise exception '%', public.money_locked_words(false) using errcode = '23514';
  end if;
  if q.customer_id is null then
    raise exception 'Choose a customer.' using errcode = '23502';
  end if;
  if q.site_id is null then
    raise exception 'Choose a site.' using errcode = '23502';
  end if;
  if not public.money_quote_priced(q.style, q.total_cents, q.hourly_rate_cents,
                                   exists (select 1 from public.money_quote_lines l where l.quote_id = q.id)) then
    raise exception 'This quote has nothing to price.' using errcode = '23514';
  end if;
  update public.money_quotes x set status = 'approved', approved_by = auth.uid(), approved_at = now()
  where x.id = q.id;
end
$$;

-- Approve a change order: as a quote (a change order is priced by its lines).
create function public.money_approve_change_order(change_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.money_quote_client('approve_quotes');
  o  public.money_change_orders;
begin
  select * into o from public.money_change_orders x
  where x.id = money_approve_change_order.change_order_id and x.client_id = me for update;
  if not found then
    raise exception 'That change order isn''t in this business.' using errcode = '42501';
  end if;
  if o.status <> 'draft' then
    raise exception '%', public.money_locked_words(true) using errcode = '23514';
  end if;
  if not public.money_quote_priced('full', o.total_cents, null,
                                   exists (select 1 from public.money_quote_lines l where l.change_order_id = o.id)) then
    raise exception 'This change order has nothing to price.' using errcode = '23514';
  end if;
  update public.money_change_orders x set status = 'approved', approved_by = auth.uid(), approved_at = now()
  where x.id = o.id;
end
$$;

-- The answer's details: who, when (not after the shop's today), how.
create function public.money_check_answer(client uuid, by_name text, answered_on date, how text)
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if nullif(btrim(coalesce(by_name, '')), '') is null then
    raise exception 'Say who gave the answer.' using errcode = '23514';
  end if;
  if answered_on is null then
    raise exception 'Enter the date of the answer.' using errcode = '23514';
  end if;
  if answered_on > public.foundation_client_today(client) then
    raise exception 'The answer date can''t be in the future.' using errcode = '23514';
  end if;
  if how is null or how not in ('signed', 'email', 'phone', 'in_person') then
    raise exception 'Pick how they answered.' using errcode = '23514';
  end if;
end
$$;
revoke execute on function public.money_check_answer(uuid, text, date, text) from public, anon, authenticated, service_role;

-- Record the customer's answer on an approved quote: `quotes`, a person.
create function public.money_record_quote_answer(quote_id uuid, accepted boolean, by_name text, answered_on date, how text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.money_quote_client('quotes');
  q  public.money_quotes;
begin
  select * into q from public.money_quotes x where x.id = money_record_quote_answer.quote_id and x.client_id = me for update;
  if not found then
    raise exception 'That quote isn''t in this business.' using errcode = '42501';
  end if;
  if q.status <> 'approved' then
    raise exception 'Approve this quote before recording the customer''s answer.' using errcode = '23514';
  end if;
  if accepted is null then
    raise exception 'Pick accepted or declined.' using errcode = '23514';
  end if;
  perform public.money_check_answer(me, by_name, answered_on, how);
  update public.money_quotes x
  set status = case when accepted then 'accepted' else 'declined' end,
      answer_by_name = btrim(by_name), answered_on = money_record_quote_answer.answered_on,
      answer_how = how, recorded_by = auth.uid(), recorded_at = now()
  where x.id = q.id;
end
$$;

-- The expected work orders of a quote or change order, as jobs' functions take them: a json array
-- in order, {planned_id, title, kind, vendor_id}. Empty when work orders are off (5.2 setting):
-- jobs then makes work order 1 only.
create function public.money_planned_json(quote_id uuid, change_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when not public.jobs_work_orders_on() then '[]'::jsonb else
         coalesce(jsonb_agg(jsonb_build_object('planned_id', p.id, 'title', p.title, 'kind', p.kind, 'vendor_id', p.vendor_id)
                            order by p.position, p.created_at, p.id), '[]'::jsonb) end
  from public.money_planned_work_orders p
  where (money_planned_json.quote_id is not null and p.quote_id = money_planned_json.quote_id)
     or (money_planned_json.change_order_id is not null and p.change_order_id = money_planned_json.change_order_id)
$$;
revoke execute on function public.money_planned_json(uuid, uuid) from public, anon, authenticated, service_role;

-- Record the customer's answer on an approved change order: `quotes`, a person. Accepted: its
-- expected work orders are added to the job (open, no day) through jobs' function, which checks
-- `jobs`; the job must not be done or cancelled.
create function public.money_record_change_order_answer(change_order_id uuid, accepted boolean, by_name text,
                                                        answered_on date, how text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.money_quote_client('quotes');
  o   public.money_change_orders;
  j   record;
  r   jsonb;
  w   jsonb;
begin
  select * into o from public.money_change_orders x
  where x.id = money_record_change_order_answer.change_order_id and x.client_id = me for update;
  if not found then
    raise exception 'That change order isn''t in this business.' using errcode = '42501';
  end if;
  if o.status <> 'approved' then
    raise exception 'Approve this change order before recording the customer''s answer.' using errcode = '23514';
  end if;
  if accepted is null then
    raise exception 'Pick accepted or declined.' using errcode = '23514';
  end if;
  perform public.money_check_answer(me, by_name, answered_on, how);
  if accepted then
    select * into j from public.money_job_for_change_order(o.job_id, me);
    if j.status = 'done' then
      raise exception 'Job % is done. A change order can''t be added.', j.number using errcode = '23514';
    end if;
    if j.status = 'cancelled' then
      raise exception 'Job % is cancelled. A change order can''t be added.', j.number using errcode = '23514';
    end if;
    r := public.jobs_add_change_order_work_orders(o.job_id, o.id, public.money_planned_json(null, o.id));
    for w in select * from jsonb_array_elements(coalesce(r -> 'work_orders', '[]'::jsonb)) loop
      update public.money_planned_work_orders x set work_order_id = (w ->> 'work_order_id')::uuid
      where x.id = (w ->> 'planned_id')::uuid and x.change_order_id = o.id;
    end loop;
  end if;
  update public.money_change_orders x
  set status = case when accepted then 'accepted' else 'declined' end,
      answer_by_name = btrim(by_name), answered_on = money_record_change_order_answer.answered_on,
      answer_how = how, recorded_by = auth.uid(), recorded_at = now()
  where x.id = o.id;
end
$$;

-- Make job: an accepted quote, once, with a job type; `quotes` and a person here, `jobs` and every
-- new job's checks in jobs' function. Returns the job's id.
create function public.money_make_job(quote_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.money_quote_client('quotes');
  q   public.money_quotes;
  job uuid;
  n   integer;
  r   jsonb;
  w   jsonb;
begin
  select * into q from public.money_quotes x where x.id = money_make_job.quote_id and x.client_id = me for update;
  if not found then
    raise exception 'That quote isn''t in this business.' using errcode = '42501';
  end if;
  if q.job_id is not null then
    select j.number into n from public.jobs j where j.id = q.job_id;
    raise exception '% already has job %.', public.money_quote_label(q.number), n using errcode = '23514';
  end if;
  if q.status <> 'accepted' then
    raise exception 'Only an accepted quote can become a job.' using errcode = '23514';
  end if;
  if q.job_type_id is null then
    raise exception 'Pick a job type for this quote before making the job.' using errcode = '23514';
  end if;
  r := public.jobs_make_job_from_quote(q.id, q.customer_id, q.site_id, q.equipment_id, q.job_type_id,
                                       coalesce(nullif(q.title, ''), public.money_quote_label(q.number)),
                                       null, public.money_planned_json(q.id, null));
  job := (r ->> 'job_id')::uuid;
  for w in select * from jsonb_array_elements(coalesce(r -> 'work_orders', '[]'::jsonb)) loop
    update public.money_planned_work_orders x set work_order_id = (w ->> 'work_order_id')::uuid
    where x.id = (w ->> 'planned_id')::uuid and x.quote_id = q.id;
  end loop;
  update public.money_quotes x set job_id = job where x.id = q.id;
  return job;
end
$$;

-- Copy to a new draft (any status; the old one stays as it was): `quotes`. An agent may (drafting).
-- Returns the new quote's id.
create function public.money_copy_quote(quote_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.foundation_current_client_id();
  q     public.money_quotes;
  newid uuid;
  p     record;
  pid   uuid;
begin
  if me is null or not public.foundation_caller_can('quotes') then
    raise exception 'You can''t work on quotes. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  select * into q from public.money_quotes x where x.id = money_copy_quote.quote_id and x.client_id = me;
  if not found then
    raise exception 'That quote isn''t in this business.' using errcode = '42501';
  end if;
  insert into public.money_quotes (client_id, customer_id, site_id, equipment_id, job_type_id, title, style,
                                   hourly_rate_cents, estimate_cents, good_until, notes, copied_from, created_by)
  values (me, q.customer_id, q.site_id, q.equipment_id, q.job_type_id, q.title, q.style,
          q.hourly_rate_cents, q.estimate_cents, null, q.notes, q.id, auth.uid())
  returning id into newid;
  for p in select * from public.money_planned_work_orders x where x.quote_id = q.id loop
    insert into public.money_planned_work_orders (client_id, quote_id, title, kind, vendor_id, position)
    values (me, newid, p.title, p.kind, p.vendor_id, p.position) returning id into pid;
    insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents,
                                          vendor_id, planned_work_order_id, position)
    select me, newid, l.kind, l.description, l.qty, l.unit_price_cents, l.vendor_id, pid, l.position
    from public.money_quote_lines l where l.quote_id = q.id and l.planned_work_order_id = p.id;
  end loop;
  insert into public.money_quote_lines (client_id, quote_id, kind, description, qty, unit_price_cents, vendor_id, position)
  select me, newid, l.kind, l.description, l.qty, l.unit_price_cents, l.vendor_id, l.position
  from public.money_quote_lines l where l.quote_id = q.id and l.planned_work_order_id is null;
  return newid;
end
$$;

revoke execute on function public.money_approve_quote(uuid) from public, anon;
revoke execute on function public.money_approve_change_order(uuid) from public, anon;
revoke execute on function public.money_record_quote_answer(uuid, boolean, text, date, text) from public, anon;
revoke execute on function public.money_record_change_order_answer(uuid, boolean, text, date, text) from public, anon;
revoke execute on function public.money_make_job(uuid) from public, anon;
revoke execute on function public.money_copy_quote(uuid) from public, anon;
grant execute on function public.money_approve_quote(uuid) to authenticated, service_role;
grant execute on function public.money_approve_change_order(uuid) to authenticated, service_role;
grant execute on function public.money_record_quote_answer(uuid, boolean, text, date, text) to authenticated, service_role;
grant execute on function public.money_record_change_order_answer(uuid, boolean, text, date, text) to authenticated, service_role;
grant execute on function public.money_make_job(uuid) to authenticated, service_role;
grant execute on function public.money_copy_quote(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Views (security_invoker: own business, `quotes` only)
-- ---------------------------------------------------------------------------------------------

-- Still waiting for an answer (draft or approved) past its good-until date: a warning, never a block.
create function public.money_good_until_warning(label text, status text, good_until date, client uuid)
returns text
language sql
stable
set search_path = ''
as $$
  select case when status in ('draft', 'approved') and good_until is not null
                   and good_until < public.foundation_client_today(client)
              then label || ' was good until ' || to_char(good_until, 'YYYY-MM-DD') || '.' end
$$;
grant execute on function public.money_good_until_warning(text, text, date, uuid) to authenticated, service_role;

-- "$17,950" (cents only when there are some).
create function public.money_dollar_words(cents bigint)
returns text
language sql
immutable
set search_path = ''
as $$
  select '$' || case when cents % 100 = 0 then to_char(cents / 100, 'FM999,999,999,990')
                     else to_char(cents / 100.0, 'FM999,999,999,990.00') end
$$;
grant execute on function public.money_dollar_words(bigint) to authenticated, service_role;

create view public.money_quote_v1 with (security_invoker = true) as
  select q.id, q.number, public.money_quote_label(q.number) as label, q.status, q.style, q.title,
         q.customer_id, c.name as customer_name, q.site_id, q.equipment_id, q.job_type_id,
         q.hourly_rate_cents, q.estimate_cents, q.total_cents, q.currency, q.good_until, q.notes,
         q.answer_by_name, q.answered_on, q.answer_how, q.approved_by, q.approved_at,
         q.job_id, j.number as job_number, q.copied_from,
         public.money_good_until_warning(public.money_quote_label(q.number), q.status, q.good_until, q.client_id) as warning,
         q.created_at
  from public.money_quotes q
  left join public.customers_customer_v1 c on c.id = q.customer_id
  left join public.jobs_job_v1 j on j.id = q.job_id;

create view public.money_change_order_v1 with (security_invoker = true) as
  select o.id, o.job_id, o.number, public.money_change_order_label(o.number) as label, o.title, o.reason,
         o.status, o.total_cents, o.currency, o.good_until, o.answer_by_name, o.answered_on, o.answer_how,
         public.money_good_until_warning(public.money_change_order_label(o.number), o.status, o.good_until, o.client_id) as warning,
         o.created_at
  from public.money_change_orders o;

-- One row per job made from a quote: the quote plus its accepted change orders.
-- words: "Quoted $17,950 + CO-1 $3,200 = $21,150".
create view public.money_job_agreed_v1 with (security_invoker = true) as
  select q.job_id, q.id as quote_id, public.money_quote_label(q.number) as quote_number,
         q.total_cents as quote_total_cents,
         coalesce(co.cents, 0)::integer as change_orders_cents,
         (q.total_cents + coalesce(co.cents, 0))::integer as agreed_cents,
         q.currency,
         'Quoted ' || public.money_dollar_words(q.total_cents)
           || coalesce(co.words, '')
           || case when co.cents is null then '' else ' = ' || public.money_dollar_words(q.total_cents + co.cents) end
           as words
  from public.money_quotes q
  left join lateral (
    select sum(o.total_cents) as cents,
           string_agg(' + ' || public.money_change_order_label(o.number) || ' ' || public.money_dollar_words(o.total_cents),
                      '' order by o.number) as words
    from public.money_change_orders o
    where o.job_id = q.job_id and o.status = 'accepted'
  ) co on true
  where q.job_id is not null;

revoke all on public.money_quote_v1, public.money_change_order_v1, public.money_job_agreed_v1
  from public, anon, authenticated, service_role;
grant select on public.money_quote_v1, public.money_change_order_v1, public.money_job_agreed_v1
  to authenticated, service_role;

update public.module_versions set version = '0.5.0', updated_at = now() where module = 'money';
