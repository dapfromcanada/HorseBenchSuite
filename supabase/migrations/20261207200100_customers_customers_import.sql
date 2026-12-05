-- customers, Phase 1: importing a customer list (modules/customers/SPEC.md "Import customers";
-- docs/CONTRACTS.md §9: preview every problem first, then all or nothing).
--
-- Why: a new shop has its customers in a spreadsheet; typing 200 customers by hand is how the
-- setup step never gets done. The screen reads the CSV file, sends its rows here with save =
-- false (the preview: every row and every problem), and only when there are none sends them
-- again with save = true. A save with any problem saves nothing and returns the same list.
--
-- Adds:
--   customers_import(rows jsonb, save boolean)            customers with their sites, one row per site
--   customers_import_equipment(rows jsonb, save boolean)  machines at existing sites (second file)
-- Both run as the caller: row rules and every table rule apply, and a row the checks here missed
-- is still refused by the tables, which stops the whole save (one transaction).
--
-- Each row is a JSON object with the file's columns (keys below) and `line`, its line number in
-- the file (the header is line 1). Without `line`, rows are numbered from 2 in order.

create function public.customers_import(rows jsonb, save boolean)
returns table (line integer, customer text, site text, problems text[])
language plpgsql
set search_path = ''
as $$
#variable_conflict use_column
declare
  me          uuid := public.foundation_current_client_id();
  r           record;
  ln          integer;
  cname       text;
  ckey        text;
  contact     text;
  phone       text;
  email       text;
  cnotes      text;
  sname       text;
  skey        text;
  street      text;
  city        text;
  province    text;
  postal      text;
  snotes      text;
  p           text[];
  first_seen  jsonb;
  customers_seen jsonb := '{}';
  sites_seen  jsonb := '{}';
  ids         jsonb := '{}';
  checked     jsonb := '[]';
  trouble     boolean := false;
  new_id      uuid;
begin
  perform public.customers_require_changer();
  if me is null then
    raise exception 'Sign in to import customers.' using errcode = '42501';
  end if;
  if rows is null or jsonb_typeof(rows) <> 'array' or jsonb_array_length(rows) = 0 then
    raise exception 'The file has no customers in it. Use the template: one row per site.' using errcode = '22023';
  end if;
  if jsonb_array_length(rows) > 2000 then
    raise exception 'A file can have at most 2000 rows. Split it into smaller files.' using errcode = '22023';
  end if;

  for r in select x.value as v, x.ordinality as o from jsonb_array_elements(rows) with ordinality x loop
    ln       := coalesce((r.v ->> 'line')::integer, r.o::integer + 1);
    cname    := btrim(coalesce(r.v ->> 'customer', ''));
    ckey     := lower(cname);
    contact  := nullif(btrim(r.v ->> 'contact'), '');
    phone    := nullif(btrim(r.v ->> 'phone'), '');
    email    := nullif(btrim(r.v ->> 'email'), '');
    cnotes   := nullif(btrim(r.v ->> 'notes'), '');
    sname    := btrim(coalesce(r.v ->> 'site', ''));
    skey     := ckey || '|' || lower(sname);
    street   := nullif(btrim(r.v ->> 'street'), '');
    city     := nullif(btrim(r.v ->> 'city'), '');
    province := nullif(upper(btrim(r.v ->> 'province')), '');
    postal   := public.customers_tidy_postal(r.v ->> 'postal_code');
    snotes   := nullif(btrim(r.v ->> 'site_notes'), '');
    p := '{}';

    if cname = '' then
      p := p || 'Customer: Add a name.'::text;
    else
      if exists (select 1 from public.customers c
                 where c.client_id = me and lower(c.name) = ckey and c.archived_at is null) then
        p := p || ('There''s already a customer called ' || public.customers_end(cname));
      end if;
      if customers_seen ? ckey then
        -- A later row for the same customer is another of its sites. Its customer columns must
        -- be empty or match the first row's.
        first_seen := customers_seen -> ckey;
        if (contact is not null and contact is distinct from first_seen ->> 'contact')
           or (phone is not null and phone is distinct from first_seen ->> 'phone')
           or (email is not null and email is distinct from first_seen ->> 'email')
           or (cnotes is not null and cnotes is distinct from first_seen ->> 'notes') then
          p := p || format('The customer details differ from line %s. Leave them empty or make them match.',
                           first_seen ->> 'line');
        end if;
      else
        customers_seen := customers_seen || jsonb_build_object(ckey, jsonb_build_object(
          'line', ln, 'name', cname, 'contact', contact, 'phone', phone, 'email', email, 'notes', cnotes));
      end if;
    end if;
    if not public.customers_email_ok(email) then
      p := p || 'Email looks like name@example.com.'::text;
    end if;
    if sname = '' then
      p := p || 'Site: Add a name.'::text;
    elsif cname <> '' then
      if sites_seen ? skey then
        p := p || format('Line %s already has a site called %s for this customer.', sites_seen ->> skey, sname);
      else
        sites_seen := sites_seen || jsonb_build_object(skey, ln);
      end if;
    end if;
    p := p || public.customers_address_problems(province, postal);

    trouble := trouble or cardinality(p) > 0;
    checked := checked || jsonb_build_array(jsonb_build_object(
      'line', ln, 'customer', cname, 'site', sname, 'problems', to_jsonb(p),
      'ckey', ckey, 'street', street, 'city', city, 'province', province, 'postal', postal, 'snotes', snotes));
  end loop;

  -- All or nothing: anything wrong, or only a preview, saves nothing.
  if save and not trouble then
    for r in select x.value as v from jsonb_array_elements(checked) x loop
      if not ids ? (r.v ->> 'ckey') then
        first_seen := customers_seen -> (r.v ->> 'ckey');
        insert into public.customers (name, contact_name, phone, email, notes)
        values (first_seen ->> 'name', first_seen ->> 'contact', first_seen ->> 'phone',
                first_seen ->> 'email', first_seen ->> 'notes')
        returning id into new_id;
        ids := ids || jsonb_build_object(r.v ->> 'ckey', new_id);
      end if;
      insert into public.customer_sites (customer_id, name, street, city, province, postal_code, notes)
      values ((ids ->> (r.v ->> 'ckey'))::uuid, r.v ->> 'site', r.v ->> 'street', r.v ->> 'city',
              r.v ->> 'province', r.v ->> 'postal', r.v ->> 'snotes');
    end loop;
  end if;

  return query
    select (x.value ->> 'line')::integer, x.value ->> 'customer', x.value ->> 'site',
           array(select jsonb_array_elements_text(x.value -> 'problems'))
    from jsonb_array_elements(checked) with ordinality x
    order by x.ordinality;
end
$$;

-- Machines at sites that already exist: one row per machine. Columns customer, site, name, make,
-- model, serial, notes.
create function public.customers_import_equipment(rows jsonb, save boolean)
returns table (line integer, customer text, site text, equipment text, problems text[])
language plpgsql
set search_path = ''
as $$
#variable_conflict use_column
declare
  me        uuid := public.foundation_current_client_id();
  r         record;
  ln        integer;
  cname     text;
  sname     text;
  ename     text;
  c         public.customers;
  s         public.customer_sites;
  ekey      text;
  p         text[];
  seen      jsonb := '{}';
  checked   jsonb := '[]';
  trouble   boolean := false;
begin
  perform public.customers_require_changer();
  if me is null then
    raise exception 'Sign in to import customers.' using errcode = '42501';
  end if;
  if rows is null or jsonb_typeof(rows) <> 'array' or jsonb_array_length(rows) = 0 then
    raise exception 'The file has no equipment in it. Use the template: one row per machine.' using errcode = '22023';
  end if;
  if jsonb_array_length(rows) > 2000 then
    raise exception 'A file can have at most 2000 rows. Split it into smaller files.' using errcode = '22023';
  end if;

  for r in select x.value as v, x.ordinality as o from jsonb_array_elements(rows) with ordinality x loop
    ln    := coalesce((r.v ->> 'line')::integer, r.o::integer + 1);
    cname := btrim(coalesce(r.v ->> 'customer', ''));
    sname := btrim(coalesce(r.v ->> 'site', ''));
    ename := btrim(coalesce(r.v ->> 'name', ''));
    p := '{}';
    c := null;
    s := null;

    if cname = '' then
      p := p || 'Customer: Add a name.'::text;
    else
      select * into c from public.customers x
      where x.client_id = me and lower(x.name) = lower(cname) and x.archived_at is null;
      if not found then
        c := null;
        p := p || ('There''s no customer called ' || public.customers_end(cname));
      end if;
    end if;
    if sname = '' then
      p := p || 'Site: Add a name.'::text;
    elsif c.id is not null then
      select * into s from public.customer_sites x
      where x.customer_id = c.id and lower(x.name) = lower(sname) and x.archived_at is null;
      if not found then
        s := null;
        p := p || (c.name || ' has no site called ' || public.customers_end(sname));
      end if;
    end if;
    if ename = '' then
      p := p || 'Equipment: Add a name.'::text;
    elsif s.id is not null then
      ekey := s.id::text || '|' || lower(ename);
      if exists (select 1 from public.customer_equipment e
                 where e.site_id = s.id and lower(e.name) = lower(ename) and e.archived_at is null) then
        p := p || format('There''s already equipment called %s at this site.', ename);
      elsif seen ? ekey then
        p := p || format('Line %s already has equipment called %s at this site.', seen ->> ekey, ename);
      else
        seen := seen || jsonb_build_object(ekey, ln);
      end if;
    end if;

    trouble := trouble or cardinality(p) > 0;
    checked := checked || jsonb_build_array(jsonb_build_object(
      'line', ln, 'customer', cname, 'site', sname, 'equipment', ename, 'problems', to_jsonb(p),
      'site_id', s.id, 'make', r.v ->> 'make', 'model', r.v ->> 'model', 'serial', r.v ->> 'serial',
      'notes', r.v ->> 'notes'));
  end loop;

  if save and not trouble then
    insert into public.customer_equipment (site_id, name, make, model, serial, notes)
    select (x.value ->> 'site_id')::uuid, x.value ->> 'equipment', x.value ->> 'make', x.value ->> 'model',
           x.value ->> 'serial', x.value ->> 'notes'
    from jsonb_array_elements(checked) with ordinality x
    order by x.ordinality;
  end if;

  return query
    select (x.value ->> 'line')::integer, x.value ->> 'customer', x.value ->> 'site', x.value ->> 'equipment',
           array(select jsonb_array_elements_text(x.value -> 'problems'))
    from jsonb_array_elements(checked) with ordinality x
    order by x.ordinality;
end
$$;

revoke execute on function public.customers_import(jsonb, boolean) from public, anon;
revoke execute on function public.customers_import_equipment(jsonb, boolean) from public, anon;
grant execute on function public.customers_import(jsonb, boolean) to authenticated, service_role;
grant execute on function public.customers_import_equipment(jsonb, boolean) to authenticated, service_role;
