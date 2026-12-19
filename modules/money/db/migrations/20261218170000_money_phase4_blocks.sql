-- money: three blocks from the Phase 4 click-through (oversight/AUDIT_LOG.md X1 to X3; Derek
-- 2026-12-18, docs/DECISIONS.md). Each is its own trigger, so the existing row rules stay as they
-- are. Words approved by Derek 2026-12-18.
--
--   X1  An invoice with a payment on it can't be voided, by anyone (the app or our side):
--       "This invoice has a payment on it, so it can't be voided." Before: Invoice 2325 (paid)
--       voided, and its job offered Make invoice again.
--   X2  The office can't set the next invoice number at or below the highest number used in the
--       business (a void one counts): "Invoice numbers already go up to N. Choose a number above N."
--       App inserts and updates only; our side (the seed) isn't checked. Fires before money_rules
--       (trigger names in order), so E14's move-forward never turns a used number into an
--       accepted one.
--   X3  A payment can't be dated after the shop's today (foundation_client_today), by anyone:
--       "The payment date can't be in the future." Before: 2026-12-30 was saved. Fires after
--       money_rules, so a payment on a draft or a void invoice is still told that first.

-- X1 ---------------------------------------------------------------------------------------------
create function public.money_void_paid_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'void' and old.status <> 'void'
     and exists (select 1 from public.money_payments p where p.invoice_id = new.id) then
    raise exception 'This invoice has a payment on it, so it can''t be voided.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.money_void_paid_rules() from public, anon, authenticated, service_role;

create trigger money_rules_void_paid before update on public.money_invoices
  for each row execute function public.money_void_paid_rules();

-- X2 ---------------------------------------------------------------------------------------------
-- The highest invoice number the caller's own business has used (void ones count). Security
-- definer so it counts every invoice, not only the rows the caller may read; it never takes
-- another business's id.
create function public.money_highest_number()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select max(i.number) from public.money_invoices i where i.client_id = public.foundation_current_client_id()
$$;
revoke execute on function public.money_highest_number() from public, anon, service_role;
grant execute on function public.money_highest_number() to authenticated;

create function public.money_next_number_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  top integer;
begin
  if current_user not in ('anon', 'authenticated') then
    return new;                                   -- our side (the seed) isn't checked
  end if;
  -- The office rule (and a person) first, as in money_rules, which fires after this one.
  perform public.money_require_office();
  if new.next_invoice_number is null
     or (tg_op = 'UPDATE' and new.next_invoice_number is not distinct from old.next_invoice_number) then
    return new;
  end if;
  top := public.money_highest_number();
  if top is not null and new.next_invoice_number <= top then
    raise exception 'Invoice numbers already go up to %. Choose a number above %.', top, top using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.money_next_number_rules() from public, anon, authenticated, service_role;

-- "money_next_number" sorts before "money_rules": this check sees the number as typed.
create trigger money_next_number before insert or update on public.money_settings
  for each row execute function public.money_next_number_rules();

-- X3 ---------------------------------------------------------------------------------------------
create function public.money_payment_day_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.paid_on > public.foundation_client_today(new.client_id) then
    raise exception 'The payment date can''t be in the future.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.money_payment_day_rules() from public, anon, authenticated, service_role;

-- "money_rules_payment_day" sorts after "money_rules": status and amount refusals come first.
create trigger money_rules_payment_day before insert or update on public.money_payments
  for each row execute function public.money_payment_day_rules();
