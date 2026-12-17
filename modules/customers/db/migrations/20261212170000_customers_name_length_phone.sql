-- customers: names at most 100 characters; a phone must look like one (exploratory pass
-- 2026-12-12, finding E10).
--
-- Why: the click-through saved a customer with a 295-character name (it ran off the list, the
-- detail page and the phone card) and the phone "not a phone!!". Nothing stopped either.
--
-- Adds:
--   customers_name_ok(text)   at most 100 characters (after trimming, which the row rules do)
--   customers_phone_ok(text)  empty, or 10 to 15 digits with only + ( ) - . and spaces, then an
--                             optional extension: "ext 22", "ext. 22", "x22"
--   trigger customers_rules_limits on customers, customer_sites and customer_equipment. It runs
--   after customers_rules (triggers run in name order), so it sees the trimmed values and an
--   empty name has already been refused with "Add a name.".
--   customers_import and customers_import_equipment re-created with the same checks in the
--   preview, so a file with a long name or a bad phone lists the problem instead of failing on save.
--
-- The screens check the same, with the same words (modules/customers/ui/rules.ts FIELD_MESSAGES;
-- modules/customers/tests/limits.test.ts fails if they differ). The fake shop's names are at most
-- 39 characters and its phones are all 519-555-0123 style, so no seeded row is affected.

create function public.customers_name_ok(v text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select v is null or char_length(v) <= 100
$$;

create function public.customers_phone_ok(v text)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  main   text;
  digits integer;
begin
  if v is null or btrim(v) = '' then
    return true;
  end if;
  main := regexp_replace(btrim(v), ' *(ext\.?|x) *[0-9]{1,6}$', '', 'i');
  digits := char_length(regexp_replace(main, '[^0-9]', '', 'g'));
  return main ~ '^\+?[0-9 ().-]+$' and digits between 10 and 15;
end
$$;

create function public.customers_customer_limits()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not public.customers_name_ok(new.name) then
    raise exception 'Keep the name to 100 characters or fewer.' using errcode = '23514';
  end if;
  if not public.customers_phone_ok(new.phone) then
    raise exception 'Phone looks like 519-555-0123.' using errcode = '23514';
  end if;
  return new;
end
$$;

-- Sites and equipment: the name only.
create function public.customers_name_limit()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not public.customers_name_ok(new.name) then
    raise exception 'Keep the name to 100 characters or fewer.' using errcode = '23514';
  end if;
  return new;
end
$$;

create trigger customers_rules_limits
  before insert or update on public.customers
  for each row execute function public.customers_customer_limits();
create trigger customers_rules_limits
  before insert or update on public.customer_sites
  for each row execute function public.customers_name_limit();
create trigger customers_rules_limits
  before insert or update on public.customer_equipment
  for each row execute function public.customers_name_limit();

revoke execute on function public.customers_customer_limits() from public, anon, authenticated, service_role;
revoke execute on function public.customers_name_limit() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- The import preview: as 20261207200100_customers_import, plus the name and phone checks.
-- ---------------------------------------------------------------------------------------------

create or replace function public.customers_import(rows jsonb, save boolean)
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
      if not public.customers_name_ok(cname) then
        p := p || 'Customer: Keep the name to 100 characters or fewer.'::text;
      end if;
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
    if not public.customers_phone_ok(phone) then
      p := p || 'Phone looks like 519-555-0123.'::text;
    end if;
    if not public.customers_email_ok(email) then
      p := p || 'Email looks like name@example.com.'::text;
    end if;
    if sname = '' then
      p := p || 'Site: Add a name.'::text;
    elsif not public.customers_name_ok(sname) then
      p := p || 'Site: Keep the name to 100 characters or fewer.'::text;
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

create or replace function public.customers_import_equipment(rows jsonb, save boolean)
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
    elsif not public.customers_name_ok(ename) then
      p := p || 'Equipment: Keep the name to 100 characters or fewer.'::text;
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
