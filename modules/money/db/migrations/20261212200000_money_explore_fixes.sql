-- money: fixes from the exploratory pass 2026-12-12 (oversight/AUDIT_LOG.md), tests in
-- db/tests/explore_fixes.sql.
--
-- E2: Dana changed a draft's labour line from qty 101.75 to 2.75; the amount followed, the text
--     still said "Labour, 101.75 h", and invoice 2326 printed both. Now, when a labour line's
--     quantity changes and its text is still the one the draft wrote ("Labour, <old qty> h"), the
--     text follows: "Labour, 2.75 h". Text the office typed themselves is kept as typed.
-- E14: Money settings with a next invoice number already used (2300) said "Saved." and stored
--     2300, but the next approval gave 2327. Now the database never stores a used next number:
--     it moves to the first free one at or after it (the one the next approval gives), and the
--     screen says so. Our side too (the approval's own "move past this number" included).
-- Add-only: one new function; the two rule functions are replaced with the same names.

-- "Labour, 3.5 h": hours to 2 decimals, no trailing zeros (as money_draft_from_job writes it).
create function public.money_labour_words(hours numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select 'Labour, ' || trim_scale(round(hours, 2)) || ' h'
$$;

revoke execute on function public.money_labour_words(numeric) from public, anon;
grant execute on function public.money_labour_words(numeric) to authenticated, service_role;

create or replace function public.money_settings_rules()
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
  -- E14: never a number already given in this business (a void one included).
  if new.next_invoice_number is not null and new.next_invoice_number > 0 then
    while exists (select 1 from public.money_invoices i
                  where i.client_id = coalesce(new.client_id, public.foundation_current_client_id())
                    and i.number = new.next_invoice_number) loop
      new.next_invoice_number := new.next_invoice_number + 1;
    end loop;
  end if;
  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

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
  if new.unit_price_cents is null or new.unit_price_cents < 0 then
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
