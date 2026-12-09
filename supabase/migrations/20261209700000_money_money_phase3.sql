-- money, Phase 3, slice (k): invoicing, database part (modules/money/SPEC.md, approved by Derek
-- 2026-12-09). No screens (slice l).
--
-- Adds (add-only):
--   money_settings, money_invoices, money_invoice_lines, money_payments
--     (client data: foundation_protect_table, audited, office only)
--   money_draft_from_job(job_id)                         a draft from a done job
--   money_add_line / money_change_line / money_remove_line   typed lines on a draft
--   money_approve(invoice_id)                            a person approves: the next number
--   money_void(invoice_id, reason)                       number kept, never reused
--   money_record_payment(invoice_id, amount_cents, paid_on, method, note)
--   money_setup_status()                                 the "Money settings" setup step's check
--   views money_invoice_v1, money_job_invoice_v1
--   module_versions money 0.1.0, setup step "Money settings" (required, after foundation)
--
-- Who is who (as in foundation): "app user" = database role anon or authenticated. "Our side" =
-- service_role or postgres (the seed, migrations, our scripts). Row rules apply to app users.
--
-- Office only: every table here also has a restrictive row rule, so a tech (or a disabled or
-- invited person) of the same business sees no rows at all. Functions say "Only the office can
-- see invoices."
--
-- Writes: app users change settings directly (office only) and may delete a draft invoice;
-- everything else goes through the functions below, which are security definer: they check the
-- caller themselves (auth.uid(), own business), then write as our side. The row rules below hold
-- for our side too (the seed): totals are always worked out here from the lines, an approved or
-- void invoice never changes (except approved -> void), a number is never given twice.
--
-- Arithmetic (DECISIONS 2026-12-01; SPEC "Decisions"): each line's amount is qty x unit price,
-- rounded half up to the cent; tax is the subtotal x rate / 100, rounded half up to the cent.
-- Postgres's round() on numeric rounds halves away from zero, which for amounts >= 0 is half up.
-- A line's product is first rounded to 6 places, so a labour qty such as 100/60 (1.6666...)
-- times the rate lands on the exact cent value before the half-up rounding.
--
-- Reads from other modules (docs/DEPENDENCIES.md): jobs_job_v1 (status, labour_minutes,
-- customer_id, number); inside the security definer functions, jobs.client_id and
-- customers.client_id to check the business (as scheduling does); customers_customer_v1 (names);
-- foundation_business_v1 (tax_registered); inventory_job_parts_v1 (parts used, when the
-- inventory add-on is on); foundation_client_today(client_id).

-- ---------------------------------------------------------------------------------------------
-- 1. Version
-- ---------------------------------------------------------------------------------------------

-- 'money' is registered (core) by foundation already; register again in case its name changes.
select public.foundation_register_module('money', 'Money', true, '{}');

insert into public.module_versions (module, version) values ('money', '0.1.0')
  on conflict (module) do update set version = excluded.version, updated_at = now();

-- ---------------------------------------------------------------------------------------------
-- 2. Who is the office
-- ---------------------------------------------------------------------------------------------

-- Is the signed-in person an active owner (Admin) or office person of their own business?
-- Filters on auth.uid(), so it answers for the caller even inside a security definer function.
create function public.money_caller_is_office()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.users u
    where u.id = auth.uid() and u.role in ('owner', 'office') and u.status = 'active'
      and u.client_id = public.foundation_current_client_id()
  )
$$;

revoke execute on function public.money_caller_is_office() from public;
-- anon too: the office-only row rule calls it for anyone (anon gets false, so no rows).
grant execute on function public.money_caller_is_office() to anon, authenticated, service_role;

create function public.money_require_office()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.money_caller_is_office() then
    raise exception 'Only the office can see invoices.' using errcode = '42501';
  end if;
end
$$;

revoke execute on function public.money_require_office() from public;
grant execute on function public.money_require_office() to anon, authenticated, service_role;

-- A person, not an agent and not our side's scripts (SPEC "A person approves"). Works inside a
-- security definer function: it looks at the caller's token, not the database role.
--   * the token's role is 'authenticated' (a signed-in app user); service_role and scripts
--     with no token are refused;
--   * the token is not marked as an agent: claim hbs_agent (top level or in app_metadata) is
--     not true. An agent acting for a business must carry it (or run as our side).
-- The office check comes after, in the caller.
create function public.money_caller_is_person()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(auth.jwt() ->> 'role', '') = 'authenticated'
     and auth.uid() is not null
     and coalesce(auth.jwt() ->> 'hbs_agent', 'false') <> 'true'
     and coalesce(auth.jwt() -> 'app_metadata' ->> 'hbs_agent', 'false') <> 'true'
$$;

revoke execute on function public.money_caller_is_person() from public, anon;
grant execute on function public.money_caller_is_person() to authenticated, service_role;

-- "$54.75": cents as dollars for messages.
create function public.money_dollars(cents bigint)
returns text
language sql
immutable
set search_path = ''
as $$
  select '$' || to_char(cents / 100.0, 'FM999,999,999,990.00')
$$;

-- One line's amount: qty x unit price, rounded half up to the cent.
create function public.money_line_amount(qty numeric, unit_price_cents integer)
returns integer
language sql
immutable
set search_path = ''
as $$
  select round(round(qty * unit_price_cents, 6))::integer
$$;

-- Tax on a subtotal: subtotal x rate / 100, rounded half up to the cent.
create function public.money_tax(subtotal_cents bigint, rate_percent numeric)
returns integer
language sql
immutable
set search_path = ''
as $$
  select round(subtotal_cents * rate_percent / 100)::integer
$$;

grant execute on function public.money_dollars(bigint), public.money_line_amount(numeric, integer),
  public.money_tax(bigint, numeric) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. The tables
-- ---------------------------------------------------------------------------------------------

create table public.money_settings (
  id                      uuid primary key default gen_random_uuid(),
  client_id               uuid not null references public.clients (id),
  labour_rate_cents_per_h integer,
  currency                text not null,
  tax_name                text,
  tax_rate_percent        numeric(5,2),
  payment_terms_days      integer,
  next_invoice_number     integer,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  constraint money_settings_one_per_client unique (client_id),
  constraint money_settings_labour_rate check (labour_rate_cents_per_h is null or labour_rate_cents_per_h > 0),
  constraint money_settings_currency check (currency ~ '^[A-Z]{3}$'),
  constraint money_settings_tax_rate check (tax_rate_percent is null or tax_rate_percent >= 0),
  constraint money_settings_terms check (payment_terms_days is null or payment_terms_days >= 0),
  constraint money_settings_next_number check (next_invoice_number is null or next_invoice_number > 0)
);

create table public.money_invoices (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients (id),
  number           integer,
  job_id           uuid references public.jobs (id),
  customer_id      uuid not null references public.customers (id),
  status           text not null default 'draft',
  tax_name         text not null,
  tax_rate_percent numeric(5,2) not null,
  subtotal_cents   integer not null default 0,
  tax_cents        integer not null default 0,
  total_cents      integer not null default 0,
  currency         text not null,
  issued_on        date,
  due_on           date,
  approved_by      uuid references public.users (id),
  approved_at      timestamptz,
  void_reason      text,
  voided_by        uuid references public.users (id),
  voided_at        timestamptz,
  created_by       uuid references public.users (id),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint money_invoices_number_key unique (client_id, number),
  constraint money_invoices_number_positive check (number is null or number > 0),
  constraint money_invoices_status check (status in ('draft', 'approved', 'void')),
  constraint money_invoices_tax_rate check (tax_rate_percent >= 0),
  constraint money_invoices_currency check (currency ~ '^[A-Z]{3}$'),
  constraint money_invoices_amounts check (subtotal_cents >= 0 and tax_cents >= 0 and total_cents = subtotal_cents + tax_cents),
  -- A draft has no number and no issue day; approved and void ones always have both.
  constraint money_invoices_numbered check (
    (status = 'draft' and number is null and issued_on is null and due_on is null)
    or (status <> 'draft' and number is not null and issued_on is not null and due_on is not null)),
  constraint money_invoices_void_reason check (status <> 'void' or btrim(coalesce(void_reason, '')) <> '')
);

-- One invoice that isn't void per job (SPEC "One invoice per job").
create unique index money_invoices_one_per_job on public.money_invoices (job_id) where status <> 'void';
create index money_invoices_customer_idx on public.money_invoices (customer_id);
create index money_invoices_client_status_idx on public.money_invoices (client_id, status);

create table public.money_invoice_lines (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients (id),
  invoice_id       uuid not null references public.money_invoices (id) on delete cascade,
  kind             text not null,
  description      text not null,
  qty              numeric not null,
  unit_price_cents integer not null,
  amount_cents     integer not null default 0,
  part_number      text,
  position         integer not null default 0,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint money_invoice_lines_kind check (kind in ('labour', 'part', 'other')),
  constraint money_invoice_lines_qty check (qty > 0),
  constraint money_invoice_lines_price check (unit_price_cents >= 0),
  constraint money_invoice_lines_description check (btrim(description) <> '')
);

create index money_invoice_lines_invoice_idx on public.money_invoice_lines (invoice_id);
create index money_invoice_lines_client_idx on public.money_invoice_lines (client_id);

create table public.money_payments (
  id           uuid primary key default gen_random_uuid(),
  client_id    uuid not null references public.clients (id),
  invoice_id   uuid not null references public.money_invoices (id),
  amount_cents integer not null,
  paid_on      date not null,
  method       text not null,
  note         text,
  by_user_id   uuid references public.users (id),
  created_at   timestamptz not null default now(),
  constraint money_payments_amount check (amount_cents > 0),
  constraint money_payments_method check (method in ('cash', 'cheque', 'e-transfer', 'card', 'other'))
);

create index money_payments_invoice_idx on public.money_payments (invoice_id);
create index money_payments_client_idx on public.money_payments (client_id);

select public.foundation_protect_table('public.money_settings');
select public.foundation_protect_table('public.money_invoices');
select public.foundation_protect_table('public.money_invoice_lines');
select public.foundation_protect_table('public.money_payments');

-- Office only, on top of foundation's own-business rules (restrictive: both must pass).
do $$
declare
  t text;
begin
  foreach t in array array['money_settings', 'money_invoices', 'money_invoice_lines', 'money_payments'] loop
    execute format('create policy money_office_only on public.%I as restrictive for all to anon, authenticated '
                   'using ((select public.money_caller_is_office())) '
                   'with check ((select public.money_caller_is_office()))', t);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 4. Row rules
-- ---------------------------------------------------------------------------------------------

-- Does a settings row have what drafting needs: a labour rate, and a tax that matches the
-- business's registration (registered: a name and a rate above 0; not registered: 0%)?
create function public.money_settings_can_draft(s public.money_settings, registered boolean)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select s.id is not null
     and s.labour_rate_cents_per_h is not null
     and registered is not null
     and s.tax_rate_percent is not null
     and case when registered
              then s.tax_rate_percent > 0 and btrim(coalesce(s.tax_name, '')) <> ''
              else s.tax_rate_percent = 0 end
$$;

-- Does it have what approving needs: payment terms and a next invoice number?
create function public.money_settings_can_number(s public.money_settings)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select s.id is not null and s.payment_terms_days is not null and s.next_invoice_number is not null
$$;

-- The business's tax registration (our side: any business; app users: their own).
create function public.money_tax_registered(client uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select c.tax_registered from public.clients c where c.id = client
$$;
revoke execute on function public.money_tax_registered(uuid) from public, anon, authenticated, service_role;

-- money_settings: the office only; never deleted from the app (change them instead); the
-- currency is the business's unless given; a tax name is trimmed (empty = none).
create function public.money_settings_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    perform public.money_require_office();
    if tg_op = 'DELETE' then
      raise exception 'Money settings can''t be removed. Change them instead.' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if new.currency is null then
    select c.currency into new.currency from public.clients c where c.id = new.client_id;
  end if;
  new.tax_name := nullif(btrim(coalesce(new.tax_name, '')), '');
  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

-- money_invoices.
--   App users: only the office, and only deleting a draft; everything else is through the
--   functions. Everyone (our side too): an invoice starts as a draft with the business's tax
--   copied in; totals come from its lines; approving needs a number, days and something to bill
--   and moves the next number past it; an approved invoice changes only to void; a void one
--   never changes; approved and void invoices are never deleted (their number stays used).
create function public.money_invoices_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  app boolean := current_user in ('anon', 'authenticated');
  s   public.money_settings;
  sub bigint;
  n   integer;
  owner uuid;
begin
  if app then
    perform public.money_require_office();
    if tg_op <> 'DELETE' then
      raise exception 'Invoices are changed only through the invoice page.' using errcode = '42501';
    end if;
  end if;

  if tg_op = 'DELETE' then
    if old.status <> 'draft' then
      raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
    end if;
    return old;
  end if;

  if tg_op = 'INSERT' then
    if new.status is distinct from 'draft' or new.number is not null or new.issued_on is not null
       or new.approved_by is not null or new.approved_at is not null or new.voided_at is not null then
      raise exception 'An invoice starts as a draft.' using errcode = '23514';
    end if;
    select * into s from public.money_settings x where x.client_id = new.client_id;
    if not public.money_settings_can_draft(s, public.money_tax_registered(new.client_id)) then
      raise exception 'Set up your labour rate and taxes first.' using errcode = '23514';
    end if;
    new.tax_name := coalesce(new.tax_name, s.tax_name, '');
    new.tax_rate_percent := coalesce(new.tax_rate_percent, s.tax_rate_percent);
    new.currency := coalesce(new.currency, s.currency);
    new.created_at := now();
  end if;

  if tg_op = 'UPDATE' and old.status <> 'draft' then
    -- Approved: nothing changes except approved -> void (with its reason). Void: nothing.
    if old.status = 'void'
       or new.status not in ('approved', 'void')
       or (new.number, new.job_id, new.customer_id, new.tax_name, new.tax_rate_percent,
           new.subtotal_cents, new.tax_cents, new.total_cents, new.currency, new.issued_on,
           new.due_on, new.approved_by, new.approved_at, new.created_by, new.created_at)
          is distinct from
          (old.number, old.job_id, old.customer_id, old.tax_name, old.tax_rate_percent,
           old.subtotal_cents, old.tax_cents, old.total_cents, old.currency, old.issued_on,
           old.due_on, old.approved_by, old.approved_at, old.created_by, old.created_at)
       or (new.status = 'approved' and (new.void_reason, new.voided_by, new.voided_at)
                                       is distinct from (old.void_reason, old.voided_by, old.voided_at)) then
      if new is distinct from old then
        raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
      end if;
    end if;
    if new.status = 'void' then
      new.void_reason := btrim(coalesce(new.void_reason, ''));
      if new.void_reason = '' then
        raise exception 'Say why you''re voiding it.' using errcode = '23514';
      end if;
      new.voided_at := coalesce(new.voided_at, now());
    end if;
    new.updated_at := now();
    return new;
  end if;

  -- A draft (new, or being changed, or being approved).
  if tg_op = 'UPDATE' and new.status = 'void' then
    raise exception 'Drafts can be deleted instead.' using errcode = '23514';
  end if;

  -- The customer and the job are this business's.
  select c.client_id into owner from public.customers c where c.id = new.customer_id;
  if owner is distinct from new.client_id then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  if new.job_id is not null then
    owner := null;
    select j.client_id into owner from public.jobs j where j.id = new.job_id;
    if owner is distinct from new.client_id then
      raise exception 'That invoice isn''t in this business.' using errcode = '42501';
    end if;
  end if;

  -- Totals, worked out here from the lines, never typed.
  select coalesce(sum(l.amount_cents), 0) into sub from public.money_invoice_lines l where l.invoice_id = new.id;
  new.subtotal_cents := sub;
  new.tax_cents := public.money_tax(sub, new.tax_rate_percent);
  new.total_cents := new.subtotal_cents + new.tax_cents;

  if new.status = 'approved' then
    if not exists (select 1 from public.money_invoice_lines l where l.invoice_id = new.id)
       or new.total_cents <= 0 then
      raise exception 'This invoice has nothing to bill.' using errcode = '23514';
    end if;
    if new.number is null or new.issued_on is null or new.due_on is null then
      raise exception 'Set up your invoice numbers first.' using errcode = '23514';
    end if;
    new.approved_at := coalesce(new.approved_at, now());
    -- The next number moves past this one, so it is never given again.
    update public.money_settings x set next_invoice_number = greatest(coalesce(x.next_invoice_number, 1), new.number + 1)
    where x.client_id = new.client_id;
  elsif new.number is not null or new.issued_on is not null or new.due_on is not null then
    raise exception 'A draft has no number yet.' using errcode = '23514';
  end if;

  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
    new.created_by := old.created_by;
  end if;
  return new;
end
$$;

-- money_invoice_lines: only through the functions (app users); only on a draft (everyone);
-- this business's invoice; real lines; the amount worked out here. A line being removed with its
-- draft (cascade) finds no invoice and goes.
create function public.money_invoice_lines_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  inv public.money_invoices;
begin
  if current_user in ('anon', 'authenticated') then
    perform public.money_require_office();
    raise exception 'Invoices are changed only through the invoice page.' using errcode = '42501';
  end if;

  if tg_op = 'DELETE' then
    select * into inv from public.money_invoices i where i.id = old.invoice_id;
    if found and inv.status <> 'draft' then
      raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
    end if;
    return old;
  end if;

  if tg_op = 'UPDATE' and new.invoice_id is distinct from old.invoice_id then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  select * into inv from public.money_invoices i where i.id = new.invoice_id;
  if not found or inv.client_id <> new.client_id then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  if inv.status <> 'draft' then
    raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
  end if;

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
  new.part_number := nullif(btrim(coalesce(new.part_number, '')), '');
  new.amount_cents := public.money_line_amount(new.qty, new.unit_price_cents);
  if tg_op = 'INSERT' and coalesce(new.position, 0) = 0 then
    select coalesce(max(l.position), 0) + 1 into new.position
    from public.money_invoice_lines l where l.invoice_id = new.invoice_id;
  end if;
  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

-- After a line changes: touch its invoice, whose rule works the totals out again.
create function public.money_invoice_lines_totals()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  update public.money_invoices i set updated_at = now()
  where i.id = coalesce(new.invoice_id, old.invoice_id) and i.status = 'draft';
  return null;
end
$$;

-- money_payments: only through the function (app users); for everyone: this business's approved
-- invoice, more than 0, never more than what's owing.
create function public.money_payments_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  inv  public.money_invoices;
  paid bigint;
begin
  if current_user in ('anon', 'authenticated') then
    perform public.money_require_office();
    raise exception 'Invoices are changed only through the invoice page.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;

  select * into inv from public.money_invoices i where i.id = new.invoice_id;
  if not found or inv.client_id <> new.client_id then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  if inv.status <> 'approved' then
    raise exception 'Approve the invoice before recording a payment.' using errcode = '23514';
  end if;
  if new.amount_cents is null or new.amount_cents <= 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  select coalesce(sum(p.amount_cents), 0) into paid
  from public.money_payments p where p.invoice_id = new.invoice_id and p.id <> new.id;
  if new.amount_cents > inv.total_cents - paid then
    raise exception 'That''s more than the % still owing.', public.money_dollars(inv.total_cents - paid)
      using errcode = '23514';
  end if;
  new.note := nullif(btrim(coalesce(new.note, '')), '');
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

create trigger money_rules
  before insert or update or delete on public.money_settings
  for each row execute function public.money_settings_rules();
create trigger money_rules
  before insert or update or delete on public.money_invoices
  for each row execute function public.money_invoices_rules();
create trigger money_rules
  before insert or update or delete on public.money_invoice_lines
  for each row execute function public.money_invoice_lines_rules();
create trigger money_totals
  after insert or update or delete on public.money_invoice_lines
  for each row execute function public.money_invoice_lines_totals();
create trigger money_rules
  before insert or update or delete on public.money_payments
  for each row execute function public.money_payments_rules();

do $$
declare
  t text;
begin
  foreach t in array array['money_settings', 'money_invoices', 'money_invoice_lines', 'money_payments'] loop
    execute format('create trigger foundation_audit after insert or update or delete on public.%I '
                   'for each row execute function public.foundation_audit()', t);
  end loop;
end
$$;

revoke execute on function public.money_settings_rules() from public, anon, authenticated, service_role;
revoke execute on function public.money_invoices_rules() from public, anon, authenticated, service_role;
revoke execute on function public.money_invoice_lines_rules() from public, anon, authenticated, service_role;
revoke execute on function public.money_invoice_lines_totals() from public, anon, authenticated, service_role;
revoke execute on function public.money_payments_rules() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. The functions (security definer: they check the caller, then write as our side)
-- ---------------------------------------------------------------------------------------------

-- The caller's business, or "Only the office can see invoices."
create function public.money_office_client()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null or not public.money_caller_is_office() then
    raise exception 'Only the office can see invoices.' using errcode = '42501';
  end if;
  return me;
end
$$;
revoke execute on function public.money_office_client() from public, anon, authenticated, service_role;

-- A draft invoice from a done job: a labour line (the job's minutes at the labour rate,
-- "Labour, 3.5 h") and, with the inventory add-on on, a part line per part used (the price that
-- day). Returns the invoice's id.
create function public.money_draft_from_job(job_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.money_office_client();
  s     public.money_settings;
  j     record;
  inv   public.money_invoices;
  made  uuid;
  pos   integer := 0;
  p     record;
begin
  select * into s from public.money_settings x where x.client_id = me;
  if not public.money_settings_can_draft(s, public.money_tax_registered(me)) then
    raise exception 'Set up your labour rate and taxes first.' using errcode = '23514';
  end if;

  if not exists (select 1 from public.jobs x where x.id = money_draft_from_job.job_id and x.client_id = me) then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  select v.id, v.number, v.customer_id, v.status, v.labour_minutes into j
  from public.jobs_job_v1 v where v.id = money_draft_from_job.job_id;
  if j.status <> 'done' then
    raise exception 'Job % isn''t done yet.', j.number using errcode = '23514';
  end if;

  select * into inv from public.money_invoices i
  where i.job_id = j.id and i.client_id = me and i.status <> 'void';
  if found then
    if inv.status = 'draft' then
      raise exception 'Job % already has a draft invoice.', j.number using errcode = '23505';
    end if;
    raise exception 'Job % already has invoice %.', j.number, inv.number using errcode = '23505';
  end if;

  begin
    insert into public.money_invoices (client_id, job_id, customer_id, created_by)
    values (me, j.id, j.customer_id, auth.uid())
    returning id into made;
  exception when unique_violation then
    -- Two drafts at once for one job: the second is refused, as above.
    raise exception 'Job % already has a draft invoice.', j.number using errcode = '23505';
  end;

  -- The labour line (the seed copies this exactly): "Labour, 3.5 h", qty = minutes / 60 (hours),
  -- unit price = the labour rate per hour.
  if coalesce(j.labour_minutes, 0) > 0 then
    pos := pos + 1;
    insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
    values (me, made, 'labour', 'Labour, ' || trim_scale(round(j.labour_minutes / 60.0, 2)) || ' h',
            j.labour_minutes / 60.0, s.labour_rate_cents_per_h, pos);
  end if;

  if public.foundation_module_is_on('inventory') then
    -- inventory_job_parts_v1 (agreed with inventory 2026-12-09): one row per stock move on the
    -- job; uses that were applied are kind 'use', not needs_review, with the price that day. One
    -- line per part and price.
    for p in
      select ip.part_number, ip.name, sum(ip.qty) as qty_used, ip.price_cents
      from public.inventory_job_parts_v1 ip
      where ip.job_id = j.id and ip.kind = 'use' and not coalesce(ip.needs_review, false)
      group by ip.item_id, ip.part_number, ip.name, ip.price_cents
      having sum(ip.qty) > 0
      order by ip.part_number, ip.price_cents
    loop
      pos := pos + 1;
      insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, part_number, position)
      values (me, made, 'part', p.name, p.qty_used, p.price_cents, p.part_number, pos);
    end loop;
  end if;

  return made;
end
$$;

-- The draft, locked for this change, or the right refusal.
create function public.money_draft_for_change(invoice_id uuid)
returns public.money_invoices
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.money_office_client();
  inv public.money_invoices;
begin
  select * into inv from public.money_invoices i
  where i.id = money_draft_for_change.invoice_id and i.client_id = me for update;
  if not found then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  if inv.status <> 'draft' then
    raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
  end if;
  return inv;
end
$$;
revoke execute on function public.money_draft_for_change(uuid) from public, anon, authenticated, service_role;

-- A typed line on a draft (kind 'part' or 'other', or 'labour'). Returns the line's id.
create function public.money_add_line(invoice_id uuid, kind text, description text, qty numeric,
                                      unit_price_cents integer, part_number text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  inv  public.money_invoices := public.money_draft_for_change(money_add_line.invoice_id);
  made uuid;
begin
  insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, part_number)
  values (inv.client_id, inv.id, coalesce(money_add_line.kind, 'other'), money_add_line.description,
          money_add_line.qty, money_add_line.unit_price_cents, money_add_line.part_number)
  returning id into made;
  return made;
end
$$;

-- Change a line on a draft.
create function public.money_change_line(line_id uuid, kind text, description text, qty numeric,
                                         unit_price_cents integer, part_number text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.money_office_client();
  ln  public.money_invoice_lines;
  inv public.money_invoices;
begin
  select * into ln from public.money_invoice_lines l where l.id = money_change_line.line_id and l.client_id = me;
  if not found then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  inv := public.money_draft_for_change(ln.invoice_id);
  update public.money_invoice_lines l
  set kind = coalesce(money_change_line.kind, l.kind), description = money_change_line.description,
      qty = money_change_line.qty, unit_price_cents = money_change_line.unit_price_cents,
      part_number = money_change_line.part_number
  where l.id = ln.id;
end
$$;

-- Remove a line from a draft.
create function public.money_remove_line(line_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.money_office_client();
  ln  public.money_invoice_lines;
  inv public.money_invoices;
begin
  select * into ln from public.money_invoice_lines l where l.id = money_remove_line.line_id and l.client_id = me;
  if not found then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  inv := public.money_draft_for_change(ln.invoice_id);
  delete from public.money_invoice_lines l where l.id = ln.id;
end
$$;

-- A person (office or admin, never an agent or our side's scripts) approves a draft: it gets the
-- business's next invoice number (never one already given), its issue day (the shop's today) and
-- due day (+ payment terms), and is locked. The settings row is locked first, so two approvals at
-- once take turns: the second gets the next number. Returns the number.
create function public.money_approve(invoice_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid;
  inv   public.money_invoices;
  s     public.money_settings;
  n     integer;
  today date;
begin
  if not public.money_caller_is_person() then
    raise exception 'A person has to approve this invoice.' using errcode = '42501';
  end if;
  me := public.money_office_client();

  select * into inv from public.money_invoices i
  where i.id = money_approve.invoice_id and i.client_id = me for update;
  if not found then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  if inv.status <> 'draft' then
    raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
  end if;
  if inv.total_cents <= 0 or not exists (select 1 from public.money_invoice_lines l where l.invoice_id = inv.id) then
    raise exception 'This invoice has nothing to bill.' using errcode = '23514';
  end if;

  select * into s from public.money_settings x where x.client_id = me for update;
  if not public.money_settings_can_number(s) then
    raise exception 'Set up your invoice numbers first.' using errcode = '23514';
  end if;

  -- Never a number already given in this business (a void one included).
  n := s.next_invoice_number;
  while exists (select 1 from public.money_invoices i where i.client_id = me and i.number = n) loop
    n := n + 1;
  end loop;

  today := public.foundation_client_today(me);
  update public.money_invoices i
  set status = 'approved', number = n, issued_on = today, due_on = today + s.payment_terms_days,
      approved_by = auth.uid(), approved_at = now()
  where i.id = inv.id;
  return n;
end
$$;

-- Void an approved invoice, with a reason. Its number is kept and never used again; its job can
-- be invoiced again.
create function public.money_void(invoice_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.money_office_client();
  inv public.money_invoices;
begin
  select * into inv from public.money_invoices i
  where i.id = money_void.invoice_id and i.client_id = me for update;
  if not found then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  if inv.status = 'draft' then
    raise exception 'Drafts can be deleted instead.' using errcode = '23514';
  end if;
  if inv.status = 'void' then
    raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
  end if;
  if btrim(coalesce(money_void.reason, '')) = '' then
    raise exception 'Say why you''re voiding it.' using errcode = '23514';
  end if;
  update public.money_invoices i
  set status = 'void', void_reason = btrim(money_void.reason), voided_by = auth.uid(), voided_at = now()
  where i.id = inv.id;
end
$$;

-- Money received against an approved invoice. Returns the payment's id.
create function public.money_record_payment(invoice_id uuid, amount_cents integer, paid_on date,
                                            method text, note text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.money_office_client();
  inv  public.money_invoices;
  made uuid;
begin
  -- Locked, so two payments at once can't both fit under the balance.
  select * into inv from public.money_invoices i
  where i.id = money_record_payment.invoice_id and i.client_id = me for update;
  if not found then
    raise exception 'That invoice isn''t in this business.' using errcode = '42501';
  end if;
  insert into public.money_payments (client_id, invoice_id, amount_cents, paid_on, method, note, by_user_id)
  values (me, inv.id, money_record_payment.amount_cents, money_record_payment.paid_on,
          money_record_payment.method, money_record_payment.note, auth.uid())
  returning id into made;
  return made;
end
$$;

revoke execute on function public.money_draft_from_job(uuid) from public, anon, service_role;
revoke execute on function public.money_add_line(uuid, text, text, numeric, integer, text) from public, anon, service_role;
revoke execute on function public.money_change_line(uuid, text, text, numeric, integer, text) from public, anon, service_role;
revoke execute on function public.money_remove_line(uuid) from public, anon, service_role;
revoke execute on function public.money_void(uuid, text) from public, anon, service_role;
revoke execute on function public.money_record_payment(uuid, integer, date, text, text) from public, anon, service_role;
grant execute on function public.money_draft_from_job(uuid) to authenticated;
grant execute on function public.money_add_line(uuid, text, text, numeric, integer, text) to authenticated;
grant execute on function public.money_change_line(uuid, text, text, numeric, integer, text) to authenticated;
grant execute on function public.money_remove_line(uuid) to authenticated;
grant execute on function public.money_void(uuid, text) to authenticated;
grant execute on function public.money_record_payment(uuid, integer, date, text, text) to authenticated;
-- service_role may call approve, to be told "A person has to approve this invoice."
revoke execute on function public.money_approve(uuid) from public, anon;
grant execute on function public.money_approve(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. The setup step (docs/CONTRACTS.md §9)
-- ---------------------------------------------------------------------------------------------

-- Done when the signed-in person's business has a settings row with a labour rate, a tax that
-- matches its registration, payment terms and a next invoice number. One row, or none when
-- nobody (or nobody with a business) is signed in. Security definer so the setup list says the
-- same for every person of the business (a tech can't read money_settings).
create function public.money_setup_status()
returns table (done boolean, missing text[])
language sql
stable
security definer
set search_path = ''
as $$
  select can_draft and can_number,
         array_remove(array[
           case when not can_draft then 'Set up your labour rate and taxes first.' end,
           case when not can_number then 'Set up your invoice numbers first.' end], null)
  from (
    select public.money_settings_can_draft(s, public.money_tax_registered(me.id)) as can_draft,
           public.money_settings_can_number(s) as can_number
    from (select public.foundation_current_client_id() as id) me
    left join public.money_settings s on s.client_id = me.id
    where me.id is not null
  ) x
$$;

revoke execute on function public.money_setup_status() from public, anon;
grant execute on function public.money_setup_status() to authenticated, service_role;

-- Required, after Business details (legal name, address, tax registered). The screen is Money
-- settings (slice l); the shell wires /m/money/*.
select public.foundation_register_setup_step('money', 'Money settings', true, array['foundation'],
                                             '/m/money/settings', false);

-- ---------------------------------------------------------------------------------------------
-- 7. The views other modules read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- security_invoker: each view reads through the caller's own row rules (own business, office only).
-- "paid" = approved and nothing owing; "overdue" = approved, something owing, due before the
-- shop's today.
create view public.money_invoice_v1 with (security_invoker = true) as
  select i.id, i.number, i.status, i.job_id, j.number as job_number,
         i.customer_id, c.name as customer_name,
         i.issued_on, i.due_on, i.tax_name, i.tax_rate_percent,
         i.subtotal_cents, i.tax_cents, i.total_cents, i.currency,
         coalesce(p.paid_cents, 0)::integer as paid_cents,
         case when i.status = 'approved' then i.total_cents - coalesce(p.paid_cents, 0) else 0 end::integer as balance_cents,
         i.status = 'approved' and i.total_cents - coalesce(p.paid_cents, 0) = 0 as paid,
         i.status = 'approved' and i.total_cents - coalesce(p.paid_cents, 0) > 0
           and i.due_on < public.foundation_client_today(i.client_id) as overdue,
         i.approved_by, i.approved_at, i.void_reason, i.voided_at, i.created_at
  from public.money_invoices i
  left join public.jobs_job_v1 j on j.id = i.job_id
  left join public.customers_customer_v1 c on c.id = i.customer_id
  left join (select x.invoice_id, sum(x.amount_cents) as paid_cents
             from public.money_payments x group by x.invoice_id) p on p.invoice_id = i.id;

-- Per job: its invoice that isn't void, if any (no row = "Make invoice").
create view public.money_job_invoice_v1 with (security_invoker = true) as
  select v.job_id, v.id as invoice_id, v.number, v.status, v.total_cents, v.balance_cents,
         v.paid, v.overdue, v.currency
  from public.money_invoice_v1 v
  where v.job_id is not null and v.status <> 'void';

revoke all on public.money_invoice_v1, public.money_job_invoice_v1 from public, anon, authenticated, service_role;
grant select on public.money_invoice_v1, public.money_job_invoice_v1 to authenticated, service_role;
