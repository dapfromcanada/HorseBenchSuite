-- Cost and price have a limit, said in plain words (click-through finding E7, 2026-12-12).
--
-- Before: a price of 99999999999 on the part form gave a raw "integer out of range"
-- (PART-SAVE-22003), and an import with it failed as a whole. Now:
--   * cost_cents and price_cents of a part are at most 99,999,999 (999,999.99). Above that every
--     save (app users and our side) gets "Enter an amount up to 999,999.99." (22003). The form
--     checks the same limit first (ui/rules.ts MAX_MONEY_CENTS), so a number too big for the
--     column never reaches the database.
--   * The import reads amounts as numeric cents (inventory_import_cents) and lists "Cost: ..." /
--     "Price: Enter an amount up to 999,999.99." as a problem on the line. inventory_import is
--     re-created as it was, with only that change. inventory_import_money stays (unused).
-- Tested by db/tests/money_limit.sql.

create function public.inventory_items_money_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.cost_cents > 99999999 or new.price_cents > 99999999 then
    raise exception 'Enter an amount up to 999,999.99.' using errcode = '22003';
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_items_money_rules() from public, anon, authenticated, service_role;

-- After inventory_rules (by name), so "Only the office can change stock." still comes first.
create trigger inventory_rules_money before insert or update on public.inventory_items
  for each row execute function public.inventory_items_money_rules();

-- "64.50", "$1,204.5" -> 6450, 120450 as numeric (no overflow); anything else -> null.
create function public.inventory_import_cents(t text)
returns numeric
language sql
immutable
set search_path = ''
as $$
  select case
    when btrim(coalesce(t, '')) = '' then 0
    when replace(replace(btrim(t), '$', ''), ',', '') ~ '^[0-9]+(\.[0-9]{1,2})?$'
      then round(replace(replace(btrim(t), '$', ''), ',', '')::numeric * 100)
  end
$$;
revoke execute on function public.inventory_import_cents(text) from public, anon;
grant execute on function public.inventory_import_cents(text) to authenticated, service_role;
create or replace function public.inventory_import(rows jsonb, save boolean)
returns table (line integer, part_number text, name text, problems text[])
language plpgsql
set search_path = ''
as $$
#variable_conflict use_column
declare
  me        uuid := public.foundation_current_client_id();
  r         record;
  ln        integer;
  pnum      text;
  pname     text;
  cat       text;
  unit_in   text;
  unit_ok   text;
  cost      integer;
  price     integer;
  amount    numeric;
  bar       text;
  level     numeric;
  level_in  text;
  qty       numeric;
  qty_in    text;
  loc_in    text;
  loc_id    uuid;
  first_loc uuid;
  p         text[];
  numbers   jsonb := '{}';
  barcodes  jsonb := '{}';
  checked   jsonb := '[]';
  trouble   boolean := false;
  new_id    uuid;
begin
  perform public.inventory_require_on();
  if not public.inventory_caller_is_office() then
    raise exception 'Only the office can change stock.' using errcode = '42501';
  end if;
  if rows is null or jsonb_typeof(rows) <> 'array' or jsonb_array_length(rows) = 0 then
    raise exception 'The file has no parts in it. Use the template: one row per part.' using errcode = '22023';
  end if;
  if jsonb_array_length(rows) > 2000 then
    raise exception 'A file can have at most 2000 rows. Split it into smaller files.' using errcode = '22023';
  end if;

  select l.id into first_loc from public.inventory_locations l
  where l.client_id = me and not l.archived
  order by lower(l.name), l.id
  limit 1;

  for r in select x.value as v, x.ordinality as o from jsonb_array_elements(rows) with ordinality x loop
    ln       := coalesce((r.v ->> 'line')::integer, r.o::integer + 1);
    pnum     := btrim(coalesce(r.v ->> 'part_number', ''));
    pname    := btrim(coalesce(r.v ->> 'name', ''));
    cat      := nullif(lower(btrim(r.v ->> 'category')), '');
    unit_in  := btrim(coalesce(r.v ->> 'unit', ''));
    bar      := nullif(btrim(r.v ->> 'barcode'), '');
    level_in := r.v ->> 'reorder_level';
    qty_in   := r.v ->> 'on_hand';
    loc_in   := nullif(btrim(r.v ->> 'location'), '');
    p := '{}';

    if pnum = '' then
      p := p || 'Enter a part number.'::text;
    else
      if exists (select 1 from public.inventory_items i where i.client_id = me and lower(i.part_number) = lower(pnum)) then
        p := p || format('Part number %s is already used.', pnum);
      end if;
      if numbers ? lower(pnum) then
        p := p || format('Line %s already has part number %s.', numbers ->> lower(pnum), pnum);
      else
        numbers := numbers || jsonb_build_object(lower(pnum), ln);
      end if;
    end if;
    if pname = '' then
      p := p || 'Enter a name.'::text;
    end if;

    unit_ok := case when unit_in = '' then 'each'
                    else (select u from unnest(array['each', 'L', 'm', 'kg']) u where lower(u) = lower(unit_in)) end;
    if unit_ok is null then
      p := p || 'Unit: use each, L, m or kg.'::text;
    end if;

    -- Cents as numeric first, so a huge amount is a problem on the line, not an overflow (E7).
    amount := public.inventory_import_cents(r.v ->> 'cost');
    cost := null;
    if amount is null then
      p := p || 'Cost: Enter an amount of 0 or more, like 64.50.'::text;
    elsif amount > 99999999 then
      p := p || 'Cost: Enter an amount up to 999,999.99.'::text;
    else
      cost := amount::integer;
    end if;
    amount := public.inventory_import_cents(r.v ->> 'price');
    price := null;
    if amount is null then
      p := p || 'Price: Enter an amount of 0 or more, like 64.50.'::text;
    elsif amount > 99999999 then
      p := p || 'Price: Enter an amount up to 999,999.99.'::text;
    else
      price := amount::integer;
    end if;

    if bar is not null then
      if exists (select 1 from public.inventory_items i where i.client_id = me and i.barcode = bar) then
        p := p || format('Barcode %s is already used.', bar);
      end if;
      if barcodes ? bar then
        p := p || format('Line %s already has barcode %s.', barcodes ->> bar, bar);
      else
        barcodes := barcodes || jsonb_build_object(bar, ln);
      end if;
    end if;

    level := coalesce(public.inventory_import_number(level_in), case when btrim(coalesce(level_in, '')) = '' then 0 end);
    if level is null or level < 0 then
      p := p || 'Enter a reorder level of 0 or more.'::text;
    end if;

    qty := public.inventory_import_number(qty_in);
    loc_id := null;
    if btrim(coalesce(qty_in, '')) <> '' then
      if qty is null or qty < 0 then
        p := p || 'On hand: Enter 0 or more.'::text;
      elsif unit_ok = 'each' and qty <> trunc(qty) and pnum <> '' then
        p := p || format('%s is counted in whole units.', pnum);
      end if;
    end if;
    if loc_in is not null then
      select l.id into loc_id from public.inventory_locations l
      where l.client_id = me and not l.archived and lower(l.name) = lower(loc_in);
      if loc_id is null then
        p := p || format('There''s no stock location called %s.', loc_in);
      end if;
    elsif coalesce(qty, 0) > 0 then
      loc_id := first_loc;
      if loc_id is null then
        p := p || 'Add a stock location first.'::text;
      end if;
    end if;

    trouble := trouble or cardinality(p) > 0;
    checked := checked || jsonb_build_array(jsonb_build_object(
      'line', ln, 'part_number', pnum, 'name', pname, 'problems', to_jsonb(p),
      'category', cat, 'unit', unit_ok, 'cost', cost, 'price', price, 'barcode', bar,
      'level', level, 'qty', qty, 'loc', loc_id));
  end loop;

  -- All or nothing: anything wrong, or only a preview, saves nothing.
  if save and not trouble then
    for r in select x.value as v from jsonb_array_elements(checked) x loop
      insert into public.inventory_items (part_number, name, category, unit, cost_cents, price_cents, barcode, reorder_level)
      values (r.v ->> 'part_number', r.v ->> 'name', r.v ->> 'category', r.v ->> 'unit',
              (r.v ->> 'cost')::integer, (r.v ->> 'price')::integer, r.v ->> 'barcode', (r.v ->> 'level')::numeric)
      returning id into new_id;
      if coalesce((r.v ->> 'qty')::numeric, 0) > 0 then
        insert into public.inventory_moves (item_id, kind, qty, location_id, by_user_id)
        values (new_id, 'receive', (r.v ->> 'qty')::numeric, (r.v ->> 'loc')::uuid, auth.uid());
      end if;
    end loop;
  end if;

  return query
    select (x.value ->> 'line')::integer, x.value ->> 'part_number', x.value ->> 'name',
           array(select jsonb_array_elements_text(x.value -> 'problems'))
    from jsonb_array_elements(checked) with ordinality x
    order by x.ordinality;
end
$$;

revoke execute on function public.inventory_import(jsonb, boolean) from public, anon;
grant execute on function public.inventory_import(jsonb, boolean) to authenticated, service_role;

-- Audit C9: the version moves with the module's migrations.
update public.module_versions set version = '0.2.1', updated_at = now() where module = 'inventory';
