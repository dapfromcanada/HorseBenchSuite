-- inventory, slice 5.7: the to-buy list per work order (Derek approved 2026-12-23, "Approve 5.7";
-- SPEC "Slice 5.7", oversight/SPEC_DRAFT_5_7_to_buy.md). Needs foundation's 'buy' permission.
--
-- Adds (add-only):
--   inventory_buy_lines (client data: foundation_protect_table, audited). App users read their own
--     shop's lines and never write them directly: only through the four functions below.
--   inventory_buy_v1   one row per line, for jobs' warnings and the screens (security invoker)
--   inventory_buy_request(work_order_id, item_id, description, qty, unit, needed_by, note) -> line id
--   inventory_buy_order(line_id, vendor_id)
--   inventory_buy_receive(line_id, location_id, qty)
--   inventory_buy_cancel(line_id)
--   inventory_buy_can_request(work_order_id) -> boolean   (the screens' Add button)
--   module_versions inventory 0.5.0
--
-- Who:
--   request: someone on the work order (supervisor or crew, scheduling's work_order_people), or
--     'jobs' (standing in for plan_work_orders, which was never added; as in 5.2 and 5.4). An
--     agent may request.
--   order, receive, cancel: 'buy', and a person (an agent gets "A person has to do this.").
-- Steps only go forward: requested -> ordered -> received; requested or ordered -> cancelled.
-- Receiving a part: a location, then in one save a receive move of what came and a hold (allocate)
-- of it for the work order, the same moves as Receive and "Put parts on this work order". Stock
-- follows today's arithmetic (the hold takes it out of on hand). Fewer than ordered: the line is
-- received for what came and the rest stays as its own ordered line. A plain-words line is only
-- marked received. The part's cost doesn't change.
-- Out means frozen: a part can't be received onto a work order that's out on a tablet (jobs'
-- sentence), as with every other hold; plain-words lines can.
--
-- New words (for the overseer): "Only the people on this work order can ask for parts.",
-- "Pick a part or type what's needed.", "You can't order parts. Ask an admin to turn it on for you.",
-- "This line was already received. Use Count to fix stock." (all in the approved spec);
-- "This line was cancelled.", "Choose a location." (the screens' words, now also the database's),
-- "Use the To buy list to change it." (a direct write to the table).

-- ---------------------------------------------------------------------------------------------
-- 1. The table
-- ---------------------------------------------------------------------------------------------

create table public.inventory_buy_lines (
  id                   uuid primary key default gen_random_uuid(),
  client_id            uuid not null references public.clients (id),
  work_order_id        uuid not null references public.work_orders (id),
  item_id              uuid references public.inventory_items (id),
  description          text,
  qty                  numeric not null,
  unit                 text not null default 'each',
  vendor_id            uuid references public.vendors (id),
  needed_by            date,
  note                 text,
  status               text not null default 'requested',
  requested_by         uuid references public.users (id),
  requested_at         timestamptz not null default now(),
  ordered_by           uuid references public.users (id),
  ordered_at           timestamptz,
  received_by          uuid references public.users (id),
  received_at          timestamptz,
  received_location_id uuid references public.inventory_locations (id),
  receive_move_id      uuid references public.inventory_moves (id),
  cancelled_by         uuid references public.users (id),
  cancelled_at         timestamptz,
  constraint inventory_buy_lines_status check (status in ('requested', 'ordered', 'received', 'cancelled')),
  constraint inventory_buy_lines_what check (item_id is not null or nullif(btrim(description), '') is not null),
  constraint inventory_buy_lines_qty check (qty > 0)
);

create index inventory_buy_lines_client_idx on public.inventory_buy_lines (client_id, status);
create index inventory_buy_lines_work_order_idx on public.inventory_buy_lines (work_order_id);

select public.foundation_protect_table('public.inventory_buy_lines');

create trigger foundation_audit after insert or update or delete on public.inventory_buy_lines
  for each row execute function public.foundation_audit();

-- Read: everyone in the business (row rules). Write: only the functions below (as their owner),
-- like scheduling's work_order_people. For everyone, our side and the seed included: the work
-- order, part, vendor, location and move are this row's business.
create function public.inventory_buy_lines_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    raise exception 'Use the To buy list to change it.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if not exists (select 1 from public.work_orders w where w.id = new.work_order_id and w.client_id = new.client_id)
     or (new.item_id is not null and not exists
         (select 1 from public.inventory_items i where i.id = new.item_id and i.client_id = new.client_id))
     or (new.vendor_id is not null and not exists
         (select 1 from public.vendors v where v.id = new.vendor_id and v.client_id = new.client_id))
     or (new.received_location_id is not null and not exists
         (select 1 from public.inventory_locations l where l.id = new.received_location_id and l.client_id = new.client_id))
     or (new.receive_move_id is not null and not exists
         (select 1 from public.inventory_moves m where m.id = new.receive_move_id and m.client_id = new.client_id)) then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' then
    new.requested_by := old.requested_by;
    new.requested_at := old.requested_at;
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_buy_lines_rules() from public, anon, authenticated, service_role;

create trigger inventory_buy_rules
  before insert or update or delete on public.inventory_buy_lines
  for each row execute function public.inventory_buy_lines_rules();

-- ---------------------------------------------------------------------------------------------
-- 2. Checks
-- ---------------------------------------------------------------------------------------------

-- Is the signed-in person on the work order (supervisor or crew), or a planner ('jobs')?
create function public.inventory_buy_can_request(work_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null and (
    exists (select 1 from public.scheduling_work_order_people_v1 p
            where p.work_order_id = inventory_buy_can_request.work_order_id and p.user_id = auth.uid())
    or public.foundation_caller_can('jobs'))
$$;
revoke execute on function public.inventory_buy_can_request(uuid) from public, anon;
grant execute on function public.inventory_buy_can_request(uuid) to authenticated, service_role;

-- 'buy' and a person, for order, receive and cancel.
create function public.inventory_buy_check_buyer()
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  perform public.inventory_require_on();
  if not public.foundation_caller_can('buy') then
    raise exception 'You can''t order parts. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  if not public.foundation_caller_is_person() then
    raise exception 'A person has to do this.' using errcode = '42501';
  end if;
end
$$;
revoke execute on function public.inventory_buy_check_buyer() from public, anon, authenticated, service_role;

-- The line, locked, if it is this business's; refuses a line that is received or cancelled.
create function public.inventory_buy_open_line(line_id uuid)
returns public.inventory_buy_lines
language plpgsql
set search_path = ''
as $$
declare
  l public.inventory_buy_lines;
begin
  select * into l from public.inventory_buy_lines b
  where b.id = inventory_buy_open_line.line_id and b.client_id = public.foundation_current_client_id()
  for update;
  if not found then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if l.status = 'received' then
    raise exception 'This line was already received. Use Count to fix stock.' using errcode = '23514';
  end if;
  if l.status = 'cancelled' then
    raise exception 'This line was cancelled.' using errcode = '23514';
  end if;
  return l;
end
$$;
revoke execute on function public.inventory_buy_open_line(uuid) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 3. The four steps
-- ---------------------------------------------------------------------------------------------

create function public.inventory_buy_request(work_order_id uuid, item_id uuid, description text, qty numeric,
                                             unit text, needed_by date, note text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.foundation_current_client_id();
  wo    public.work_order_v1;
  i     public.inventory_items;
  words text := nullif(btrim(inventory_buy_request.description), '');
  new_id uuid;
begin
  perform public.inventory_require_on();
  select * into wo from public.work_order_v1 w where w.id = inventory_buy_request.work_order_id;
  if not found or public.inventory_work_order_job(me, wo.id) is null then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if not public.inventory_buy_can_request(wo.id) then
    raise exception 'Only the people on this work order can ask for parts.' using errcode = '42501';
  end if;
  if wo.status = 'done' then
    raise exception 'This work order is done. Parts can''t be added now.' using errcode = '23514';
  end if;
  if wo.status = 'cancelled' then
    raise exception 'This work order is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
  if inventory_buy_request.item_id is null and words is null then
    raise exception 'Pick a part or type what''s needed.' using errcode = '23514';
  end if;
  if inventory_buy_request.item_id is not null then
    i := public.inventory_own_item(me, inventory_buy_request.item_id);
    perform public.inventory_check_qty(i, inventory_buy_request.qty);
  elsif inventory_buy_request.qty is null or inventory_buy_request.qty <= 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  insert into public.inventory_buy_lines (client_id, work_order_id, item_id, description, qty, unit, needed_by, note,
                                          status, requested_by, requested_at)
  values (me, wo.id, i.id, case when i.id is null then words end, inventory_buy_request.qty,
          coalesce(i.unit, nullif(btrim(inventory_buy_request.unit), ''), 'each'), inventory_buy_request.needed_by,
          nullif(btrim(inventory_buy_request.note), ''), 'requested', auth.uid(), now())
  returning id into new_id;
  return new_id;
end
$$;

-- Requested (or ordered again, to change the vendor) -> ordered. The vendor is optional.
create function public.inventory_buy_order(line_id uuid, vendor_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l public.inventory_buy_lines;
begin
  perform public.inventory_buy_check_buyer();
  l := public.inventory_buy_open_line(inventory_buy_order.line_id);
  perform public.customers_check_vendor(l.client_id, inventory_buy_order.vendor_id);
  update public.inventory_buy_lines b
  set status = 'ordered', vendor_id = inventory_buy_order.vendor_id,
      ordered_by = coalesce(case when l.status = 'ordered' then l.ordered_by end, auth.uid()),
      ordered_at = coalesce(case when l.status = 'ordered' then l.ordered_at end, now())
  where b.id = l.id;
end
$$;

-- Requested or ordered -> received. qty: how many came (null = all of it). A part: into the
-- location and held for the work order, in this one save; fewer than the line: the rest stays as
-- its own ordered line.
create function public.inventory_buy_receive(line_id uuid, location_id uuid, qty numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l    public.inventory_buy_lines;
  came numeric;
  i    public.inventory_items;
  job  uuid;
  mv   uuid;
begin
  perform public.inventory_buy_check_buyer();
  l := public.inventory_buy_open_line(inventory_buy_receive.line_id);
  came := coalesce(inventory_buy_receive.qty, l.qty);
  if came <= 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;

  if l.item_id is not null then
    if inventory_buy_receive.location_id is null then
      raise exception 'Choose a location.' using errcode = '23514';
    end if;
    if not exists (select 1 from public.inventory_locations x
                   where x.id = inventory_buy_receive.location_id and x.client_id = l.client_id) then
      raise exception 'That part isn''t in this business.' using errcode = '42501';
    end if;
    i := public.inventory_own_item(l.client_id, l.item_id);
    perform 1 from public.inventory_items x where x.id = i.id for update;
    perform public.inventory_check_qty(i, came);
    -- The work order: this business's, not out on a tablet, still open or scheduled.
    job := public.inventory_buy_work_order(l.client_id, l.work_order_id);
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, reason, by_user_id)
    values (l.client_id, i.id, 'receive', came, inventory_buy_receive.location_id, 'From the to-buy list', auth.uid())
    returning id into mv;
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, reason, by_user_id)
    values (l.client_id, i.id, 'allocate', came, inventory_buy_receive.location_id, job, l.work_order_id,
            'From the to-buy list', auth.uid());
  end if;

  if came < l.qty then
    insert into public.inventory_buy_lines (client_id, work_order_id, item_id, description, qty, unit, vendor_id,
                                            needed_by, note, status, requested_by, requested_at, ordered_by, ordered_at)
    values (l.client_id, l.work_order_id, l.item_id, l.description, l.qty - came, l.unit, l.vendor_id,
            l.needed_by, l.note, 'ordered', l.requested_by, l.requested_at,
            coalesce(l.ordered_by, auth.uid()), coalesce(l.ordered_at, now()));
  end if;
  update public.inventory_buy_lines b
  set status = 'received', qty = came, received_by = auth.uid(), received_at = now(),
      received_location_id = case when l.item_id is not null then inventory_buy_receive.location_id end,
      receive_move_id = mv
  where b.id = l.id;
end
$$;

-- Requested or ordered -> cancelled.
create function public.inventory_buy_cancel(line_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  l public.inventory_buy_lines;
begin
  perform public.inventory_buy_check_buyer();
  l := public.inventory_buy_open_line(inventory_buy_cancel.line_id);
  update public.inventory_buy_lines b
  set status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
  where b.id = l.id;
end
$$;

-- The work order a received part is held for: this business's, not out, not done or cancelled
-- (the same checks as "Put parts on this work order", without the stock permission: 'buy' was
-- checked). Returns the job id.
create function public.inventory_buy_work_order(client_id uuid, work_order_id uuid, out job_id uuid)
language plpgsql
set search_path = ''
as $$
declare
  wo_status  text;
  job_status text;
  msg        text;
begin
  select w.job_id, w.status into inventory_buy_work_order.job_id, wo_status
  from public.work_order_v1 w where w.id = inventory_buy_work_order.work_order_id;
  select j.status into job_status from public.jobs j
  where j.id = inventory_buy_work_order.job_id and j.client_id = inventory_buy_work_order.client_id
  for share;
  if job_status is null then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if job_status = 'checked_out' then
    raise exception '%', coalesce(public.jobs_out_message(inventory_buy_work_order.job_id),
                                  'This job is out on a tablet. Recall it first.') using errcode = '23514';
  end if;
  msg := public.jobs_work_order_out_message(inventory_buy_work_order.work_order_id);
  if msg is not null then
    raise exception '%', msg using errcode = '23514';
  end if;
  if wo_status = 'done' then
    raise exception 'This work order is done. Parts can''t be added now.' using errcode = '23514';
  end if;
  if wo_status = 'cancelled' then
    raise exception 'This work order is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
end
$$;
revoke execute on function public.inventory_buy_work_order(uuid, uuid) from public, anon, authenticated, service_role;

revoke execute on function public.inventory_buy_request(uuid, uuid, text, numeric, text, date, text) from public, anon, service_role;
revoke execute on function public.inventory_buy_order(uuid, uuid) from public, anon, service_role;
revoke execute on function public.inventory_buy_receive(uuid, uuid, numeric) from public, anon, service_role;
revoke execute on function public.inventory_buy_cancel(uuid) from public, anon, service_role;
grant execute on function public.inventory_buy_request(uuid, uuid, text, numeric, text, date, text) to authenticated;
grant execute on function public.inventory_buy_order(uuid, uuid) to authenticated;
grant execute on function public.inventory_buy_receive(uuid, uuid, numeric) to authenticated;
grant execute on function public.inventory_buy_cancel(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. The view (jobs' warnings, the To buy tab and page)
-- ---------------------------------------------------------------------------------------------

-- One row per line of the caller's business (row rules). `what`: the part's name, or the words.
create view public.inventory_buy_v1 with (security_invoker = true) as
  select b.id, b.work_order_id, w.job_id, w.job_number, w.number as work_order_number, w.title as work_order_title,
         b.item_id, i.part_number, coalesce(i.name, b.description) as what, b.description, b.qty, b.unit,
         b.vendor_id, v.name as vendor_name, b.needed_by, b.note, b.status,
         b.requested_by, rq.full_name as requested_by_name, b.requested_at,
         b.ordered_by, b.ordered_at, b.received_by, b.received_at,
         b.received_location_id, l.name as received_location_name, b.receive_move_id,
         b.cancelled_by, b.cancelled_at
  from public.inventory_buy_lines b
  join public.work_order_v1 w on w.id = b.work_order_id
  left join public.inventory_items i on i.id = b.item_id
  left join public.customers_vendor_v1 v on v.id = b.vendor_id
  left join public.foundation_user_v1 rq on rq.id = b.requested_by
  left join public.inventory_locations l on l.id = b.received_location_id;

revoke all on public.inventory_buy_v1 from public, anon, authenticated, service_role;
grant select on public.inventory_buy_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 5. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.5.0', updated_at = now() where module = 'inventory';
