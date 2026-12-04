-- foundation, slice (d): modules per business, setup steps, business details, the views.
--
-- Why: the menu and the setup list must come from the database, never a fixed list in the app
-- (SPEC "Modules turned on per business", docs/CONTRACTS.md §9). A new business's admin is sent
-- to "Business details" and must be able to finish it, with real values only.
--
-- Adds (add-only):
--   clients: legal_name, street, city, province, postal_code, country, phone, tax_number,
--            tax_registered, setup_done_at (empty until setup), checked and tidied by a trigger
--   modules        (not client data; migrations only, through foundation_register_module)
--   client_modules (client data, foundation_protect_table; our side only, through
--                   foundation_turn_module_on / _off)
--   setup_steps    (not client data; migrations only, through foundation_register_setup_step)
--   foundation_my_modules(), foundation_module_is_on(module), foundation_setup_status(),
--   foundation_setup_overview(), and the views foundation_client_v1, foundation_business_v1,
--   foundation_user_v1
-- Changes: foundation_create_client_rows turns on the core modules (the SLICE (d) place);
--   foundation_undo_create_client also removes those module rows.
--
-- Who is who: "app user" = database role anon or authenticated. "Our side" = service_role (the
-- service key) or postgres. "Migrations only" = not anon, authenticated or service_role.

-- ---------------------------------------------------------------------------------------------
-- 1. Business details on clients
-- ---------------------------------------------------------------------------------------------

alter table public.clients
  add column legal_name     text,
  add column street         text,
  add column city           text,
  add column province       text,
  add column postal_code    text,
  add column country        text not null default 'CA' check (country = 'CA'),
  add column phone          text,
  add column tax_number     text,
  add column tax_registered boolean,
  add column setup_done_at  timestamptz;

-- The Canadian provinces and territories, by code, in the order the screen lists them.
create function public.foundation_provinces()
returns table (code text, name text)
language sql
immutable
set search_path = ''
as $$
  values ('AB', 'Alberta'), ('BC', 'British Columbia'), ('MB', 'Manitoba'),
         ('NB', 'New Brunswick'), ('NL', 'Newfoundland and Labrador'),
         ('NT', 'Northwest Territories'), ('NS', 'Nova Scotia'), ('NU', 'Nunavut'),
         ('ON', 'Ontario'), ('PE', 'Prince Edward Island'), ('QC', 'Quebec'),
         ('SK', 'Saskatchewan'), ('YT', 'Yukon')
$$;

-- What's still missing from a business's details, in the screen's order. Empty = done.
-- Values are already checked when saved (foundation_clients_details), so filled in = valid.
create function public.foundation_details_missing(c public.clients)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select array_remove(array[
    case when c.legal_name is null then 'Add your legal business name.' end,
    case when c.street is null then 'Add your street address.' end,
    case when c.city is null then 'Add your city.' end,
    case when c.province is null then 'Choose your province or territory.' end,
    case when c.postal_code is null then 'Add your postal code.' end,
    case when c.phone is null then 'Add your phone number.' end,
    case when c.tax_registered is null or (c.tax_registered and c.tax_number is null)
         then 'Add your GST/HST number, or tick ''Not registered for GST/HST''.' end
  ], null)
$$;

-- Tidies and checks business details on every save, for everyone (our side and the seed too):
-- blank -> empty; province and postal code in capitals; "n1r0a1" -> "N1R 0A1"; GST/HST number
-- in capitals with no spaces. Then sets setup_done_at: kept while the details stay complete,
-- set to now() when they become complete, emptied when something required is cleared.
-- Runs after foundation_clients_rules (trigger names sort that way), so a non-admin hears
-- "Only an admin can change this." before any field message.
create function public.foundation_clients_details()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  pc text;
begin
  new.legal_name  := nullif(btrim(new.legal_name), '');
  new.street      := nullif(btrim(new.street), '');
  new.city        := nullif(btrim(new.city), '');
  new.province    := nullif(upper(btrim(new.province)), '');
  new.phone       := nullif(btrim(new.phone), '');
  new.tax_number  := nullif(upper(regexp_replace(coalesce(new.tax_number, ''), '\s', '', 'g')), '');
  pc              := nullif(upper(regexp_replace(coalesce(new.postal_code, ''), '\s', '', 'g')), '');
  new.postal_code := case when length(pc) = 6 then substr(pc, 1, 3) || ' ' || substr(pc, 4, 3) else pc end;

  if new.province is not null
     and not exists (select 1 from public.foundation_provinces() p where p.code = new.province) then
    raise exception 'Province must be a Canadian province or territory.' using errcode = '23514';
  end if;
  -- Canada Post: no D, F, I, O, Q or U anywhere; no W or Z as the first letter.
  if new.postal_code is not null
     and new.postal_code !~ '^[ABCEGHJ-NPRSTVXY][0-9][ABCEGHJ-NPRSTV-Z] [0-9][ABCEGHJ-NPRSTV-Z][0-9]$' then
    raise exception 'Postal code looks like A1A 1A1.' using errcode = '23514';
  end if;
  if new.tax_number is not null and new.tax_number !~ '^[0-9]{9}RT[0-9]{4}$' then
    raise exception 'GST/HST number looks like 123456789RT0001.' using errcode = '23514';
  end if;
  if new.tax_registered is true and new.tax_number is null then
    raise exception 'Enter your GST/HST number, or tick ''Not registered for GST/HST''.' using errcode = '23514';
  end if;
  if new.tax_registered is false and new.tax_number is not null then
    raise exception 'Leave the GST/HST number empty when you''re not registered for GST/HST.' using errcode = '23514';
  end if;

  if cardinality(public.foundation_details_missing(new)) = 0 then
    new.setup_done_at := case when tg_op = 'UPDATE' then old.setup_done_at end;
    new.setup_done_at := coalesce(new.setup_done_at, now());
  else
    new.setup_done_at := null;
  end if;
  return new;
end
$$;

create trigger foundation_clients_rules_details
  before insert or update on public.clients
  for each row execute function public.foundation_clients_details();

revoke execute on function public.foundation_clients_details() from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 2. modules: every module that exists (not client data)
-- ---------------------------------------------------------------------------------------------

create table public.modules (
  code     text primary key check (code ~ '^[a-z][a-z0-9_]*$'),
  name     text not null check (btrim(name) <> ''),
  core     boolean not null default false,
  requires text[] not null default '{}'
);

alter table public.modules enable row level security;
alter table public.modules force row level security;
create policy foundation_everyone_reads on public.modules for select using (true);
revoke insert, update, delete, truncate on public.modules from anon, authenticated, service_role;

-- Migrations only: adds or updates a module's row. Every required module must exist already.
create function public.foundation_register_module(code text, name text, core boolean, requires text[])
returns void
language plpgsql
set search_path = ''
as $$
declare
  unknown text;
begin
  if current_user in ('anon', 'authenticated', 'service_role') then
    raise exception 'Modules are added by HorseBenchSuite updates only.' using errcode = '42501';
  end if;
  select r into unknown
  from unnest(coalesce(foundation_register_module.requires, '{}')) r
  where not exists (select 1 from public.modules m where m.code = r)
    and r is distinct from foundation_register_module.code
  limit 1;
  if unknown is not null then
    raise exception 'Module % requires %, which isn''t a module.', foundation_register_module.code, unknown
      using errcode = '23503';
  end if;
  insert into public.modules (code, name, core, requires)
  values (foundation_register_module.code, btrim(foundation_register_module.name),
          coalesce(foundation_register_module.core, false),
          coalesce(foundation_register_module.requires, '{}'))
  on conflict on constraint modules_pkey do update
    set name = excluded.name, core = excluded.core, requires = excluded.requires;
end
$$;

revoke execute on function public.foundation_register_module(text, text, boolean, text[]) from public, anon, authenticated, service_role;

-- Every module the spec names, so the menu and tests have real rows now. Each module updates its
-- own row later through foundation_register_module, in its own first migration. backoffice is
-- our side only, so it is not here.
select public.foundation_register_module('foundation',    'Foundation',    true,  '{}');
select public.foundation_register_module('customers',     'Customers',     true,  '{}');
select public.foundation_register_module('people',        'People',        true,  '{}');
select public.foundation_register_module('jobs',          'Jobs',          true,  '{}');
select public.foundation_register_module('scheduling',    'Scheduling',    true,  '{}');
select public.foundation_register_module('money',         'Money',         true,  '{}');
select public.foundation_register_module('inventory',     'Inventory',     false, '{}');
select public.foundation_register_module('reports',       'Reports',       false, '{}');
select public.foundation_register_module('ai',            'AI',            false, '{}');
select public.foundation_register_module('manuals',       'Manuals',       false, '{}');
select public.foundation_register_module('stations',      'Stations',      false, '{}');
select public.foundation_register_module('manufacturing', 'Manufacturing', false, array['inventory']);

-- ---------------------------------------------------------------------------------------------
-- 3. client_modules: which modules each business has on (client data)
-- ---------------------------------------------------------------------------------------------

-- A business's switches go with it: only our side can delete a business (app users can't), and
-- a deleted business shouldn't be held up by its own module switches. Data tables never cascade.
create table public.client_modules (
  client_id     uuid not null references public.clients (id) on delete cascade,
  module        text not null references public.modules (code),
  is_on         boolean not null default true,
  turned_on_at  timestamptz,
  turned_off_at timestamptz,
  primary key (client_id, module)
);

select public.foundation_protect_table('public.client_modules');

-- Every write, for everyone:
--   app users: refused, always (add-ons are paid; only our side turns them on or off).
--   our side:  a core module can't be off; a module can't be on while a module it needs is off;
--              a module can't be off while an on module needs it. Deleting rows is our side's
--              undo only (foundation_undo_create_client), so it isn't checked.
-- Named after _foundation_client_id, so another business's client_id is refused by the wall
-- first, with the wall's message.
create function public.foundation_client_modules_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  m       public.modules;
  missing text;
  needs   text;
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;

  select * into m from public.modules x where x.code = new.module;
  if new.is_on then
    select string_agg(r.name, ' and ' order by r.name) into missing
    from public.modules r
    where r.code = any (m.requires)
      and not r.core
      and not exists (select 1 from public.client_modules cm
                      where cm.client_id = new.client_id and cm.module = r.code and cm.is_on);
    if missing is not null then
      raise exception 'Turn on % first.', missing using errcode = '23514';
    end if;
    new.turned_on_at := case when tg_op = 'UPDATE' and old.is_on then old.turned_on_at else now() end;
    new.turned_off_at := null;
  else
    if m.core then
      raise exception 'Core modules can''t be turned off.' using errcode = '23514';
    end if;
    select string_agg(d.name, ' and ' order by d.name) into needs
    from public.modules d
    join public.client_modules cm on cm.module = d.code and cm.client_id = new.client_id and cm.is_on
    where new.module = any (d.requires);
    if needs is not null then
      raise exception 'Turn off % first.', needs using errcode = '23514';
    end if;
    new.turned_off_at := case when tg_op = 'UPDATE' and not old.is_on then old.turned_off_at else now() end;
  end if;
  return new;
end
$$;

create trigger foundation_client_modules_rules
  before insert or update or delete on public.client_modules
  for each row execute function public.foundation_client_modules_rules();

revoke execute on function public.foundation_client_modules_rules() from public, anon, authenticated, service_role;

-- Our side only. App users may call them, so they get the plain message instead of a bare
-- "permission denied"; the trigger above refuses their writes as well.
create function public.foundation_turn_module_on(client_id uuid, module text)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if not public.foundation_is_our_side() then
    raise exception 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.clients c where c.id = foundation_turn_module_on.client_id) then
    raise exception 'There is no such business.' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.modules m where m.code = foundation_turn_module_on.module) then
    raise exception 'There is no such module.' using errcode = 'P0002';
  end if;
  insert into public.client_modules as cm (client_id, module, is_on)
  values (foundation_turn_module_on.client_id, foundation_turn_module_on.module, true)
  on conflict on constraint client_modules_pkey do update set is_on = true
    where not cm.is_on;
end
$$;

create function public.foundation_turn_module_off(client_id uuid, module text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  is_core boolean;
begin
  if not public.foundation_is_our_side() then
    raise exception 'Add-ons are turned on by HorseBenchSuite. Ask us to add it.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.clients c where c.id = foundation_turn_module_off.client_id) then
    raise exception 'There is no such business.' using errcode = 'P0002';
  end if;
  select m.core into is_core from public.modules m where m.code = foundation_turn_module_off.module;
  if not found then
    raise exception 'There is no such module.' using errcode = 'P0002';
  end if;
  if is_core then
    raise exception 'Core modules can''t be turned off.' using errcode = '23514';
  end if;
  -- Data is never touched: only the switch. A module that was never on has no row: nothing to do.
  update public.client_modules cm set is_on = false
  where cm.client_id = foundation_turn_module_off.client_id
    and cm.module = foundation_turn_module_off.module and cm.is_on;
end
$$;

revoke execute on function public.foundation_turn_module_on(uuid, text) from public;
revoke execute on function public.foundation_turn_module_off(uuid, text) from public;
grant execute on function public.foundation_turn_module_on(uuid, text) to anon, authenticated, service_role;
grant execute on function public.foundation_turn_module_off(uuid, text) to anon, authenticated, service_role;

-- Is this module on for the signed-in person's business? Core modules always are; nobody
-- signed in (or a business that isn't active, or a disabled person) gets false for everything.
create function public.foundation_module_is_on(module text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce((
    select m.core or exists (
             select 1 from public.client_modules cm
             where cm.client_id = me.id and cm.module = m.code and cm.is_on)
    from public.modules m,
         (select public.foundation_current_client_id() as id) me
    where m.code = foundation_module_is_on.module and me.id is not null
  ), false)
$$;

-- The modules on for the signed-in person's business (core ones always), core first, then by
-- name. The app shell builds the menu, home screen and setup list from this.
create function public.foundation_my_modules()
returns table (code text, name text, core boolean)
language sql
stable
set search_path = ''
as $$
  select m.code, m.name, m.core
  from public.modules m,
       (select public.foundation_current_client_id() as id) me
  where me.id is not null
    and (m.core or exists (select 1 from public.client_modules cm
                           where cm.client_id = me.id and cm.module = m.code and cm.is_on))
  order by m.core desc, m.name
$$;

revoke execute on function public.foundation_module_is_on(text) from public;
revoke execute on function public.foundation_my_modules() from public;
grant execute on function public.foundation_module_is_on(text) to anon, authenticated, service_role;
grant execute on function public.foundation_my_modules() to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. setup_steps (not client data) and the setup list
-- ---------------------------------------------------------------------------------------------

create table public.setup_steps (
  module   text primary key references public.modules (code),
  title    text not null check (btrim(title) <> ''),
  required boolean not null default true,
  after    text[] not null default '{}',
  screen   text not null check (screen ~ '^/'),
  add_on   boolean not null default false
);

alter table public.setup_steps enable row level security;
alter table public.setup_steps force row level security;
create policy foundation_everyone_reads on public.setup_steps for select using (true);
revoke insert, update, delete, truncate on public.setup_steps from anon, authenticated, service_role;

-- Migrations only (docs/CONTRACTS.md §9): adds or updates a module's setup step.
create function public.foundation_register_setup_step(
  module text, title text, required boolean, after text[], screen text, add_on boolean)
returns void
language plpgsql
set search_path = ''
as $$
declare
  unknown text;
begin
  if current_user in ('anon', 'authenticated', 'service_role') then
    raise exception 'Setup steps are added by HorseBenchSuite updates only.' using errcode = '42501';
  end if;
  select r into unknown
  from unnest(array[foundation_register_setup_step.module] || coalesce(foundation_register_setup_step.after, '{}')) r
  where not exists (select 1 from public.modules m where m.code = r)
  limit 1;
  if unknown is not null then
    raise exception 'There is no module %.', unknown using errcode = '23503';
  end if;
  insert into public.setup_steps (module, title, required, after, screen, add_on)
  values (foundation_register_setup_step.module, btrim(foundation_register_setup_step.title),
          coalesce(foundation_register_setup_step.required, true),
          coalesce(foundation_register_setup_step.after, '{}'),
          foundation_register_setup_step.screen,
          coalesce(foundation_register_setup_step.add_on, false))
  on conflict on constraint setup_steps_pkey do update
    set title = excluded.title, required = excluded.required, after = excluded.after,
        screen = excluded.screen, add_on = excluded.add_on;
end
$$;

revoke execute on function public.foundation_register_setup_step(text, text, boolean, text[], text, boolean)
  from public, anon, authenticated, service_role;

-- Foundation's own check (CONTRACTS §9): the signed-in person's business. One row, or none when
-- nobody (or nobody with a business) is signed in. Reads clients through its row rules.
create function public.foundation_setup_status()
returns table (done boolean, missing text[])
language sql
stable
set search_path = ''
as $$
  select cardinality(public.foundation_details_missing(c)) = 0, public.foundation_details_missing(c)
  from public.clients c
  where c.id = public.foundation_current_client_id()
$$;

revoke execute on function public.foundation_setup_status() from public;
grant execute on function public.foundation_setup_status() to authenticated, service_role;

-- The setup list for the signed-in person's business: every step whose module is on, in order
-- (a step comes after every step named in its `after`), each with its module's own
-- <module>_setup_status() result and whether it can start (every `after` step in the list is
-- done). An `after` module that is off, or has no step, holds nothing up. A module with no
-- <module>_setup_status() yet shows as not done ("This step isn't ready yet."). Steps caught in
-- a loop of `after`s come last and can't start. step_no is the order, from 1.
create function public.foundation_setup_overview()
returns table (step_no integer, module text, title text, required boolean, after text[],
               screen text, add_on boolean, done boolean, missing text[], can_start boolean)
language plpgsql
stable
set search_path = ''
as $$
#variable_conflict use_column
declare
  s        record;
  e        jsonb;
  steps    jsonb := '[]';
  placed   text[] := '{}';
  is_done  jsonb := '{}';
  progress boolean;
  n        integer := 0;
  st_done  boolean;
  st_miss  text[];
begin
  if public.foundation_current_client_id() is null then
    return;
  end if;

  for s in
    select st.module, st.title, st.required, st.after, st.screen, st.add_on
    from public.setup_steps st
    where public.foundation_module_is_on(st.module)
  loop
    if to_regprocedure(format('public.%I()', s.module || '_setup_status')) is null then
      st_done := false;
      st_miss := array['This step isn''t ready yet.'];
    else
      execute format('select r.done, r.missing from public.%I() r', s.module || '_setup_status')
        into st_done, st_miss;
      st_done := coalesce(st_done, false);
      st_miss := coalesce(st_miss, '{}');
    end if;
    steps := steps || jsonb_build_array(jsonb_build_object(
      'module', s.module, 'title', s.title, 'required', s.required, 'screen', s.screen,
      'add_on', s.add_on, 'done', st_done, 'missing', to_jsonb(st_miss),
      -- Only `after` steps that are in this business's list hold a step up.
      'after', to_jsonb(array(
        select a from unnest(s.after) a
        where exists (select 1 from public.setup_steps x
                      where x.module = a and public.foundation_module_is_on(x.module))))));
  end loop;

  -- Order: again and again, take the steps whose `after` steps are all placed (ties by title).
  loop
    progress := false;
    for e in
      select j.value from jsonb_array_elements(steps) j
      where not ((j.value ->> 'module') = any (placed))
        and array(select jsonb_array_elements_text(j.value -> 'after')) <@ placed
      order by j.value ->> 'title', j.value ->> 'module'
    loop
      n := n + 1;
      placed := placed || (e ->> 'module');
      is_done := is_done || jsonb_build_object(e ->> 'module', (e ->> 'done')::boolean);
      step_no := n;
      module := e ->> 'module';
      title := e ->> 'title';
      required := (e ->> 'required')::boolean;
      after := array(select jsonb_array_elements_text(e -> 'after'));
      screen := e ->> 'screen';
      add_on := (e ->> 'add_on')::boolean;
      done := (e ->> 'done')::boolean;
      missing := array(select jsonb_array_elements_text(e -> 'missing'));
      can_start := not exists (select 1 from unnest(after) a where not (is_done ->> a)::boolean);
      return next;
      progress := true;
    end loop;
    exit when not progress;
  end loop;

  -- Steps caught in a loop of `after`s: last, and they can't start.
  for e in
    select j.value from jsonb_array_elements(steps) j
    where not ((j.value ->> 'module') = any (placed))
    order by j.value ->> 'title', j.value ->> 'module'
  loop
    n := n + 1;
    step_no := n;
    module := e ->> 'module';
    title := e ->> 'title';
    required := (e ->> 'required')::boolean;
    after := array(select jsonb_array_elements_text(e -> 'after'));
    screen := e ->> 'screen';
    add_on := (e ->> 'add_on')::boolean;
    done := (e ->> 'done')::boolean;
    missing := array(select jsonb_array_elements_text(e -> 'missing'));
    can_start := false;
    return next;
  end loop;
end
$$;

revoke execute on function public.foundation_setup_overview() from public;
grant execute on function public.foundation_setup_overview() to authenticated, service_role;

-- Foundation's own step: first, required, not an add-on. The route is the app's; the shell wires
-- it to the BusinessDetails screen in modules/foundation/ui/.
select public.foundation_register_setup_step('foundation', 'Business details', true, '{}',
                                             '/setup/business-details', false);

-- ---------------------------------------------------------------------------------------------
-- 5. A new business gets the core modules; the undo removes them
-- ---------------------------------------------------------------------------------------------

create or replace function public.foundation_create_client_rows(
  client_name     text,
  time_zone       text,
  plan_code       text,
  owner_auth_id   uuid,
  owner_email     text,
  owner_full_name text
)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  new_client uuid;
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  perform public.foundation_check_new_person(owner_auth_id, owner_email);

  insert into public.clients (name, time_zone, plan_code, status)
  values (btrim(client_name),
          coalesce(foundation_create_client_rows.time_zone, 'America/Toronto'),
          foundation_create_client_rows.plan_code,
          'active')
  returning id into new_client;

  insert into public.users (id, client_id, full_name, email, role, status)
  values (owner_auth_id, new_client, btrim(owner_full_name), btrim(owner_email), 'owner', 'invited');

  -- Slice (d): the core modules, on.
  insert into public.client_modules (client_id, module, is_on)
  select new_client, m.code, true from public.modules m where m.core;

  return new_client;
end
$$;

-- As before, plus: the business's client_modules rows go with it (they are made by
-- foundation_create_client_rows); any other table with rows for it still stops the undo.
create or replace function public.foundation_undo_create_client(client_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  target uuid := foundation_undo_create_client.client_id;
  t regclass;
  n bigint;
begin
  if not public.foundation_is_our_side() then
    raise exception 'New businesses are set up by HorseBenchSuite.' using errcode = '42501';
  end if;
  perform 1 from public.clients c where c.id = target for update;
  if not found then
    raise exception 'Nothing to undo: there is no such business.' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.users u where u.client_id = target
             and not (u.role = 'owner' and u.status = 'invited')) then
    raise exception 'Can''t undo: this business already has people or data.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.users u, public.foundation_auth_facts(u.id) f
             where u.client_id = target and f.has_signed_in) then
    raise exception 'Can''t undo: someone has already signed in to this business.' using errcode = 'P0001';
  end if;
  for t in
    select c.oid::regclass
    from pg_catalog.pg_class c join pg_catalog.pg_namespace ns on ns.oid = c.relnamespace
    where ns.nspname = 'public' and c.relkind in ('r', 'p')
      and c.relname not in ('users', 'audit_log', 'client_modules')
      and exists (select 1 from pg_catalog.pg_attribute a
                  where a.attrelid = c.oid and a.attname = 'client_id' and not a.attisdropped)
  loop
    execute format('select count(*) from %s where client_id = $1', t) into n using target;
    if n > 0 then
      raise exception 'Can''t undo: this business already has people or data.' using errcode = 'P0001';
    end if;
  end loop;

  perform set_config('hbs.audit_reason', 'undone: business creation rolled back', true);
  delete from public.client_modules cm where cm.client_id = target;
  delete from public.users u where u.client_id = target;
  delete from public.clients c where c.id = target;
  perform set_config('hbs.audit_reason', '', true);
end
$$;

-- create or replace keeps the grants as they were: foundation_create_client_rows stays
-- callable by the app roles, so they get its plain refusal; the undo stays our side only.

-- ---------------------------------------------------------------------------------------------
-- 6. The views other modules read (docs/DEPENDENCIES.md)
-- ---------------------------------------------------------------------------------------------

-- security_invoker: each view reads through the caller's own row rules, so it only ever shows
-- the signed-in person's business. Read-only to everyone.
create view public.foundation_client_v1 with (security_invoker = true) as
  select c.id, c.name, c.time_zone, c.currency, c.status
  from public.clients c
  where c.id = (select public.foundation_current_client_id());

create view public.foundation_business_v1 with (security_invoker = true) as
  select c.legal_name, c.street, c.city, c.province, c.postal_code, c.country, c.phone,
         c.tax_number, c.tax_registered
  from public.clients c
  where c.id = (select public.foundation_current_client_id());

create view public.foundation_user_v1 with (security_invoker = true) as
  select u.id, u.client_id, u.full_name, u.email, u.role, u.status
  from public.users u
  where u.client_id = (select public.foundation_current_client_id());

revoke all on public.foundation_client_v1, public.foundation_business_v1, public.foundation_user_v1
  from public, anon, authenticated, service_role;
grant select on public.foundation_client_v1, public.foundation_business_v1, public.foundation_user_v1
  to authenticated, service_role;
