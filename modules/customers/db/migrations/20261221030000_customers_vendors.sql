-- Vendors (Phase 5 slice 5.4, approved by Derek 2026-12-21, "Approve 5.4"; SPEC "Slice 5.4" and
-- oversight/SPEC_DRAFT_5_4_planning.md).
--
-- The concrete company, the crane rental, the engineer: the outside businesses a shop hires for
-- outside work orders (jobs, 5.4). Kept apart from customers. Records, not users: they never sign in.
--
--   vendors                     (client data: foundation_protect_table, audited)
--   customers_vendors_rules()   who may change, tidying and the plain-words checks (trigger)
--   customers_vendor_v1         the view other modules read (jobs): names, kind, contact, archived
--   customers_vendor_private()  account number, payment terms and notes: only with `vendors`
--   customers_check_vendor()    for jobs: "That vendor isn't in your business." and archived
--
-- Who may do what:
--   - adding and changing vendors needs foundation_caller_can('vendors') (foundation, 5.4: admin
--     and office on, tech off), and a person, not an agent (as customers, audit C2);
--   - everyone in the shop reads names, kind and contact details (row rules: own business only);
--   - account number, payment terms and notes are closed to app users at the column level (as
--     inventory's cost): they come only from customers_vendor_private(), and only with `vendors`.
--   - vendors are archived, not deleted (SPEC: "Archive, not delete"): an app user's delete is
--     refused. Our side (postgres, service_role) is not checked.
-- The screen hides vendors when work orders are off (nothing uses them); the database doesn't
-- refuse then, so turning work orders back on finds the list as it was.

-- ---------------------------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------------------------

create table public.vendors (
  id             uuid primary key default gen_random_uuid(),
  client_id      uuid not null references public.clients (id),
  name           text not null,
  kind           text not null default 'other',
  contact_name   text,
  phone          text,
  email          text,
  street         text,
  city           text,
  province       text,
  postal_code    text,
  account_number text,
  payment_terms  text,
  notes          text,
  archived_at    timestamptz,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  constraint vendors_kind_check check (kind in ('contractor', 'supplier', 'rental', 'engineer', 'other'))
);

create index vendors_client_id_idx on public.vendors (client_id);
-- The last word on "no duplicates" (the trigger says it in plain words first).
create unique index vendors_active_name_key on public.vendors (client_id, lower(name)) where archived_at is null;

select public.foundation_protect_table('public.vendors');

-- Column rights: everyone in the business still reads the rows (names, contact), so changes still
-- meet the row rules and another business's rows still just aren't there. Account number, payment
-- terms and notes can't be selected straight from the table by any app user, office included:
-- they come from customers_vendor_private(). Writing is unchanged (the trigger decides).
-- A column added to this table later must be granted here too, or app users can't read it.
revoke select on public.vendors from anon, authenticated;
grant select (id, client_id, name, kind, contact_name, phone, email, street, city, province, postal_code,
              archived_at, created_at, updated_at)
  on public.vendors to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2. Who may change, and the rules
-- ---------------------------------------------------------------------------------------------

-- Refusal words, in this order:
--   1. a signed-in caller who isn't a person (agent mark): "A person has to do this."
--   2. without `vendors`: an office person switched off gets "You can't change vendors. Ask an
--      admin to turn it on for you."; anyone else (a tech by default, nobody signed in) gets
--      "Only an admin or office staff can change vendors."
create function public.customers_require_vendor_changer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if (current_user = 'authenticated' or coalesce(auth.jwt() ->> 'role', '') = 'authenticated')
     and not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
  if current_user in ('anon', 'authenticated') and not public.foundation_caller_can('vendors') then
    if public.foundation_caller_is_office() then
      raise exception 'You can''t change vendors. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    raise exception 'Only an admin or office staff can change vendors.' using errcode = '42501';
  end if;
end
$$;

revoke execute on function public.customers_require_vendor_changer() from public;
grant execute on function public.customers_require_vendor_changer() to anon, authenticated, service_role;

create function public.customers_vendors_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  problems text[];
begin
  perform public.customers_require_vendor_changer();
  if tg_op = 'DELETE' then
    if current_user in ('anon', 'authenticated') then
      raise exception 'Vendors can''t be deleted. Archive it instead.' using errcode = '42501';
    end if;
    return old;
  end if;

  new.name           := btrim(coalesce(new.name, ''));
  new.kind           := lower(btrim(coalesce(new.kind, 'other')));
  new.contact_name   := nullif(btrim(new.contact_name), '');
  new.phone          := nullif(btrim(new.phone), '');
  new.email          := nullif(btrim(new.email), '');
  new.street         := nullif(btrim(new.street), '');
  new.city           := nullif(btrim(new.city), '');
  new.province       := nullif(upper(btrim(new.province)), '');
  new.postal_code    := public.customers_tidy_postal(new.postal_code);
  new.account_number := nullif(btrim(new.account_number), '');
  new.payment_terms  := nullif(btrim(new.payment_terms), '');
  new.notes          := nullif(btrim(new.notes), '');
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;

  if new.name = '' then
    raise exception 'Add a name.' using errcode = '23514';
  end if;
  if not public.customers_name_ok(new.name) then
    raise exception 'Keep the name to 100 characters or fewer.' using errcode = '23514';
  end if;
  if new.kind not in ('contractor', 'supplier', 'rental', 'engineer', 'other') then
    raise exception 'Pick a kind: contractor, supplier, rental, engineer or other.' using errcode = '23514';
  end if;
  if not public.customers_phone_ok(new.phone) then
    raise exception 'Phone looks like 519-555-0123.' using errcode = '23514';
  end if;
  if not public.customers_email_ok(new.email) then
    raise exception 'Email looks like name@example.com.' using errcode = '23514';
  end if;
  problems := public.customers_address_problems(new.province, new.postal_code);
  if cardinality(problems) > 0 then
    raise exception '%', problems[1] using errcode = '23514';
  end if;
  if new.archived_at is null and exists (
       select 1 from public.vendors v
       where v.client_id = new.client_id and lower(v.name) = lower(new.name)
         and v.archived_at is null and v.id <> new.id) then
    raise exception 'There''s already a vendor called %', public.customers_end(new.name) using errcode = '23505';
  end if;
  return new;
end
$$;

revoke execute on function public.customers_vendors_rules() from public, anon, authenticated, service_role;

create trigger customers_rules
  before insert or update or delete on public.vendors
  for each row execute function public.customers_vendors_rules();

create trigger foundation_audit
  after insert or update or delete on public.vendors
  for each row execute function public.foundation_audit();

-- ---------------------------------------------------------------------------------------------
-- 3. The closed columns: only with `vendors`
-- ---------------------------------------------------------------------------------------------

-- Account number, payment terms and notes of the caller's own business's vendors. Someone without
-- `vendors` (a tech by default) gets no rows; nobody signed in gets none. Runs as its owner to
-- read the closed columns, so it filters by business itself. Our side reads the table directly.
create function public.customers_vendor_private()
returns table (id uuid, account_number text, payment_terms text, notes text)
language sql
stable
security definer
set search_path = ''
as $$
  select v.id, v.account_number, v.payment_terms, v.notes
  from public.vendors v
  where v.client_id = public.foundation_current_client_id()
    and public.foundation_caller_can('vendors')
$$;

revoke execute on function public.customers_vendor_private() from public, anon;
grant execute on function public.customers_vendor_private() to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. For jobs: may this work order name this vendor?
-- ---------------------------------------------------------------------------------------------

-- Raises "That vendor isn't in your business." when the vendor isn't the given business's (or,
-- for a signed-in person, isn't their own business's), and "<name> is archived. Bring it back
-- first." for an archived one. Blank vendor is fine (outside work with no vendor is a warning,
-- not a block: jobs). Runs as its owner, so a tech without `vendors` can still be checked.
create function public.customers_check_vendor(client_id uuid, vendor_id uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v public.vendors%rowtype;
begin
  if customers_check_vendor.vendor_id is null then
    return;
  end if;
  select * into v from public.vendors x
  where x.id = customers_check_vendor.vendor_id and x.client_id = customers_check_vendor.client_id;
  if not found
     or (auth.uid() is not null and customers_check_vendor.client_id is distinct from public.foundation_current_client_id()) then
    raise exception 'That vendor isn''t in your business.' using errcode = '42501';
  end if;
  if v.archived_at is not null then
    raise exception '% is archived. Bring it back first.', v.name using errcode = '23514';
  end if;
end
$$;

revoke execute on function public.customers_check_vendor(uuid, uuid) from public, anon;
grant execute on function public.customers_check_vendor(uuid, uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. The view other modules read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- security_invoker: reads through the caller's own row rules (own business only), and only the
-- open columns.
create view public.customers_vendor_v1 with (security_invoker = true) as
  select v.id, v.name, v.kind, v.contact_name, v.phone, v.email, v.archived_at is not null as archived
  from public.vendors v;

revoke all on public.customers_vendor_v1 from public, anon, authenticated, service_role;
grant select on public.customers_vendor_v1 to authenticated, service_role;

insert into public.module_versions (module, version) values ('customers', '0.4.0')
on conflict (module) do update set version = excluded.version, updated_at = now();
