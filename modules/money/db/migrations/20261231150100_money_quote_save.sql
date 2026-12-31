-- money, second exploratory pass 2026-12-31 (words approved by the overseer). Test: db/tests/explore2_quotes.sql.
--
-- #1: saving a quote was two calls, the quote and then its Price line. When the line was refused (a
--     price too big for the database) the empty draft stayed, and "Try again" made another.
--     money_save_quote does both in one step, so a refusal leaves nothing. It runs as the caller:
--     the row rules decide who may, whose customer and site, and that only a draft changes.
--     An amount past 999,999.99 (the part form's limit) is refused with the form's words.
-- #5: a quote's title is at most 120 characters. Only a new or changed title is checked, so an older
--     longer one can still be approved, answered, made into a job or copied.

create function public.money_quote_title_limit()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if char_length(new.title) > 120
     and ((tg_op = 'INSERT' and new.copied_from is null)
          or (tg_op = 'UPDATE' and new.title is distinct from old.title)) then
    raise exception 'Keep the title to 120 characters or fewer.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.money_quote_title_limit() from public, anon, authenticated, service_role;

-- After money_rules (by name), which trims the title and clears copied_from on an app user's own add.
create trigger money_title_limit before insert or update on public.money_quotes
  for each row execute function public.money_quote_title_limit();

-- Adds a draft quote (quote_id null) or changes one, with a one-line quote's Price line. Returns its id.
create function public.money_save_quote(
  quote_id uuid, customer_id uuid, site_id uuid, equipment_id uuid, job_type_id uuid, title text, style text,
  hourly_rate_cents bigint, estimate_cents bigint, good_until date, notes text, price_cents bigint)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  most  constant bigint := 99999999;
  saved uuid;
  line  uuid;
begin
  perform public.money_require_quotes();
  if hourly_rate_cents > most or estimate_cents > most or price_cents > most then
    raise exception 'Enter an amount up to 999,999.99.' using errcode = '22003';
  end if;
  if money_save_quote.quote_id is null then
    insert into public.money_quotes as q (customer_id, site_id, equipment_id, job_type_id, title, style,
                                          hourly_rate_cents, estimate_cents, good_until, notes)
    values (money_save_quote.customer_id, money_save_quote.site_id, money_save_quote.equipment_id,
            money_save_quote.job_type_id, money_save_quote.title, money_save_quote.style,
            money_save_quote.hourly_rate_cents, money_save_quote.estimate_cents, money_save_quote.good_until,
            money_save_quote.notes)
    returning q.id into saved;
  else
    update public.money_quotes q
    set customer_id = money_save_quote.customer_id, site_id = money_save_quote.site_id,
        equipment_id = money_save_quote.equipment_id, job_type_id = money_save_quote.job_type_id,
        title = money_save_quote.title, style = money_save_quote.style,
        hourly_rate_cents = money_save_quote.hourly_rate_cents, estimate_cents = money_save_quote.estimate_cents,
        good_until = money_save_quote.good_until, notes = money_save_quote.notes
    where q.id = money_save_quote.quote_id
    returning q.id into saved;
    if saved is null then
      raise exception 'That quote isn''t in this business.' using errcode = '42501';
    end if;
  end if;
  if money_save_quote.style = 'one_line' then
    select l.id into line from public.money_quote_lines l where l.quote_id = saved
    order by l.position, l.created_at limit 1;
    if line is null then
      insert into public.money_quote_lines (quote_id, kind, description, qty, unit_price_cents, position)
      values (saved, 'other', 'Price', 1, money_save_quote.price_cents, 1);
    else
      update public.money_quote_lines l
      set kind = 'other', description = 'Price', qty = 1, unit_price_cents = money_save_quote.price_cents
      where l.id = line;
    end if;
  end if;
  return saved;
end
$$;
revoke execute on function public.money_save_quote(uuid, uuid, uuid, uuid, uuid, text, text, bigint, bigint, date, text, bigint) from public, anon;
grant execute on function public.money_save_quote(uuid, uuid, uuid, uuid, uuid, text, text, bigint, bigint, date, text, bigint) to authenticated;

update public.module_versions set version = '0.6.8', updated_at = now() where module = 'money';
