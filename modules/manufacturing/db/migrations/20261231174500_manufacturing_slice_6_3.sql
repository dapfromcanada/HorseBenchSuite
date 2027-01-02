-- Manufacturing, slice 6.3 (modules/manufacturing/SPEC.md, overseer 2026-12-31 under Derek's go-ahead).
--
-- A small job shop records what a product is made of (bill of materials) and how it's made
-- (routing), opens a production order, sees which parts are short, and on finishing takes the
-- parts out of stock and adds the made product, through inventory's inventory_production_finish.
--
--   Tables (client data, foundation_protect_table): mfg_products, mfg_bom_lines,
--   mfg_routing_steps, mfg_orders, mfg_order_steps.
--   Planning (products, bills, routings, orders): the add-on on, a person (not an agent), and
--   foundation_caller_can('manufacturing') (admin always; office on, tech off by default).
--   Marking a step done: anyone in the business, a person; a missing certification warns.
--   Functions: mfg_material_check, mfg_start_order, mfg_finish_order, mfg_cancel_order,
--   mfg_mark_step_done, manufacturing_setup_status. View: mfg_orders_v1.
--   Our side (migrations, the seed: foundation_request_is_app() false) skips the who-may checks,
--   never the data checks (own business, loops, levels, quantities).
--   Version 0.1.0.

-- ---------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------

create table public.mfg_products (
  id          uuid primary key default gen_random_uuid(),
  client_id   uuid not null references public.clients (id),
  part_id     uuid not null references public.inventory_items (id),
  notes       text,
  archived_at timestamptz,
  created_by  uuid references public.users (id),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint mfg_products_part_key unique (client_id, part_id)
);

create table public.mfg_bom_lines (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients (id),
  product_id uuid not null references public.mfg_products (id),
  part_id    uuid not null references public.inventory_items (id),
  qty        numeric not null,
  position   integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint mfg_bom_lines_qty check (qty > 0 and qty = round(qty, 3))
);
create index mfg_bom_lines_product_idx on public.mfg_bom_lines (product_id);
create index mfg_bom_lines_part_idx on public.mfg_bom_lines (client_id, part_id);

create table public.mfg_routing_steps (
  id               uuid primary key default gen_random_uuid(),
  client_id        uuid not null references public.clients (id),
  product_id       uuid not null references public.mfg_products (id),
  position         integer not null default 0,
  name             text not null,
  setup_minutes    integer not null default 0,
  run_minutes_each numeric not null default 0,
  cert_type_id     uuid references public.certification_kinds (id),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint mfg_routing_steps_name check (char_length(btrim(name)) between 1 and 60),
  constraint mfg_routing_steps_minutes check (setup_minutes >= 0 and run_minutes_each >= 0)
);
create index mfg_routing_steps_product_idx on public.mfg_routing_steps (product_id);

create table public.mfg_orders (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients (id),
  number     integer not null,
  product_id uuid not null references public.mfg_products (id),
  qty        numeric not null,
  due_on     date,
  job_id     uuid references public.jobs (id),
  status     text not null default 'planned',
  started_at timestamptz,
  done_at    timestamptz,
  done_by    uuid references public.users (id),
  created_by uuid references public.users (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint mfg_orders_number_key unique (client_id, number),
  constraint mfg_orders_number check (number >= 5001),
  constraint mfg_orders_qty check (qty > 0 and qty = round(qty, 3)),
  constraint mfg_orders_status check (status in ('planned', 'started', 'done', 'cancelled')),
  constraint mfg_orders_done check ((status = 'done') = (done_at is not null))
);
create index mfg_orders_product_idx on public.mfg_orders (product_id);
create index mfg_orders_job_idx on public.mfg_orders (job_id) where job_id is not null;

create table public.mfg_order_steps (
  id         uuid primary key default gen_random_uuid(),
  client_id  uuid not null references public.clients (id),
  order_id   uuid not null references public.mfg_orders (id),
  step_id    uuid not null references public.mfg_routing_steps (id),
  person_id  uuid references public.users (id),
  done_at    timestamptz,
  warnings   jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  constraint mfg_order_steps_one unique (order_id, step_id),
  constraint mfg_order_steps_warnings check (jsonb_typeof(warnings) = 'array')
);

select public.foundation_protect_table('public.mfg_products');
select public.foundation_protect_table('public.mfg_bom_lines');
select public.foundation_protect_table('public.mfg_routing_steps');
select public.foundation_protect_table('public.mfg_orders');
select public.foundation_protect_table('public.mfg_order_steps');

-- ---------------------------------------------------------------------------------------------
-- 2. Who may: helpers
-- ---------------------------------------------------------------------------------------------

-- Is this an app user's own write (not our side, and not one of this module's security definer
-- functions, which run as their owner)?
create function public.mfg_direct_app_write()
returns boolean
language sql
stable
set search_path = ''
as $$
  select public.foundation_request_is_app() and current_user in ('anon', 'authenticated')
$$;

create function public.mfg_require_on()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_module_is_on('manufacturing') then
    raise exception 'Manufacturing isn''t turned on for your business.' using errcode = '42501';
  end if;
end
$$;

create function public.mfg_require_person()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
end
$$;

-- Planning: products, bills, routings, orders.
create function public.mfg_require_planner()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  perform public.mfg_require_on();
  perform public.mfg_require_person();
  if not public.foundation_caller_can('manufacturing') then
    raise exception 'You can''t plan production. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
end
$$;

-- Another module's row in this business? Read past the row rules (our side has no signed-in
-- business), always filtered on the business named. The row triggers run as the person, so these
-- are callable by them; for an app request the business named must be the caller's own, so
-- nothing here says anything about another business.
create function public.mfg_may_read(client uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select not public.foundation_request_is_app() or client = public.foundation_current_client_id()
$$;
create function public.mfg_part_in(client uuid, part uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.inventory_items i where i.id = part and i.client_id = client) and public.mfg_may_read(client)
$$;
create function public.mfg_job_in(client uuid, job uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.jobs j where j.id = job and j.client_id = client) and public.mfg_may_read(client)
$$;
create function public.mfg_cert_in(client uuid, kind uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.certification_kinds k where k.id = kind and k.client_id = client) and public.mfg_may_read(client)
$$;
revoke execute on function public.mfg_part_in(uuid, uuid), public.mfg_job_in(uuid, uuid), public.mfg_cert_in(uuid, uuid)
  from public, anon;

-- 1.500 -> 1.5, 16.000 -> 16
create function public.mfg_qty_words(n numeric)
returns text
language sql
immutable
set search_path = ''
as $$
  select trim_scale(n)::text
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. Bills: loops and levels
-- ---------------------------------------------------------------------------------------------

-- How many made products deep a product's bill goes, counting itself (a bill of plain parts: 1).
create function public.mfg_levels_down(client uuid, product uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  with recursive tree(product_id, depth, path) as (
    select product, 1, array[product] where public.mfg_may_read(client)
    union all
    select p.id, t.depth + 1, t.path || p.id
    from tree t
    join public.mfg_bom_lines l on l.product_id = t.product_id and l.client_id = client
    join public.mfg_products p on p.part_id = l.part_id and p.client_id = client
    where not p.id = any(t.path) and t.depth < 50
  )
  select max(depth) from tree
$$;

-- How many made products high a product sits, counting itself (used in no bill: 1).
create function public.mfg_levels_up(client uuid, product uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  with recursive tree(product_id, depth, path) as (
    select product, 1, array[product] where public.mfg_may_read(client)
    union all
    select l.product_id, t.depth + 1, t.path || l.product_id
    from tree t
    join public.mfg_products p on p.id = t.product_id
    join public.mfg_bom_lines l on l.part_id = p.part_id and l.client_id = client
    where not l.product_id = any(t.path) and t.depth < 50
  )
  select max(depth) from tree
$$;

-- Would a line putting `part` in `product`'s bill make a product part of itself?
create function public.mfg_makes_loop(client uuid, product uuid, part uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with recursive below(part_id, path) as (
    select part, array[part] where public.mfg_may_read(client)
    union all
    select l.part_id, b.path || l.part_id
    from below b
    join public.mfg_products p on p.part_id = b.part_id and p.client_id = client
    join public.mfg_bom_lines l on l.product_id = p.id and l.client_id = client
    where not l.part_id = any(b.path)
  )
  select exists (select 1 from below b join public.mfg_products top on top.id = product
                 where b.part_id = top.part_id)
$$;
revoke execute on function public.mfg_levels_down(uuid, uuid), public.mfg_levels_up(uuid, uuid),
                           public.mfg_makes_loop(uuid, uuid, uuid)
  from public, anon;

-- ---------------------------------------------------------------------------------------------
-- 4. Row rules (triggers; named after foundation's _foundation_client_id, so client_id is set)
-- ---------------------------------------------------------------------------------------------

create function public.mfg_products_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.mfg_direct_app_write() then
    perform public.mfg_require_planner();
    if tg_op = 'DELETE' then
      raise exception 'Archive the product instead.' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if tg_op = 'INSERT' then
    if not public.mfg_part_in(new.client_id, new.part_id) then
      raise exception 'That part isn''t in this business.' using errcode = '42501';
    end if;
    if exists (select 1 from public.mfg_products p where p.client_id = new.client_id and p.part_id = new.part_id) then
      raise exception 'That part is already a product.' using errcode = '23505';
    end if;
    if public.foundation_request_is_app() then
      new.created_by := auth.uid();
    end if;
    new.created_at := now();
  else
    if new.part_id is distinct from old.part_id then
      raise exception 'A product''s part can''t change. Add a new product instead.' using errcode = '23514';
    end if;
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end
$$;
create trigger mfg_products_rules before insert or update or delete on public.mfg_products
  for each row execute function public.mfg_products_rules();

create function public.mfg_product_in(client uuid, product uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.mfg_products p where p.id = product and p.client_id = client) and public.mfg_may_read(client)
$$;
revoke execute on function public.mfg_product_in(uuid, uuid) from public, anon;

create function public.mfg_bom_lines_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  up   integer;
  down integer;
begin
  if public.mfg_direct_app_write() then
    perform public.mfg_require_planner();
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if not public.mfg_product_in(new.client_id, new.product_id) then
    raise exception 'That product isn''t in this business.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and new.product_id is distinct from old.product_id then
    raise exception 'A line can''t move to another product.' using errcode = '23514';
  end if;
  if not public.mfg_part_in(new.client_id, new.part_id) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if new.qty is null or new.qty <= 0 or new.qty <> round(new.qty, 3) then
    raise exception 'Enter a quantity above 0.' using errcode = '23514';
  end if;
  -- One bill change at a time per business, so two saves can't make a loop between them.
  perform pg_advisory_xact_lock(hashtext('mfg_bom'), hashtext(new.client_id::text));
  if public.mfg_makes_loop(new.client_id, new.product_id, new.part_id) then
    raise exception 'A product can''t be part of itself.' using errcode = '23514';
  end if;
  select coalesce(public.mfg_levels_up(new.client_id, new.product_id), 1) into up;
  select coalesce((select public.mfg_levels_down(new.client_id, p.id) from public.mfg_products p
                   where p.client_id = new.client_id and p.part_id = new.part_id), 0) into down;
  if up + down > 5 then
    raise exception 'Keep a bill to 5 levels or fewer.' using errcode = '23514';
  end if;
  if tg_op = 'INSERT' then
    new.created_at := now();
    if new.position = 0 then
      select coalesce(max(l.position), 0) + 1 into new.position
      from public.mfg_bom_lines l where l.product_id = new.product_id;
    end if;
  else
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end
$$;
create trigger mfg_bom_lines_rules before insert or update or delete on public.mfg_bom_lines
  for each row execute function public.mfg_bom_lines_rules();

create function public.mfg_routing_steps_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.mfg_direct_app_write() then
    perform public.mfg_require_planner();
  end if;
  if tg_op = 'DELETE' then
    if exists (select 1 from public.mfg_order_steps s where s.step_id = old.id) then
      raise exception 'That step is on a production order, so it can''t be removed.' using errcode = '23503';
    end if;
    return old;
  end if;
  if not public.mfg_product_in(new.client_id, new.product_id) then
    raise exception 'That product isn''t in this business.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and new.product_id is distinct from old.product_id then
    raise exception 'A step can''t move to another product.' using errcode = '23514';
  end if;
  new.name := btrim(coalesce(new.name, ''));
  if char_length(new.name) not between 1 and 60 then
    raise exception 'Name the step in 60 characters or fewer.' using errcode = '23514';
  end if;
  if new.setup_minutes is null or new.setup_minutes < 0 or new.run_minutes_each is null or new.run_minutes_each < 0 then
    raise exception 'Enter minutes of 0 or more.' using errcode = '23514';
  end if;
  if new.cert_type_id is not null and not public.mfg_cert_in(new.client_id, new.cert_type_id) then
    raise exception 'That certification isn''t in this business.' using errcode = '42501';
  end if;
  if tg_op = 'INSERT' then
    new.created_at := now();
    if new.position = 0 then
      select coalesce(max(s.position), 0) + 1 into new.position
      from public.mfg_routing_steps s where s.product_id = new.product_id;
    end if;
  else
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end
$$;
create trigger mfg_routing_steps_rules before insert or update or delete on public.mfg_routing_steps
  for each row execute function public.mfg_routing_steps_rules();

create function public.mfg_orders_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  direct boolean := public.mfg_direct_app_write();
  prod   public.mfg_products;
begin
  if direct then
    perform public.mfg_require_planner();
    if tg_op = 'DELETE' then
      raise exception 'Cancel the order instead.' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if new.qty is null or new.qty <= 0 or new.qty <> round(new.qty, 3) then
    raise exception 'Enter a quantity above 0.' using errcode = '23514';
  end if;
  if new.job_id is not null and (tg_op = 'INSERT' or new.job_id is distinct from old.job_id)
     and not public.mfg_job_in(new.client_id, new.job_id) then
    raise exception 'That job isn''t in this business.' using errcode = '42501';
  end if;

  if tg_op = 'INSERT' then
    select p.* into prod from public.mfg_products p where p.id = new.product_id and p.client_id = new.client_id;
    if prod.id is null then
      raise exception 'That product isn''t in this business.' using errcode = '42501';
    end if;
    if prod.archived_at is not null then
      raise exception 'That product is archived.' using errcode = '23514';
    end if;
    -- Numbers per business from 5001, one at a time.
    perform pg_advisory_xact_lock(hashtext('mfg_order_no'), hashtext(new.client_id::text));
    if direct or new.number is null then
      select greatest(coalesce(max(o.number), 5000) + 1, 5001) into new.number
      from public.mfg_orders o where o.client_id = new.client_id;
    end if;
    if direct then
      new.status := 'planned';
      new.started_at := null;
      new.done_at := null;
      new.done_by := null;
    end if;
    if public.foundation_request_is_app() then
      new.created_by := auth.uid();
    end if;
    new.created_at := now();
  else
    if old.status in ('done', 'cancelled') then
      raise exception 'A done order can''t change.' using errcode = '23514';
    end if;
    if direct and (new.status is distinct from old.status or new.started_at is distinct from old.started_at
                   or new.done_at is distinct from old.done_at or new.done_by is distinct from old.done_by) then
      raise exception 'Use Start, Finish or Cancel to change an order''s status.' using errcode = '42501';
    end if;
    if new.number is distinct from old.number or new.product_id is distinct from old.product_id then
      raise exception 'An order''s number and product can''t change.' using errcode = '23514';
    end if;
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end
$$;
-- number is set by the trigger (an app insert leaves it out; NOT NULL is checked after it).
create trigger mfg_orders_rules before insert or update or delete on public.mfg_orders
  for each row execute function public.mfg_orders_rules();

create function public.mfg_order_steps_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.mfg_direct_app_write() then
    perform public.mfg_require_on();
    raise exception 'Steps are recorded with the Done button.' using errcode = '42501';
  end if;
  return coalesce(new, old);
end
$$;
create trigger mfg_order_steps_rules before insert or update or delete on public.mfg_order_steps
  for each row execute function public.mfg_order_steps_rules();

-- ---------------------------------------------------------------------------------------------
-- 5. The bill exploded, and the material check
-- ---------------------------------------------------------------------------------------------

-- Every plain part needed for the whole order, through all levels. A line whose part is a made
-- product with a bill is made from its own parts; a made product with no bill is taken as a
-- part. Private: callers check the business first.
create function public.mfg_explode(client uuid, product uuid, qty numeric)
returns table (part_id uuid, needed numeric)
language sql
stable
security definer
set search_path = ''
as $$
  with recursive tree(part_id, qty, path, made) as (
    select l.part_id, l.qty * mfg_explode.qty, array[product],
           exists (select 1 from public.mfg_products p join public.mfg_bom_lines x on x.product_id = p.id
                   where p.part_id = l.part_id and p.client_id = client)
    from public.mfg_bom_lines l
    where l.product_id = product and l.client_id = client
    union all
    select l.part_id, l.qty * t.qty, t.path || p.id,
           exists (select 1 from public.mfg_products p2 join public.mfg_bom_lines x on x.product_id = p2.id
                   where p2.part_id = l.part_id and p2.client_id = client)
    from tree t
    join public.mfg_products p on p.part_id = t.part_id and p.client_id = client
    join public.mfg_bom_lines l on l.product_id = p.id and l.client_id = client
    where t.made and not p.id = any(t.path) and array_length(t.path, 1) <= 5
  )
  select t.part_id, sum(t.qty) from tree t where not t.made group by t.part_id
$$;
revoke execute on function public.mfg_explode(uuid, uuid, numeric) from public, anon, authenticated, service_role;

-- The caller's own production order, or "That production order isn't in this business."
-- (Comment corrected 2027-01-01, audit E3. The text here before described the stock read in
-- mfg_check_rows, wrongly, as "read as the person". That function is security definer and now
-- reads inventory_part_stock(client, parts): see 20270101190000_manufacturing_part_stock.sql.)
create function public.mfg_order_in(order_id uuid)
returns public.mfg_orders
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  o public.mfg_orders;
begin
  select * into o from public.mfg_orders x
  where x.id = mfg_order_in.order_id and x.client_id = public.foundation_current_client_id();
  if o.id is null then
    raise exception 'That production order isn''t in this business.' using errcode = '42501';
  end if;
  return o;
end
$$;
revoke execute on function public.mfg_order_in(uuid) from public, anon, authenticated, service_role;

-- The check itself, without the who-may checks (for the view and the functions).
create function public.mfg_check_rows(client uuid, order_id uuid)
returns table (part_id uuid, part_number text, part_name text, unit text, needed numeric, in_stock numeric, short numeric)
language sql
stable
security definer
set search_path = ''
as $$
  select e.part_id, i.part_number, i.name, i.unit, e.needed,
         s.have, greatest(e.needed - greatest(s.have, 0), 0)
  from public.mfg_orders o
  cross join lateral public.mfg_explode(o.client_id, o.product_id, o.qty) e
  join public.inventory_items i on i.id = e.part_id and i.client_id = o.client_id
  cross join lateral (select coalesce(sum(v.on_hand), 0) as have
                      from public.inventory_item_v1 v where v.id = e.part_id) s
  where o.id = mfg_check_rows.order_id and o.client_id = client
  order by lower(i.part_number), i.id
$$;
revoke execute on function public.mfg_check_rows(uuid, uuid) from public, anon, authenticated, service_role;

create function public.mfg_material_check(order_id uuid)
returns table (part_id uuid, part_number text, part_name text, unit text, needed numeric, in_stock numeric, short numeric)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  o public.mfg_orders;
begin
  perform public.mfg_require_on();
  o := public.mfg_order_in(mfg_material_check.order_id);
  return query select * from public.mfg_check_rows(o.client_id, o.id);
end
$$;
revoke execute on function public.mfg_material_check(uuid) from public, anon;
grant execute on function public.mfg_material_check(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. Start, finish, cancel, mark a step done
-- ---------------------------------------------------------------------------------------------

-- planned -> started. Short parts warn, never block: returns one "Short: ..." per short part.
create function public.mfg_start_order(order_id uuid)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.mfg_orders;
  warnings text[];
begin
  perform public.mfg_require_planner();
  o := public.mfg_order_in(mfg_start_order.order_id);
  select * into o from public.mfg_orders x where x.id = o.id for update;
  if o.status <> 'planned' then
    raise exception 'A done order can''t change.' using errcode = '23514';
  end if;
  if not exists (select 1 from public.mfg_bom_lines l where l.product_id = o.product_id and l.client_id = o.client_id) then
    raise exception 'Add the parts this product is made of first.' using errcode = '23514';
  end if;
  insert into public.mfg_order_steps (client_id, order_id, step_id)
  select o.client_id, o.id, s.id from public.mfg_routing_steps s
  where s.product_id = o.product_id and s.client_id = o.client_id
  order by s.position, s.id;
  update public.mfg_orders set status = 'started', started_at = now() where id = o.id;
  select coalesce(array_agg(format('Short: %s needs %s, %s in stock.', c.part_number,
                                   public.mfg_qty_words(c.needed), public.mfg_qty_words(greatest(c.in_stock, 0)))
                            order by lower(c.part_number)), '{}')
  into warnings
  from public.mfg_check_rows(o.client_id, o.id) c where c.short > 0;
  return warnings;
end
$$;

-- started -> done. All or nothing: refused while any part is short; inventory takes every part
-- out and adds the made quantity in (inventory_production_finish, exactly once per order).
create function public.mfg_finish_order(order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  o     public.mfg_orders;
  made  uuid;
  short record;
  lines jsonb;
begin
  perform public.mfg_require_planner();
  o := public.mfg_order_in(mfg_finish_order.order_id);
  select * into o from public.mfg_orders x where x.id = o.id for update;
  if o.status <> 'started' then
    raise exception 'A done order can''t change.' using errcode = '23514';
  end if;
  select c.part_number, c.short into short
  from public.mfg_check_rows(o.client_id, o.id) c where c.short > 0
  order by lower(c.part_number) limit 1;
  if short.part_number is not null then
    raise exception 'You can''t finish this: % is short by %.', short.part_number, public.mfg_qty_words(short.short)
      using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('item_id', e.part_id, 'qty', e.needed)), '[]'::jsonb) into lines
  from public.mfg_explode(o.client_id, o.product_id, o.qty) e;
  select p.part_id into made from public.mfg_products p where p.id = o.product_id;
  perform public.inventory_production_finish(o.id, o.number, lines, made, o.qty, null);
  update public.mfg_orders set status = 'done', done_at = now(), done_by = auth.uid() where id = o.id;
end
$$;

-- planned or started -> cancelled. Nothing moves.
create function public.mfg_cancel_order(order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.mfg_orders;
begin
  perform public.mfg_require_planner();
  o := public.mfg_order_in(mfg_cancel_order.order_id);
  select * into o from public.mfg_orders x where x.id = o.id for update;
  if o.status not in ('planned', 'started') then
    raise exception 'A done order can''t change.' using errcode = '23514';
  end if;
  update public.mfg_orders set status = 'cancelled' where id = o.id;
end
$$;

-- Anyone in the business (a person) marks a step done. A step's certification warns, never
-- blocks: "<First name> isn't certified for <cert>." is returned and kept on the step.
create function public.mfg_mark_step_done(order_step_id uuid)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.foundation_current_client_id();
  st    public.mfg_order_steps;
  o     public.mfg_orders;
  step  public.mfg_routing_steps;
  first text;
  w     text[] := '{}';
  prob  record;
begin
  perform public.mfg_require_on();
  perform public.mfg_require_person();
  select * into st from public.mfg_order_steps s
  where s.id = mfg_mark_step_done.order_step_id and s.client_id = me for update;
  if st.id is null then
    raise exception 'That production order isn''t in this business.' using errcode = '42501';
  end if;
  select * into o from public.mfg_orders x where x.id = st.order_id;
  if o.status <> 'started' then
    raise exception 'A done order can''t change.' using errcode = '23514';
  end if;
  if st.done_at is not null then
    raise exception 'That step is already done.' using errcode = '23514';
  end if;
  select * into step from public.mfg_routing_steps s where s.id = st.step_id;
  if step.cert_type_id is not null then
    select split_part(btrim(n.full_name), ' ', 1) into first
    from public.foundation_person_name_v1 n where n.user_id = auth.uid();
    for prob in
      select m.kind_name, k.name
      from public.people_missing_certifications(auth.uid(), array[step.cert_type_id],
                                                public.foundation_client_today(me)) m
      left join public.certification_kinds k on k.id = step.cert_type_id and k.client_id = me
    loop
      w := w || format('%s isn''t certified for %s.', coalesce(first, 'This person'), coalesce(prob.kind_name, prob.name));
      exit;
    end loop;
  end if;
  update public.mfg_order_steps
  set person_id = auth.uid(), done_at = now(), warnings = to_jsonb(w)
  where id = st.id;
  return w;
end
$$;

revoke execute on function public.mfg_start_order(uuid), public.mfg_finish_order(uuid), public.mfg_cancel_order(uuid),
                           public.mfg_mark_step_done(uuid)
  from public, anon;
grant execute on function public.mfg_start_order(uuid), public.mfg_finish_order(uuid), public.mfg_cancel_order(uuid),
                          public.mfg_mark_step_done(uuid)
  to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. The orders view, for jobs' Job page and the order list
-- ---------------------------------------------------------------------------------------------

-- Own business only (security invoker: the row rules of mfg_orders and the readers below).
-- short_parts: how many parts are short now, for planned and started orders (null otherwise).
create function public.mfg_short_count(order_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.mfg_check_rows(public.foundation_current_client_id(), order_id) c where c.short > 0
$$;
revoke execute on function public.mfg_short_count(uuid) from public, anon;
grant execute on function public.mfg_short_count(uuid) to authenticated, service_role;

create view public.mfg_orders_v1 with (security_invoker = true) as
  select o.id, o.number, o.product_id, i.part_number as product_part_number, i.name as product_name,
         o.qty, o.status, o.due_on, o.job_id, j.number as job_number,
         o.started_at, o.done_at, o.created_at,
         case when o.status in ('planned', 'started') then public.mfg_short_count(o.id) end as short_parts
  from public.mfg_orders o
  join public.mfg_products p on p.id = o.product_id
  left join lateral (select v.part_number, v.name from public.inventory_item_v1 v where v.id = p.part_id limit 1) i on true
  left join public.jobs_job_v1 j on j.id = o.job_id;

revoke all on public.mfg_orders_v1 from public, anon, authenticated, service_role;
grant select on public.mfg_orders_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 8. Setup step and the module row
-- ---------------------------------------------------------------------------------------------

create function public.manufacturing_setup_status()
returns table (done boolean, missing text[])
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if me is null then
    return;
  end if;
  if not public.foundation_module_is_on('manufacturing') then
    return query select false, array['Manufacturing isn''t turned on for your business.'];
    return;
  end if;
  if exists (select 1 from public.mfg_products p
             where p.client_id = me and p.archived_at is null
               and exists (select 1 from public.mfg_bom_lines l where l.product_id = p.id)
               and exists (select 1 from public.mfg_routing_steps s where s.product_id = p.id)) then
    return query select true, '{}'::text[];
  else
    return query select false, array['Add the parts this product is made of first.'];
  end if;
end
$$;
revoke execute on function public.manufacturing_setup_status() from public, anon;
grant execute on function public.manufacturing_setup_status() to authenticated, service_role;

select public.foundation_register_setup_step('manufacturing', 'Products to make', false,
                                             array['foundation', 'inventory'], '/m/manufacturing', true);
select public.foundation_mark_module_built('manufacturing');

insert into public.module_versions (module, version) values ('manufacturing', '0.1.0');

-- Table rights: read and write through the row rules above; steps only through the functions.
grant select, insert, update, delete on public.mfg_products, public.mfg_bom_lines, public.mfg_routing_steps,
  public.mfg_orders to authenticated;
grant select on public.mfg_order_steps to authenticated;
revoke all on public.mfg_products, public.mfg_bom_lines, public.mfg_routing_steps, public.mfg_orders,
  public.mfg_order_steps from anon;
