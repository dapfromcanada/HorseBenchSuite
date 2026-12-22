-- money: billing in steps (Phase 5 slice 5.6, approved by Derek 2026-12-22; SPEC "Slice 5.6: billing";
-- oversight/SPEC_DRAFT_5_6_billing.md). Tests: db/tests/billing_steps.sql.
--
-- 1. money_settings.default_markup_percent (blank: the office types it each time).
-- 2. money_invoices: kind ('job', 'deposit', 'progress'; every existing invoice is 'job'), percent,
--    sequence (progress 1, 2, 3 per job), note. "One invoice per job" now counts 'job' invoices only:
--    the job's 'job' invoice is its final invoice. One deposit per job.
-- 3. money_invoice_lines: kinds 'quoted', 'change_order', 'outside', 'less_billed' (points at the
--    earlier invoice; the only line below 0). Those lines are worked out, never typed or changed.
-- 4. money_outside_billing (how an outside work order is billed: at cost, markup %, customer pays;
--    `billing`) and money_outside_costs (its actual cost; `billing` and `see_cost`). The cost has its
--    own table so a person without `see_cost` never reads it, as jobs' work_order_vendor_costs.
-- 5. Functions: money_draft_deposit, money_draft_progress, money_set_outside_billing,
--    money_set_outside_cost; money_draft_from_job makes the final invoice for a job from a quote; the
--    line functions refuse worked-out lines and deposit or progress invoices.
-- 6. Rules on approve and void: a final can't subtract a void invoice; an invoice an approved final
--    subtracts can't be voided first.
-- 7. Views: money_job_billing_v1, money_quoted_vs_actual_v1; money_invoice_v1 gains kind, percent,
--    sequence, note (at the end); money_job_invoice_v1 shows the 'job' invoice only.
-- 8. Version 0.6.0.
--
-- A job with no quote bills exactly as today.

-- ---------------------------------------------------------------------------------------------
-- 1. Settings
-- ---------------------------------------------------------------------------------------------

alter table public.money_settings add column default_markup_percent numeric(5,2);
alter table public.money_settings add constraint money_settings_default_markup
  check (default_markup_percent is null or default_markup_percent >= 0);

-- "money_rules_markup" sorts after "money_rules": the office check comes first.
create function public.money_markup_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.default_markup_percent is not null and new.default_markup_percent < 0 then
    raise exception 'The markup can''t be less than 0.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.money_markup_rules() from public, anon, authenticated, service_role;

create trigger money_rules_markup before insert or update on public.money_settings
  for each row execute function public.money_markup_rules();

-- ---------------------------------------------------------------------------------------------
-- 2. Invoices: kind, percent, sequence, note
-- ---------------------------------------------------------------------------------------------

alter table public.money_invoices add column kind text not null default 'job';
alter table public.money_invoices add column percent numeric(5,2);
alter table public.money_invoices add column sequence integer;
alter table public.money_invoices add column note text;
alter table public.money_invoices add constraint money_invoices_kind check (kind in ('job', 'deposit', 'progress'));
alter table public.money_invoices add constraint money_invoices_percent
  check (percent is null or (kind in ('deposit', 'progress') and percent > 0 and percent <= 100));
alter table public.money_invoices add constraint money_invoices_sequence
  check ((kind = 'progress') = (sequence is not null) and (sequence is null or sequence > 0));
alter table public.money_invoices add constraint money_invoices_steps_job
  check (kind = 'job' or job_id is not null);

-- One 'job' (final) invoice that isn't void per job; one deposit; progress numbers once per job.
create unique index money_invoices_one_final_per_job on public.money_invoices (job_id)
  where status <> 'void' and kind = 'job';
drop index public.money_invoices_one_per_job;
create unique index money_invoices_one_deposit_per_job on public.money_invoices (job_id)
  where status <> 'void' and kind = 'deposit';
create unique index money_invoices_progress_sequence on public.money_invoices (job_id, sequence)
  where kind = 'progress';

-- ---------------------------------------------------------------------------------------------
-- 3. Lines: the new kinds
-- ---------------------------------------------------------------------------------------------

alter table public.money_invoice_lines add column billed_invoice_id uuid references public.money_invoices (id);
alter table public.money_invoice_lines drop constraint money_invoice_lines_kind;
alter table public.money_invoice_lines add constraint money_invoice_lines_kind
  check (kind in ('labour', 'part', 'other', 'quoted', 'change_order', 'outside', 'less_billed'));
alter table public.money_invoice_lines drop constraint money_invoice_lines_price;
alter table public.money_invoice_lines add constraint money_invoice_lines_price
  check (unit_price_cents >= 0 or kind = 'less_billed');
alter table public.money_invoice_lines add constraint money_invoice_lines_less_billed
  check ((kind = 'less_billed') = (billed_invoice_id is not null)
         and (kind <> 'less_billed' or unit_price_cents <= 0));
create index money_invoice_lines_billed_idx on public.money_invoice_lines (billed_invoice_id);

-- The same as 20261212200000_money_explore_fixes.sql, except that a 'less_billed' line may be below 0.
create or replace function public.money_invoice_lines_rules()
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
  if new.unit_price_cents is null or (new.unit_price_cents < 0 and new.kind <> 'less_billed') then
    raise exception 'A price can''t be below 0.' using errcode = '23514';
  end if;
  -- E2: the draft's own labour text follows a changed quantity; typed text is kept.
  if tg_op = 'UPDATE' and new.kind = 'labour' and old.kind = 'labour'
     and new.qty is distinct from old.qty
     and new.description = old.description
     and old.description = public.money_labour_words(old.qty) then
    new.description := public.money_labour_words(new.qty);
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

-- ---------------------------------------------------------------------------------------------
-- 4. Outside work orders: how they're billed, and their actual cost
-- ---------------------------------------------------------------------------------------------

create table public.money_outside_billing (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null references public.clients (id),
  work_order_id  uuid not null references public.work_orders (id) on delete cascade,
  how            text not null,
  markup_percent numeric(5,2),
  updated_by     uuid references public.users (id),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint money_outside_billing_one unique (work_order_id),
  constraint money_outside_billing_how check (how in ('at_cost', 'markup', 'customer_pays')),
  constraint money_outside_billing_markup check ((how = 'markup' and markup_percent >= 0)
                                                 or (how <> 'markup' and markup_percent is null))
);
create index money_outside_billing_client_idx on public.money_outside_billing (client_id);

create table public.money_outside_costs (
  id                uuid primary key default gen_random_uuid(),
  client_id         uuid not null references public.clients (id),
  work_order_id     uuid not null references public.work_orders (id) on delete cascade,
  actual_cost_cents integer not null,
  updated_by        uuid references public.users (id),
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint money_outside_costs_one unique (work_order_id),
  constraint money_outside_costs_cost check (actual_cost_cents >= 0)
);
create index money_outside_costs_client_idx on public.money_outside_costs (client_id);

select public.foundation_protect_table('public.money_outside_billing');
select public.foundation_protect_table('public.money_outside_costs');

-- Restrictive, on top of foundation's own-business rules: billing; the cost also needs see_cost.
create policy money_billing_only on public.money_outside_billing as restrictive for all to anon, authenticated
  using ((select public.foundation_caller_can('billing')))
  with check ((select public.foundation_caller_can('billing')));
create policy money_billing_and_cost on public.money_outside_costs as restrictive for all to anon, authenticated
  using ((select public.foundation_caller_can('billing')) and (select public.foundation_caller_can('see_cost')))
  with check ((select public.foundation_caller_can('billing')) and (select public.foundation_caller_can('see_cost')));

-- The work order, for both tables: this business's (jobs' words) and outside.
create function public.money_check_outside_work_order(work_order_id uuid, client uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  w record;
begin
  select x.client_id, x.kind into w from public.work_orders x where x.id = money_check_outside_work_order.work_order_id;
  if not found or w.client_id is distinct from client then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if w.kind is distinct from 'outside' then
    raise exception 'Only outside work orders have a vendor.' using errcode = '23514';
  end if;
end
$$;
revoke execute on function public.money_check_outside_work_order(uuid, uuid) from public, anon, authenticated, service_role;

-- Only through the functions (app users); for everyone (the seed too): an outside work order of this
-- business, one of the three choices, a markup with its percent.
create function public.money_outside_billing_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Change outside billing on the work order page.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  perform public.money_check_outside_work_order(new.work_order_id, new.client_id);
  if new.how is null or new.how not in ('at_cost', 'markup', 'customer_pays') then
    raise exception 'Pick how to bill it.' using errcode = '23514';
  end if;
  if new.how = 'markup' then
    if new.markup_percent is null then
      raise exception 'Enter the markup percent.' using errcode = '23514';
    end if;
    if new.markup_percent < 0 then
      raise exception 'The markup can''t be less than 0.' using errcode = '23514';
    end if;
  else
    new.markup_percent := null;
  end if;
  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;
revoke execute on function public.money_outside_billing_rules() from public, anon, authenticated, service_role;

create function public.money_outside_costs_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Change outside billing on the work order page.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  perform public.money_check_outside_work_order(new.work_order_id, new.client_id);
  if new.actual_cost_cents is null or new.actual_cost_cents < 0 then
    raise exception 'The cost can''t be less than 0.' using errcode = '23514';
  end if;
  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;
revoke execute on function public.money_outside_costs_rules() from public, anon, authenticated, service_role;

create trigger money_rules before insert or update or delete on public.money_outside_billing
  for each row execute function public.money_outside_billing_rules();
create trigger money_rules before insert or update or delete on public.money_outside_costs
  for each row execute function public.money_outside_costs_rules();
create trigger foundation_audit after insert or update or delete on public.money_outside_billing
  for each row execute function public.foundation_audit();
create trigger foundation_audit after insert or update or delete on public.money_outside_costs
  for each row execute function public.foundation_audit();

-- How to bill an outside work order: `billing`, a person. Markup percent only with 'markup'.
create function public.money_set_outside_billing(work_order_id uuid, how text, markup_percent numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.money_office_client();
begin
  insert into public.money_outside_billing (client_id, work_order_id, how, markup_percent, updated_by)
  values (me, money_set_outside_billing.work_order_id, money_set_outside_billing.how,
          money_set_outside_billing.markup_percent, auth.uid())
  on conflict on constraint money_outside_billing_one do update
    set how = excluded.how, markup_percent = excluded.markup_percent, updated_by = excluded.updated_by
    where public.money_outside_billing.client_id = me;
end
$$;

-- Its actual cost (blank: back to the vendor's quoted cost): `billing`, `see_cost`, a person.
create function public.money_set_outside_cost(work_order_id uuid, actual_cost_cents integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.money_office_client();
begin
  if not public.foundation_caller_can('see_cost') then
    raise exception 'You can''t see costs. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  if money_set_outside_cost.actual_cost_cents is null then
    perform public.money_check_outside_work_order(money_set_outside_cost.work_order_id, me);
    delete from public.money_outside_costs c where c.work_order_id = money_set_outside_cost.work_order_id and c.client_id = me;
    return;
  end if;
  insert into public.money_outside_costs (client_id, work_order_id, actual_cost_cents, updated_by)
  values (me, money_set_outside_cost.work_order_id, money_set_outside_cost.actual_cost_cents, auth.uid())
  on conflict on constraint money_outside_costs_one do update
    set actual_cost_cents = excluded.actual_cost_cents, updated_by = excluded.updated_by
    where public.money_outside_costs.client_id = me;
end
$$;

revoke execute on function public.money_set_outside_billing(uuid, text, numeric) from public, anon, service_role;
revoke execute on function public.money_set_outside_cost(uuid, integer) from public, anon, service_role;
grant execute on function public.money_set_outside_billing(uuid, text, numeric) to authenticated;
grant execute on function public.money_set_outside_cost(uuid, integer) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. Deposit and progress invoices
-- ---------------------------------------------------------------------------------------------

-- The agreed total of a job's quote, before tax: the quote plus its accepted change orders (set
-- price). Time and materials: the estimate plus accepted change orders (null with no estimate).
create function public.money_quote_agreed(q public.money_quotes)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select case when q.style = 'time_and_materials' and q.estimate_cents is null then null
              else (case when q.style = 'time_and_materials' then q.estimate_cents else q.total_cents end)
                   + coalesce((select sum(o.total_cents) from public.money_change_orders o
                               where o.job_id = q.job_id and o.status = 'accepted'), 0) end
$$;
revoke execute on function public.money_quote_agreed(public.money_quotes) from public, anon, authenticated, service_role;

-- A draft deposit or progress invoice on a job made from a quote: `billing`, a person. By amount
-- (cents) or by percent of the agreed total before tax (rounded half up, stored). Returns its id.
create function public.money_draft_step(job_id uuid, kind text, amount_cents integer, percent numeric, note text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me     uuid := public.money_office_client();
  s      public.money_settings;
  j      record;
  q      public.money_quotes;
  inv    public.money_invoices;
  base   bigint;
  amount bigint;
  steps  bigint;
  seq    integer;
  made   uuid;
  words  text;
begin
  select * into s from public.money_settings x where x.client_id = me;
  if not public.money_settings_can_draft(s, public.money_tax_registered(me)) then
    raise exception 'Set up your labour rate and taxes first.' using errcode = '23514';
  end if;
  if not exists (select 1 from public.jobs x where x.id = money_draft_step.job_id and x.client_id = me) then
    raise exception 'That job isn''t in this business.' using errcode = '42501';
  end if;
  select v.id, v.number, v.customer_id, v.status into j from public.jobs_job_v1 v where v.id = money_draft_step.job_id;

  -- Locked: two steps at once on one job take turns.
  select * into q from public.money_quotes x where x.job_id = j.id and x.client_id = me for update;
  if not found then
    raise exception 'Job % has no quote, so it can''t have a deposit or progress invoice.', j.number using errcode = '23514';
  end if;
  if j.status = 'cancelled' then
    raise exception 'Job % is cancelled.', j.number using errcode = '23514';
  end if;
  if exists (select 1 from public.money_invoices i where i.job_id = j.id and i.kind = 'job' and i.status <> 'void') then
    raise exception 'Job % already has its final invoice.', j.number using errcode = '23514';
  end if;
  if money_draft_step.kind = 'deposit' then
    select * into inv from public.money_invoices i where i.job_id = j.id and i.kind = 'deposit' and i.status <> 'void';
    if found then
      if inv.status = 'draft' then
        raise exception 'Job % already has a draft deposit invoice.', j.number using errcode = '23505';
      end if;
      raise exception 'Job % already has deposit invoice %.', j.number, inv.number using errcode = '23505';
    end if;
  end if;

  base := public.money_quote_agreed(q);
  if money_draft_step.amount_cents is not null and money_draft_step.percent is not null then
    raise exception 'Enter an amount or a percent, not both.' using errcode = '23514';
  end if;
  if money_draft_step.percent is not null then
    if money_draft_step.percent < 0.01 or money_draft_step.percent > 100 then
      raise exception 'Enter a percent from 0.01 to 100.' using errcode = '23514';
    end if;
    if coalesce(base, 0) <= 0 then
      raise exception 'This quote has no estimate. Enter an amount instead.' using errcode = '23514';
    end if;
    amount := round(base * round(money_draft_step.percent, 2) / 100);
  else
    amount := money_draft_step.amount_cents;
  end if;
  if amount is null or amount <= 0 then
    if money_draft_step.kind = 'deposit' then
      raise exception 'Enter more than 0. For no deposit, don''t make one.' using errcode = '23514';
    end if;
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;

  -- Set price: deposits and progress invoices together (drafts too) never past the agreed total.
  if q.style <> 'time_and_materials' then
    select coalesce(sum(i.subtotal_cents), 0) into steps from public.money_invoices i
    where i.job_id = j.id and i.kind in ('deposit', 'progress') and i.status <> 'void';
    if steps + amount > base then
      raise exception 'That would bill % more than the agreed %.',
        public.money_dollars(steps + amount - base), public.money_dollars(base) using errcode = '23514';
    end if;
  end if;

  if money_draft_step.kind = 'progress' then
    select coalesce(max(i.sequence), 0) + 1 into seq from public.money_invoices i
    where i.job_id = j.id and i.kind = 'progress';
    words := 'Progress ' || seq;
  else
    words := 'Deposit';
  end if;
  if money_draft_step.percent is not null then
    words := words || ', ' || trim_scale(round(money_draft_step.percent, 2)) || '% of ' || public.money_dollars(base);
  end if;

  begin
    insert into public.money_invoices (client_id, job_id, customer_id, created_by, kind, percent, sequence, note)
    values (me, j.id, j.customer_id, auth.uid(), money_draft_step.kind, round(money_draft_step.percent, 2), seq,
            nullif(btrim(coalesce(money_draft_step.note, '')), ''))
    returning id into made;
  exception when unique_violation then
    raise exception 'Job % already has a draft deposit invoice.', j.number using errcode = '23505';
  end;
  insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
  values (me, made, 'quoted', words, 1, amount, 1);
  return made;
end
$$;
revoke execute on function public.money_draft_step(uuid, text, integer, numeric, text) from public, anon, authenticated, service_role;

create function public.money_draft_deposit(job_id uuid, amount_cents integer, percent numeric, note text)
returns uuid
language sql
security definer
set search_path = ''
as $$
  select public.money_draft_step(job_id, 'deposit', amount_cents, percent, note)
$$;

create function public.money_draft_progress(job_id uuid, amount_cents integer, percent numeric, note text)
returns uuid
language sql
security definer
set search_path = ''
as $$
  select public.money_draft_step(job_id, 'progress', amount_cents, percent, note)
$$;

revoke execute on function public.money_draft_deposit(uuid, integer, numeric, text) from public, anon, service_role;
revoke execute on function public.money_draft_progress(uuid, integer, numeric, text) from public, anon, service_role;
grant execute on function public.money_draft_deposit(uuid, integer, numeric, text) to authenticated;
grant execute on function public.money_draft_progress(uuid, integer, numeric, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. The final invoice (money_draft_from_job)
-- ---------------------------------------------------------------------------------------------

-- The same as 20261219120000_money_job_words.sql for a job with no quote, except that only 'job'
-- invoices count as "already has invoice N". A job from a quote gets its final invoice:
--   set price (one line, full): the quote's total and each accepted change order, as lines;
--   time and materials: labour at the quote's rate, parts used, each outside work order as chosen;
--   then one "Less" line per approved deposit or progress invoice, at its amount before tax.
create or replace function public.money_draft_from_job(job_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me     uuid := public.money_office_client();
  s      public.money_settings;
  j      record;
  q      public.money_quotes;
  inv    public.money_invoices;
  made   uuid;
  pos    integer := 0;
  p      record;
  o      record;
  w      record;
  b      public.money_outside_billing;
  cost   bigint;
  amt    bigint;
  total  bigint := 0;
  billed bigint;
  rate   integer;
begin
  select * into s from public.money_settings x where x.client_id = me;
  if not public.money_settings_can_draft(s, public.money_tax_registered(me)) then
    raise exception 'Set up your labour rate and taxes first.' using errcode = '23514';
  end if;

  if not exists (select 1 from public.jobs x where x.id = money_draft_from_job.job_id and x.client_id = me) then
    raise exception 'That job isn''t in this business.' using errcode = '42501';
  end if;
  select v.id, v.number, v.customer_id, v.status, v.labour_minutes, v.quote_id into j
  from public.jobs_job_v1 v where v.id = money_draft_from_job.job_id;
  if j.status <> 'done' then
    raise exception 'Job % isn''t done yet.', j.number using errcode = '23514';
  end if;

  select * into inv from public.money_invoices i
  where i.job_id = j.id and i.client_id = me and i.status <> 'void' and i.kind = 'job';
  if found then
    if inv.status = 'draft' then
      raise exception 'Job % already has a draft invoice.', j.number using errcode = '23505';
    end if;
    raise exception 'Job % already has invoice %.', j.number, inv.number using errcode = '23505';
  end if;

  if j.quote_id is not null then
    select * into q from public.money_quotes x where x.id = j.quote_id and x.client_id = me for update;
  end if;
  if q.id is not null then
    -- The final waits until no deposit or progress draft is open.
    select i.kind, i.sequence into o from public.money_invoices i
    where i.job_id = j.id and i.kind in ('deposit', 'progress') and i.status = 'draft'
    order by i.kind, i.sequence limit 1;
    if found then
      if o.kind = 'deposit' then
        raise exception 'Deposit invoice draft for job % is still open. Approve or delete it first.', j.number using errcode = '23514';
      end if;
      raise exception 'Progress invoice % draft for job % is still open. Approve or delete it first.', o.sequence, j.number
        using errcode = '23514';
    end if;
  end if;

  begin
    insert into public.money_invoices (client_id, job_id, customer_id, created_by)
    values (me, j.id, j.customer_id, auth.uid())
    returning id into made;
  exception when unique_violation then
    -- Two drafts at once for one job: the second is refused, as above.
    raise exception 'Job % already has a draft invoice.', j.number using errcode = '23505';
  end;

  if q.id is null or q.style = 'time_and_materials' then
    -- Labour: "Labour, 3.5 h", qty = minutes / 60 (hours), at the shop's rate (no quote) or the
    -- quote's hourly rate (time and materials).
    rate := case when q.id is null then s.labour_rate_cents_per_h else coalesce(q.hourly_rate_cents, s.labour_rate_cents_per_h) end;
    if coalesce(j.labour_minutes, 0) > 0 then
      pos := pos + 1;
      insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
      values (me, made, 'labour', 'Labour, ' || trim_scale(round(j.labour_minutes / 60.0, 2)) || ' h',
              j.labour_minutes / 60.0, rate, pos);
      total := total + public.money_line_amount(j.labour_minutes / 60.0, rate);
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
        total := total + public.money_line_amount(p.qty_used, p.price_cents);
      end loop;
    end if;

    if q.id is not null then
      -- Each outside work order, as the office chose (no hidden defaults).
      for w in
        select x.id, x.number, x.title from public.work_order_v1 x
        where x.job_id = j.id and x.kind = 'outside' and x.status <> 'cancelled'
        order by x.number
      loop
        select * into b from public.money_outside_billing x where x.work_order_id = w.id;
        if not found then
          raise exception 'Choose how to bill outside work order %: %.', w.number, w.title using errcode = '23514';
        end if;
        continue when b.how = 'customer_pays';
        cost := coalesce((select c.actual_cost_cents from public.money_outside_costs c where c.work_order_id = w.id),
                         (select v.cost_cents from public.work_order_vendor_costs v where v.work_order_id = w.id));
        if cost is null then
          raise exception 'Enter the actual cost of outside work order %: %.', w.number, w.title using errcode = '23514';
        end if;
        pos := pos + 1;
        if b.how = 'markup' then
          amt := round(cost * (100 + b.markup_percent) / 100);
          insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
          values (me, made, 'outside', w.title || ' (outside), cost ' || public.money_dollars(cost) || ' + '
                                       || trim_scale(b.markup_percent) || '%', 1, amt, pos);
        else
          amt := cost;
          insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
          values (me, made, 'outside', w.title || ' (outside)', 1, amt, pos);
        end if;
        total := total + amt;
      end loop;
    end if;
  else
    -- Set price: the quote, then each accepted change order.
    pos := pos + 1;
    insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
    values (me, made, 'quoted',
            public.money_quote_label(q.number) || coalesce(': ' || nullif(btrim(q.title), ''), ''), 1, q.total_cents, pos);
    total := total + q.total_cents;
    for o in
      select x.number, x.title, x.total_cents from public.money_change_orders x
      where x.job_id = j.id and x.status = 'accepted' order by x.number
    loop
      pos := pos + 1;
      insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
      values (me, made, 'change_order',
              public.money_change_order_label(o.number) || coalesce(': ' || nullif(btrim(o.title), ''), ''), 1, o.total_cents, pos);
      total := total + o.total_cents;
    end loop;
  end if;

  if q.id is not null then
    -- What was already billed: approved deposit and progress invoices, before tax.
    select coalesce(sum(i.subtotal_cents), 0) into billed from public.money_invoices i
    where i.job_id = j.id and i.kind in ('deposit', 'progress') and i.status = 'approved';
    if total - billed < 0 then
      raise exception 'Earlier invoices already bill more than this job''s total. Void one first.' using errcode = '23514';
    end if;
    for o in
      select i.id, i.kind, i.number, i.subtotal_cents from public.money_invoices i
      where i.job_id = j.id and i.kind in ('deposit', 'progress') and i.status = 'approved'
      order by i.kind, i.sequence, i.number
    loop
      pos := pos + 1;
      insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents,
                                              billed_invoice_id, position)
      values (me, made, 'less_billed', 'Less ' || o.kind || ' invoice ' || o.number, 1, -o.subtotal_cents, o.id, pos);
    end loop;
  end if;

  return made;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 7. The line functions: deposit and progress invoices, and worked-out lines, can't be changed
-- ---------------------------------------------------------------------------------------------

create function public.money_check_line_change(inv public.money_invoices, line_kind text)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if inv.kind <> 'job' then
    raise exception 'A deposit or progress invoice can''t be changed. Delete it and make a new one.' using errcode = '23514';
  end if;
  if coalesce(line_kind, 'other') not in ('labour', 'part', 'other') then
    raise exception 'This line is worked out for you. To change it, delete the draft and make it again.' using errcode = '23514';
  end if;
end
$$;
revoke execute on function public.money_check_line_change(public.money_invoices, text) from public, anon, authenticated, service_role;

-- The same as 20261209700000_money_phase3.sql, with money_check_line_change.
create or replace function public.money_add_line(invoice_id uuid, kind text, description text, qty numeric,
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
  perform public.money_check_line_change(inv, money_add_line.kind);
  insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, part_number)
  values (inv.client_id, inv.id, coalesce(money_add_line.kind, 'other'), money_add_line.description,
          money_add_line.qty, money_add_line.unit_price_cents, money_add_line.part_number)
  returning id into made;
  return made;
end
$$;

create or replace function public.money_change_line(line_id uuid, kind text, description text, qty numeric,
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
  perform public.money_check_line_change(inv, ln.kind);
  perform public.money_check_line_change(inv, coalesce(money_change_line.kind, ln.kind));
  update public.money_invoice_lines l
  set kind = coalesce(money_change_line.kind, l.kind), description = money_change_line.description,
      qty = money_change_line.qty, unit_price_cents = money_change_line.unit_price_cents,
      part_number = money_change_line.part_number
  where l.id = ln.id;
end
$$;

create or replace function public.money_remove_line(line_id uuid)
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
  perform public.money_check_line_change(inv, ln.kind);
  delete from public.money_invoice_lines l where l.id = ln.id;
end
$$;

-- ---------------------------------------------------------------------------------------------
-- 8. Approve and void with steps
-- ---------------------------------------------------------------------------------------------

-- Everyone (our side too). "money_rules_steps" sorts after "money_rules".
--   * kind, percent, sequence and note never change once the invoice is made;
--   * a final can't be approved while one of its Less lines points at an invoice that isn't approved;
--   * a deposit or progress invoice that an approved final subtracts can't be voided first.
create function public.money_steps_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  n integer;
begin
  if (new.kind, new.percent, new.sequence, new.note) is distinct from (old.kind, old.percent, old.sequence, old.note) then
    if old.status <> 'draft' then
      raise exception 'An approved invoice can''t be changed. Void it and make a new one.' using errcode = '23514';
    end if;
    raise exception 'A deposit or progress invoice can''t be changed. Delete it and make a new one.' using errcode = '23514';
  end if;
  if old.status = 'draft' and new.status = 'approved' and new.kind = 'job' then
    select e.number into n from public.money_invoice_lines l
    join public.money_invoices e on e.id = l.billed_invoice_id
    where l.invoice_id = new.id and l.kind = 'less_billed' and e.status <> 'approved'
    order by e.number limit 1;
    if found then
      raise exception 'Invoice % was voided. Delete this draft and make it again.', n using errcode = '23514';
    end if;
  end if;
  if old.status = 'approved' and new.status = 'void' and new.kind in ('deposit', 'progress') then
    select f.number into n from public.money_invoice_lines l
    join public.money_invoices f on f.id = l.invoice_id
    where l.billed_invoice_id = new.id and l.kind = 'less_billed' and f.status = 'approved'
    order by f.number limit 1;
    if found then
      raise exception 'Invoice % subtracts this one. Void invoice % first.', n, n using errcode = '23514';
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.money_steps_rules() from public, anon, authenticated, service_role;

create trigger money_rules_steps before update on public.money_invoices
  for each row execute function public.money_steps_rules();

-- ---------------------------------------------------------------------------------------------
-- 9. Views
-- ---------------------------------------------------------------------------------------------

-- The same as 20261209700000_money_phase3.sql, with kind, percent, sequence, note and is_final (a 'job'
-- invoice on a job made from a quote: the Final badge) at the end.
create or replace view public.money_invoice_v1 with (security_invoker = true) as
  select i.id, i.number, i.status, i.job_id, j.number as job_number,
         i.customer_id, c.name as customer_name,
         i.issued_on, i.due_on, i.tax_name, i.tax_rate_percent,
         i.subtotal_cents, i.tax_cents, i.total_cents, i.currency,
         coalesce(p.paid_cents, 0)::integer as paid_cents,
         case when i.status = 'approved' then i.total_cents - coalesce(p.paid_cents, 0) else 0 end::integer as balance_cents,
         i.status = 'approved' and i.total_cents - coalesce(p.paid_cents, 0) = 0 as paid,
         i.status = 'approved' and i.total_cents - coalesce(p.paid_cents, 0) > 0
           and i.due_on < public.foundation_client_today(i.client_id) as overdue,
         i.approved_by, i.approved_at, i.void_reason, i.voided_at, i.created_at,
         i.kind, i.percent, i.sequence, i.note,
         i.kind = 'job' and j.quote_id is not null as is_final
  from public.money_invoices i
  left join public.jobs_job_v1 j on j.id = i.job_id
  left join public.customers_customer_v1 c on c.id = i.customer_id
  left join (select x.invoice_id, sum(x.amount_cents) as paid_cents
             from public.money_payments x group by x.invoice_id) p on p.invoice_id = i.id;

-- Per job: its 'job' (final) invoice that isn't void, if any (no row = "Make invoice"). Deposits
-- and progress invoices are in money_job_billing_v1.
create or replace view public.money_job_invoice_v1 with (security_invoker = true) as
  select v.job_id, v.id as invoice_id, v.number, v.status, v.total_cents, v.balance_cents,
         v.paid, v.overdue, v.currency
  from public.money_invoice_v1 v
  where v.job_id is not null and v.status <> 'void' and v.kind = 'job';

-- One row per job made from a quote, for people with `billing`. Billed = the approved deposit,
-- progress and final invoices, before tax. A person may bill without `quotes`, so the rows come
-- from a function that runs as its owner and checks the business and `billing` itself; the view
-- runs as the caller (foundation's view sweep).
create function public.money_job_billing_rows()
returns table (job_id uuid, quote_id uuid, quote_label text, style text, set_price boolean, agreed_cents integer,
               estimate_cents integer, billed_cents integer, left_cents integer, deposit_invoice_id uuid,
               deposit_number integer, deposit_status text, progress_count integer, final_invoice_id uuid,
               final_number integer, final_status text, final_made boolean, open_draft text, job_status text,
               can_add_steps boolean, warning text, words text, currency text)
language sql
stable
security definer
set search_path = ''
as $$
  select q.job_id, q.id as quote_id, public.money_quote_label(q.number) as quote_label, q.style,
         q.style <> 'time_and_materials' as set_price,
         case when q.style <> 'time_and_materials' then x.agreed end::integer as agreed_cents,
         case when q.style = 'time_and_materials' then x.agreed end::integer as estimate_cents,
         x.billed::integer as billed_cents,
         case when q.style <> 'time_and_materials' then x.agreed - x.billed end::integer as left_cents,
         dep.id as deposit_invoice_id, dep.number as deposit_number, dep.status as deposit_status,
         x.progress_count::integer as progress_count,
         fin.id as final_invoice_id, fin.number as final_number, fin.status as final_status,
         fin.id is not null as final_made,
         x.open_draft,
         j.status as job_status,
         j.status <> 'cancelled' and fin.id is null as can_add_steps,
         case when q.style = 'time_and_materials' and x.agreed is not null and x.billed > x.agreed
              then 'Billed so far is past the ' || public.money_dollars(x.agreed) || ' estimate.' end as warning,
         case when q.style <> 'time_and_materials'
              then 'Agreed ' || public.money_dollars(x.agreed) || ' · Billed ' || public.money_dollars(x.billed)
                   || ' · Left ' || public.money_dollars(x.agreed - x.billed)
              else coalesce('Estimate ' || public.money_dollars(x.agreed) || ' · ', '') || 'Billed ' || public.money_dollars(x.billed)
         end as words,
         q.currency
  from public.money_quotes q
  join public.jobs_job_v1 j on j.id = q.job_id
  cross join lateral (
    select case when q.style = 'time_and_materials' and q.estimate_cents is null then null
                else (case when q.style = 'time_and_materials' then q.estimate_cents else q.total_cents end)
                     + coalesce((select sum(o.total_cents) from public.money_change_orders o
                                 where o.job_id = q.job_id and o.status = 'accepted'), 0) end as agreed,
           coalesce((select sum(i.subtotal_cents) from public.money_invoices i
                     where i.job_id = q.job_id and i.status = 'approved'), 0) as billed,
           (select count(*) from public.money_invoices i
            where i.job_id = q.job_id and i.kind = 'progress' and i.status <> 'void') as progress_count,
           (select case when i.kind = 'deposit' then 'deposit' else 'progress ' || i.sequence end
            from public.money_invoices i
            where i.job_id = q.job_id and i.kind in ('deposit', 'progress') and i.status = 'draft'
            order by i.kind, i.sequence limit 1) as open_draft
  ) x
  left join lateral (
    select i.id, i.number, i.status from public.money_invoices i
    where i.job_id = q.job_id and i.kind = 'deposit' and i.status <> 'void' limit 1
  ) dep on true
  left join lateral (
    select i.id, i.number, i.status from public.money_invoices i
    where i.job_id = q.job_id and i.kind = 'job' and i.status <> 'void' limit 1
  ) fin on true
  where q.job_id is not null
    and q.client_id = public.foundation_current_client_id()
    and public.foundation_caller_can('billing')
$$;
revoke execute on function public.money_job_billing_rows() from public, anon;
grant execute on function public.money_job_billing_rows() to authenticated, service_role;

create view public.money_job_billing_v1 with (security_invoker = true) as
  select * from public.money_job_billing_rows();

-- Quoted versus actual, per job made from a quote and kind (labour, material, outside, permit,
-- other), for people with `quotes` (security invoker: money_quotes' read rule). Cost columns are
-- null without `see_cost`. Labour: hours, and dollars at the quote's rate (time and materials),
-- else the quote's labour lines' rate, else the shop's. Material: parts used at sale price (cost too).
-- Outside: the actual vendor cost. Permits: the job's permits. Other: quoted only.
create view public.money_quoted_vs_actual_v1 with (security_invoker = true) as
  with jq as (
    select q.id as quote_id, q.job_id, q.hourly_rate_cents, q.currency, q.client_id,
           j.labour_minutes,
           public.foundation_caller_can('see_cost') as sees_cost
    from public.money_quotes q
    join public.jobs_job_v1 j on j.id = q.job_id
    where q.job_id is not null
  ),
  ql as (
    select jq.job_id, l.kind, sum(l.amount_cents) as cents, sum(l.qty) filter (where l.kind = 'labour') as hours
    from jq
    join public.money_quote_lines l
      on l.quote_id = jq.quote_id
      or l.change_order_id in (select o.id from public.money_change_orders o where o.job_id = jq.job_id and o.status = 'accepted')
    group by jq.job_id, l.kind
  ),
  labour as (
    select jq.job_id,
           coalesce(jq.labour_minutes,
                    (select sum(f.minutes) from public.jobs_field_work_v1 f
                     where f.job_id = jq.job_id and f.kind = 'time' and not coalesce(f.needs_review, false)), 0) / 60.0 as hours,
           coalesce(jq.hourly_rate_cents,
                    (select round(sum(l.amount_cents) / nullif(sum(l.qty), 0)) from ql x
                     join public.money_quote_lines l on l.quote_id = jq.quote_id and l.kind = 'labour'
                     where x.job_id = jq.job_id and x.kind = 'labour'),
                    (select s.labour_rate_cents_per_h from public.money_settings s where s.client_id = jq.client_id)) as rate
    from jq
  ),
  parts as (
    select jq.job_id, sum(ip.qty * ip.price_cents) as sale_cents,
           sum(ip.qty * c.cost_cents) as cost_cents
    from jq
    join public.inventory_job_parts_v1 ip on ip.job_id = jq.job_id and ip.kind = 'use' and not coalesce(ip.needs_review, false)
    left join (select it.id, max(it.cost_cents) as cost_cents from public.inventory_item_v1 it group by it.id) c on c.id = ip.item_id
    group by jq.job_id
  ),
  outside as (
    select jq.job_id,
           sum(coalesce(oc.actual_cost_cents, vc.cost_cents)) as cost_cents
    from jq
    join public.work_order_v1 w on w.job_id = jq.job_id and w.kind = 'outside' and w.status <> 'cancelled'
    left join public.money_outside_costs oc on oc.work_order_id = w.id
    left join public.work_order_vendor_costs vc on vc.work_order_id = w.id
    group by jq.job_id
  ),
  permits as (
    select jq.job_id, sum(p.cost_cents) as cost_cents
    from jq join public.job_permits p on p.job_id = jq.job_id
    group by jq.job_id
  ),
  rows as (
    select jq.job_id, k.kind, k.position, jq.currency, jq.sees_cost,
           coalesce(ql.cents, 0) as quoted_cents,
           case when k.kind = 'labour' then coalesce(ql.hours, 0) end as quoted_hours,
           case k.kind
             when 'labour' then round(lb.hours * lb.rate)
             when 'material' then coalesce(pt.sale_cents, 0)
             when 'outside' then case when jq.sees_cost then coalesce(os.cost_cents, 0) end
             when 'permit' then coalesce(pm.cost_cents, 0)
           end as actual_cents,
           case when k.kind = 'labour' then lb.hours end as actual_hours,
           case when not jq.sees_cost then null
                when k.kind = 'material' then coalesce(pt.cost_cents, 0)
                when k.kind = 'outside' then coalesce(os.cost_cents, 0) end as actual_cost_cents
    from jq
    cross join (values ('labour', 1), ('material', 2), ('outside', 3), ('permit', 4), ('other', 5)) k(kind, position)
    left join ql on ql.job_id = jq.job_id and ql.kind = k.kind
    left join labour lb on lb.job_id = jq.job_id
    left join parts pt on pt.job_id = jq.job_id
    left join outside os on os.job_id = jq.job_id
    left join permits pm on pm.job_id = jq.job_id
  )
  select r.job_id, r.kind, r.position,
         r.quoted_cents::integer as quoted_cents,
         trim_scale(round(r.quoted_hours, 2)) as quoted_hours,
         r.actual_cents::integer as actual_cents,
         trim_scale(round(r.actual_hours, 2)) as actual_hours,
         r.actual_cost_cents::integer as actual_cost_cents,
         (r.actual_cents - r.quoted_cents)::integer as difference_cents,
         r.currency
  from rows r;

revoke all on public.money_job_billing_v1, public.money_quoted_vs_actual_v1 from public, anon, authenticated, service_role;
grant select on public.money_job_billing_v1, public.money_quoted_vs_actual_v1 to authenticated, service_role;

update public.module_versions set version = '0.6.0', updated_at = now() where module = 'money';
