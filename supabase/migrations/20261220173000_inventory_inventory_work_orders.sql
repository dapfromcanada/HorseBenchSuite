-- inventory, slice 5.3: parts per work order (Derek approved 2026-12-20; SPEC "Slice 5.3",
-- oversight/SPEC_DRAFT_5_3_field_work.md). On top of jobs' slice 5.2 (work_orders, work_order_v1).
--
-- Adds (add-only):
--   inventory_moves.work_order_id   for allocate, use and return. Existing job moves -> the job's
--                                   work order 1. A job move saved without one goes on work order 1
--                                   (so every job-level function keeps today's answer); one naming
--                                   a work order of another job is refused: "That work order isn't
--                                   on this job."
--   inventory_allocate_work_order(work_order_id, item_id, qty, location_id) -> move id   (screens; 'stock')
--   inventory_return_work_order(work_order_id, item_id, qty)                              (screens; 'stock')
--   inventory_use_work_order(work_order_id, lines)                                        (screens; 'stock')
--   inventory_packet_work_order_parts(work_order_id) -> jsonb                (jobs' check-out only)
--   inventory_apply_work_order_checkin(checkin_id, work_order_id, lines, outcome)  (jobs' check-in only)
--   inventory_job_parts_v1, inventory_move_v1: a last column, work_order_id
--   module_versions inventory 0.4.0
--
-- The job-level functions now mean work order 1 of the job (today's answers for every job that
-- exists): inventory_allocate / _return / _use put moves on work order 1 and count only its parts;
-- inventory_packet_parts(job_id) carries work order 1's parts; inventory_apply_checkin(.., job_id, ..)
-- uses and returns work order 1's. inventory_job_parts_v1 still covers the whole job, so invoices
-- read the same.
--
-- Out means frozen, per work order: the work-order functions refuse while the job is out (today's
-- check) and, once jobs offers jobs_work_order_out_message(work_order_id), while that work order is
-- out on a tablet (jobs' sentence). Until jobs' function is in the database the second check is
-- skipped (looked up by name, so the two branches can land in either order).
--
-- New words (for the overseer):
--   "That work order isn't on this job."
--   "Only 1 of WO-SK is on this work order." / "Only 2 of WO-SK are on this work order."
--   "This work order is done. Parts can't be added now."
--   "This work order is cancelled. Parts can't be added now."

-- ---------------------------------------------------------------------------------------------
-- 1. The column and today's rows
-- ---------------------------------------------------------------------------------------------

alter table public.inventory_moves add column work_order_id uuid references public.work_orders (id);
create index inventory_moves_work_order_idx on public.inventory_moves (work_order_id);
grant select (work_order_id) on public.inventory_moves to anon, authenticated;

-- Stock history never changes from the app; the move to work orders is our side's, once.
alter table public.inventory_moves disable trigger inventory_rules;
update public.inventory_moves m
set work_order_id = w.id
from public.work_order_v1 w
where w.job_id = m.job_id and w.number = 1 and m.job_id is not null and m.work_order_id is null;
alter table public.inventory_moves enable trigger inventory_rules;

-- Work order 1 of a job (null if it has none).
create function public.inventory_first_work_order(job_id uuid)
returns uuid
language sql
stable
set search_path = ''
as $$
  select w.id from public.work_order_v1 w where w.job_id = inventory_first_work_order.job_id and w.number = 1
$$;
revoke execute on function public.inventory_first_work_order(uuid) from public, anon, authenticated, service_role;

-- A job move goes on a work order of its own job; without one, on work order 1. Fires before the
-- row is saved, for everyone (our side too).
create function public.inventory_moves_work_order_rules()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.job_id is null then
    if new.work_order_id is not null then
      raise exception 'That work order isn''t on this job.' using errcode = '23514';
    end if;
    return new;
  end if;
  if new.work_order_id is null then
    new.work_order_id := public.inventory_first_work_order(new.job_id);
  elsif not exists (select 1 from public.work_order_v1 w where w.id = new.work_order_id and w.job_id = new.job_id) then
    raise exception 'That work order isn''t on this job.' using errcode = '23514';
  end if;
  return new;
end
$$;
revoke execute on function public.inventory_moves_work_order_rules() from public, anon, authenticated, service_role;

create trigger inventory_rules_work_order
  before insert on public.inventory_moves
  for each row execute function public.inventory_moves_work_order_rules();

-- ---------------------------------------------------------------------------------------------
-- 2. Stock arithmetic per work order
-- ---------------------------------------------------------------------------------------------

-- Still allocated to a work order: one row per location with more than 0, the most first.
create function public.inventory_work_order_allocation(client_id uuid, work_order_id uuid, item_id uuid)
returns table (location_id uuid, qty numeric)
language sql
stable
set search_path = ''
as $$
  select m.location_id,
         sum(case m.kind when 'allocate' then m.qty else -m.qty end) as qty
  from public.inventory_moves m
  where m.client_id = inventory_work_order_allocation.client_id
    and m.work_order_id = inventory_work_order_allocation.work_order_id
    and m.item_id = inventory_work_order_allocation.item_id and not m.needs_review
    and m.kind in ('allocate', 'use', 'return')
  group by m.location_id
  having sum(case m.kind when 'allocate' then m.qty else -m.qty end) > 0
  order by 2 desc, m.location_id
$$;
revoke execute on function public.inventory_work_order_allocation(uuid, uuid, uuid) from public, anon, authenticated, service_role;

-- The job-level allocation is work order 1's (today's answer for every job that exists).
create or replace function public.inventory_job_allocation(client_id uuid, job_id uuid, item_id uuid)
returns table (location_id uuid, qty numeric)
language sql
stable
set search_path = ''
as $$
  select x.location_id, x.qty
  from public.inventory_work_order_allocation(inventory_job_allocation.client_id,
         public.inventory_first_work_order(inventory_job_allocation.job_id), inventory_job_allocation.item_id) x
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. The start of every work-order function
-- ---------------------------------------------------------------------------------------------

-- The add-on, stock, a work order of this business (its job locked against a check-out), and
-- "out means frozen". Returns the job id, the job's status and the work order's status.
create function public.inventory_office_work_order(client_id uuid, work_order_id uuid,
                                                   out job_id uuid, out job_status text, out wo_status text)
language plpgsql
set search_path = ''
as $$
declare
  msg text;
begin
  perform public.inventory_require_on();
  perform public.inventory_check_stock();
  select w.job_id, w.status into inventory_office_work_order.job_id, inventory_office_work_order.wo_status
  from public.work_order_v1 w
  where w.id = inventory_office_work_order.work_order_id;
  select j.status into inventory_office_work_order.job_status from public.jobs j
  where j.id = inventory_office_work_order.job_id and j.client_id = inventory_office_work_order.client_id
  for share;
  if inventory_office_work_order.job_status is null then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  if inventory_office_work_order.job_status = 'checked_out' then
    raise exception '%', coalesce(public.jobs_out_message(inventory_office_work_order.job_id),
                                  'This job is out on a tablet. Recall it first.')
      using errcode = '23514';
  end if;
  if to_regprocedure('public.jobs_work_order_out_message(uuid)') is not null then
    execute 'select public.jobs_work_order_out_message($1)' into msg using inventory_office_work_order.work_order_id;
    if msg is not null then
      raise exception '%', msg using errcode = '23514';
    end if;
  end if;
end
$$;
revoke execute on function public.inventory_office_work_order(uuid, uuid) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. The office's functions per work order (Work order page)
-- ---------------------------------------------------------------------------------------------

-- Puts parts on a work order from a location (the job's location when none is named). Refused as
-- inventory_allocate is, plus: the work order done or cancelled.
create function public.inventory_allocate_work_order(work_order_id uuid, item_id uuid, qty numeric, location_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  s   record;
  i   public.inventory_items;
  loc uuid;
  new_id uuid;
begin
  s := public.inventory_office_work_order(me, inventory_allocate_work_order.work_order_id);
  if s.job_status = 'done' then
    raise exception 'This job is done. Parts can''t be added now.' using errcode = '23514';
  end if;
  if s.job_status = 'cancelled' then
    raise exception 'This job is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
  if s.wo_status = 'done' then
    raise exception 'This work order is done. Parts can''t be added now.' using errcode = '23514';
  end if;
  if s.wo_status = 'cancelled' then
    raise exception 'This work order is cancelled. Parts can''t be added now.' using errcode = '23514';
  end if;
  i := public.inventory_own_item(me, inventory_allocate_work_order.item_id);
  perform 1 from public.inventory_items x where x.id = i.id for update;
  loc := public.inventory_pick_location(me, s.job_id, i.id, inventory_allocate_work_order.location_id);
  perform public.inventory_check_qty(i, inventory_allocate_work_order.qty);
  perform public.inventory_check_on_hand(me, i, loc, inventory_allocate_work_order.qty);
  insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, by_user_id)
  values (me, i.id, 'allocate', inventory_allocate_work_order.qty, loc, s.job_id,
          inventory_allocate_work_order.work_order_id, auth.uid())
  returning inventory_moves.id into new_id;
  return new_id;
end
$$;

-- Puts a work order's allocated parts back on the shelf, from the location holding the most first.
create function public.inventory_return_work_order(work_order_id uuid, item_id uuid, qty numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_current_client_id();
  s    record;
  i    public.inventory_items;
  have numeric;
  remaining numeric := inventory_return_work_order.qty;
  a    record;
  take numeric;
begin
  s := public.inventory_office_work_order(me, inventory_return_work_order.work_order_id);
  i := public.inventory_own_item(me, inventory_return_work_order.item_id);
  perform 1 from public.inventory_items x where x.id = i.id for update;
  perform public.inventory_check_qty(i, inventory_return_work_order.qty);
  select coalesce(sum(x.qty), 0) into have
  from public.inventory_work_order_allocation(me, inventory_return_work_order.work_order_id, i.id) x;
  if have < inventory_return_work_order.qty then
    raise exception 'Only % of % % on this work order.', public.inventory_qty_words(have), i.part_number,
      case when have = 1 then 'is' else 'are' end using errcode = '23514';
  end if;
  for a in select * from public.inventory_work_order_allocation(me, inventory_return_work_order.work_order_id, i.id) loop
    exit when remaining <= 0;
    take := least(remaining, a.qty);
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, by_user_id)
    values (me, i.id, 'return', take, a.location_id, s.job_id, inventory_return_work_order.work_order_id, auth.uid());
    remaining := remaining - take;
  end loop;
end
$$;

-- Parts used on a work order done online (no tablet), as inventory_use for the job.
create function public.inventory_use_work_order(work_order_id uuid, lines jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me   uuid := public.foundation_current_client_id();
  wo   uuid := inventory_use_work_order.work_order_id;
  s    record;
  line jsonb;
  i    public.inventory_items;
  q    numeric;
  remaining numeric;
  take numeric;
  a    record;
  loc  uuid;
begin
  s := public.inventory_office_work_order(me, wo);
  if jsonb_typeof(inventory_use_work_order.lines) is distinct from 'array' or jsonb_array_length(inventory_use_work_order.lines) = 0 then
    raise exception 'Enter more than 0.' using errcode = '23514';
  end if;
  for line in select * from jsonb_array_elements(inventory_use_work_order.lines) loop
    i := public.inventory_own_item(me, nullif(line->>'item_id', '')::uuid);
    perform 1 from public.inventory_items x where x.id = i.id for update;
    q := (line->>'qty')::numeric;
    perform public.inventory_check_qty(i, q);
    remaining := q;
    for a in select * from public.inventory_work_order_allocation(me, wo, i.id) loop
      exit when remaining <= 0;
      take := least(remaining, a.qty);
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, price_cents, by_user_id)
      values (me, i.id, 'use', take, a.location_id, s.job_id, wo, i.price_cents, auth.uid());
      remaining := remaining - take;
    end loop;
    if remaining > 0 then
      loc := public.inventory_pick_location(me, s.job_id, i.id, nullif(line->>'location_id', '')::uuid);
      perform public.inventory_check_on_hand(me, i, loc, remaining);
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, by_user_id)
      values (me, i.id, 'allocate', remaining, loc, s.job_id, wo, auth.uid());
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, price_cents, by_user_id)
      values (me, i.id, 'use', remaining, loc, s.job_id, wo, i.price_cents, auth.uid());
    end if;
  end loop;
end
$$;

revoke execute on function public.inventory_allocate_work_order(uuid, uuid, numeric, uuid) from public, anon, service_role;
revoke execute on function public.inventory_return_work_order(uuid, uuid, numeric) from public, anon, service_role;
revoke execute on function public.inventory_use_work_order(uuid, jsonb) from public, anon, service_role;
grant execute on function public.inventory_allocate_work_order(uuid, uuid, numeric, uuid) to authenticated;
grant execute on function public.inventory_return_work_order(uuid, uuid, numeric) to authenticated;
grant execute on function public.inventory_use_work_order(uuid, jsonb) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. The tablet per work order: the packet's parts and the check-in hook (jobs calls both)
-- ---------------------------------------------------------------------------------------------

-- The packet's `parts` for one work order (same shape as inventory_packet_parts): its own
-- allocated parts; the shop's list. Only the business's own work order. The caller has checked who.
create function public.inventory_parts_for_packet(client_id uuid, work_order_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'allocated', coalesce((
      select jsonb_agg(jsonb_build_object('item_id', a.item_id, 'part_number', i.part_number, 'name', i.name,
                                          'unit', i.unit, 'qty', a.qty) order by i.part_number)
      from (select m.item_id, sum(case m.kind when 'allocate' then m.qty else -m.qty end) as qty
            from public.inventory_moves m
            where m.client_id = inventory_parts_for_packet.client_id
              and m.work_order_id = inventory_parts_for_packet.work_order_id and not m.needs_review
            group by m.item_id) a
      join public.inventory_items i on i.id = a.item_id
      where a.qty > 0), '[]'::jsonb),
    'list', coalesce((
      select jsonb_agg(jsonb_build_object('item_id', i.id, 'part_number', i.part_number, 'name', i.name,
                                          'unit', i.unit, 'category', i.category, 'barcode', i.barcode)
                       order by i.part_number)
      from public.inventory_items i
      where i.client_id = inventory_parts_for_packet.client_id and not i.archived), '[]'::jsonb))
$$;
revoke execute on function public.inventory_parts_for_packet(uuid, uuid) from public, anon, authenticated, service_role;

-- The work order's job, if it is this business's; null otherwise.
create function public.inventory_work_order_job(client_id uuid, work_order_id uuid)
returns uuid
language sql
stable
set search_path = ''
as $$
  select w.job_id from public.work_order_v1 w
  join public.jobs j on j.id = w.job_id and j.client_id = inventory_work_order_job.client_id
  where w.id = inventory_work_order_job.work_order_id
$$;
revoke execute on function public.inventory_work_order_job(uuid, uuid) from public, anon, authenticated, service_role;

create function public.inventory_packet_work_order_parts(work_order_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  perform public.inventory_require_on();
  if public.inventory_work_order_job(me, inventory_packet_work_order_parts.work_order_id) is null then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  return public.inventory_parts_for_packet(me, inventory_packet_work_order_parts.work_order_id);
end
$$;
revoke execute on function public.inventory_packet_work_order_parts(uuid) from public, anon, authenticated, service_role;

-- The job-level packet: work order 1's parts (today's answer).
create or replace function public.inventory_packet_parts(job_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  perform public.inventory_require_on();
  if not exists (select 1 from public.jobs j where j.id = inventory_packet_parts.job_id and j.client_id = me) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  return public.inventory_parts_for_packet(me, public.inventory_first_work_order(inventory_packet_parts.job_id));
end
$$;
revoke execute on function public.inventory_packet_parts(uuid) from public, anon, authenticated, service_role;

-- The check-in hook for one work order of a job: inventory_apply_checkin's contract and words
-- (see 20261209500000_inventory_phase3.sql), with the work order's allocation in place of the job's.
-- The caller has checked the job and work order are this business's.
create function public.inventory_checkin_work_order(me uuid, checkin_id uuid, job_id uuid, work_order_id uuid,
                                                    lines jsonb, outcome text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  stranger constant text := 'That part isn''t in this business.';
  wo       uuid := inventory_checkin_work_order.work_order_id;
  job      uuid := inventory_checkin_work_order.job_id;
  ci       uuid := inventory_checkin_work_order.checkin_id;
  ls       jsonb := coalesce(inventory_checkin_work_order.lines, '[]'::jsonb);
  line     jsonb;
  i        public.inventory_items;
  q        numeric;
  lid      uuid;
  loc      uuid;
  a        record;
  have     numeric;
  apply    boolean := inventory_checkin_work_order.outcome = 'applied';
  saved    public.inventory_moves;
begin
  -- Every line checked before any is saved.
  for line in select * from jsonb_array_elements(ls) loop
    if nullif(line->>'id', '') is null or nullif(line->>'item_id', '') is null then
      raise exception 'This check-in has no id. Update the app and try again.' using errcode = '22023';
    end if;
    lid := (line->>'id')::uuid;
    select * into saved from public.inventory_moves m where m.id = lid;
    if found and saved.client_id is distinct from me then
      raise exception '%', stranger using errcode = '42501';
    end if;
    select * into i from public.inventory_items x where x.id = (line->>'item_id')::uuid and x.client_id = me;
    if not found then
      raise exception '%', stranger using errcode = '42501';
    end if;
    q := nullif(line->>'qty', '')::numeric;
    if q is null or q <= 0 then
      raise exception 'Enter more than 0.' using errcode = '23514';
    end if;
    if i.unit = 'each' and q <> trunc(q) then
      raise exception '% is counted in whole units.', i.part_number using errcode = '23514';
    end if;
    if public.inventory_job_location(me, job, i.id) is null then
      raise exception 'Add a stock location first.' using errcode = '23514';
    end if;
  end loop;

  for line in select * from jsonb_array_elements(ls) loop
    lid := (line->>'id')::uuid;
    if exists (select 1 from public.inventory_moves m where m.id = lid) then
      continue;  -- exactly once
    end if;
    select * into i from public.inventory_items x where x.id = (line->>'item_id')::uuid and x.client_id = me;
    perform 1 from public.inventory_items x where x.id = i.id for update;
    q := (line->>'qty')::numeric;

    if not apply then
      insert into public.inventory_moves (id, client_id, item_id, kind, qty, location_id, job_id, work_order_id, checkin_id,
                                          price_cents, needs_review, by_user_id)
      values (lid, me, i.id, 'use', q, public.inventory_job_location(me, job, i.id), job, wo, ci, i.price_cents, true, auth.uid());
      continue;
    end if;

    select x.location_id, x.qty into a from public.inventory_work_order_allocation(me, wo, i.id) x limit 1;
    if a.location_id is null then
      loc := public.inventory_job_location(me, job, i.id);
      have := 0;
    else
      loc := a.location_id;
      have := a.qty;
    end if;
    if q > have then
      insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, checkin_id, reason, by_user_id)
      values (me, i.id, 'allocate', q - have, loc, job, wo, ci, 'From check-in', auth.uid());
    end if;
    insert into public.inventory_moves (id, client_id, item_id, kind, qty, location_id, job_id, work_order_id, checkin_id,
                                        price_cents, by_user_id)
    values (lid, me, i.id, 'use', q, loc, job, wo, ci, i.price_cents, auth.uid());
  end loop;

  -- What wasn't used goes back on the shelf (the work order's own).
  if apply then
    insert into public.inventory_moves (client_id, item_id, kind, qty, location_id, job_id, work_order_id, checkin_id, by_user_id)
    select me, r.item_id, 'return', r.qty, r.location_id, job, wo, ci, auth.uid()
    from (select m.item_id, m.location_id, sum(case m.kind when 'allocate' then m.qty else -m.qty end) as qty
          from public.inventory_moves m
          where m.client_id = me and m.work_order_id = wo and not m.needs_review
            and m.kind in ('allocate', 'use', 'return')
          group by m.item_id, m.location_id) r
    where r.qty > 0
    order by r.item_id, r.location_id;
  end if;
end
$$;
revoke execute on function public.inventory_checkin_work_order(uuid, uuid, uuid, uuid, jsonb, text) from public, anon, authenticated, service_role;

-- Bad bodies and the add-on, as inventory_apply_checkin. Returns false when there is nothing to do.
create function public.inventory_checkin_start(lines jsonb, outcome text)
returns boolean
language plpgsql
set search_path = ''
as $$
begin
  if jsonb_typeof(coalesce(lines, '[]'::jsonb)) <> 'array' then
    raise exception 'This check-in has no id. Update the app and try again.' using errcode = '22023';
  end if;
  if outcome is null or outcome not in ('applied', 'needs_review') then
    raise exception 'inventory_apply_checkin: outcome must be applied or needs_review.' using errcode = '22023';
  end if;
  if public.foundation_current_client_id() is null or not public.foundation_module_is_on('inventory') then
    if jsonb_array_length(coalesce(lines, '[]'::jsonb)) = 0 then
      return false;
    end if;
    raise exception 'Parts isn''t turned on for this business.' using errcode = '42501';
  end if;
  return true;
end
$$;
revoke execute on function public.inventory_checkin_start(jsonb, text) from public, anon, authenticated, service_role;

create function public.inventory_apply_work_order_checkin(checkin_id uuid, work_order_id uuid, lines jsonb, outcome text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me  uuid := public.foundation_current_client_id();
  job uuid;
begin
  if not public.inventory_checkin_start(inventory_apply_work_order_checkin.lines, inventory_apply_work_order_checkin.outcome) then
    return;
  end if;
  job := public.inventory_work_order_job(me, inventory_apply_work_order_checkin.work_order_id);
  if job is null then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  perform public.inventory_checkin_work_order(me, inventory_apply_work_order_checkin.checkin_id, job,
    inventory_apply_work_order_checkin.work_order_id, inventory_apply_work_order_checkin.lines,
    inventory_apply_work_order_checkin.outcome);
end
$$;
revoke execute on function public.inventory_apply_work_order_checkin(uuid, uuid, jsonb, text) from public, anon, authenticated, service_role;

-- The job-level hook: work order 1 (today's answer).
create or replace function public.inventory_apply_checkin(checkin_id uuid, job_id uuid, lines jsonb, outcome text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := public.foundation_current_client_id();
begin
  if not public.inventory_checkin_start(inventory_apply_checkin.lines, inventory_apply_checkin.outcome) then
    return;
  end if;
  if not exists (select 1 from public.jobs j where j.id = inventory_apply_checkin.job_id and j.client_id = me) then
    raise exception 'That part isn''t in this business.' using errcode = '42501';
  end if;
  perform public.inventory_checkin_work_order(me, inventory_apply_checkin.checkin_id, inventory_apply_checkin.job_id,
    public.inventory_first_work_order(inventory_apply_checkin.job_id), inventory_apply_checkin.lines,
    inventory_apply_checkin.outcome);
end
$$;
revoke execute on function public.inventory_apply_checkin(uuid, uuid, jsonb, text) from public, anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 6. The views: work_order_id last (same columns before it, same order)
-- ---------------------------------------------------------------------------------------------

create or replace view public.inventory_job_parts_v1 with (security_invoker = false, security_barrier = true) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_prices() as price
  )
  select m.job_id, m.id as move_id, m.kind, m.item_id, i.part_number, i.name, i.unit, m.qty,
         case when m.kind = 'use' and (me.ours or me.price) then m.price_cents end as price_cents,
         i.currency, m.location_id, l.name as location_name, m.checkin_id, m.needs_review, m.at,
         m.work_order_id
  from public.inventory_moves m
  join public.inventory_items i on i.id = m.item_id
  cross join me
  left join public.inventory_locations l on l.id = m.location_id
  where m.job_id is not null and (me.ours or m.client_id = me.client_id);

create or replace view public.inventory_move_v1 with (security_invoker = false, security_barrier = true) as
  with me as (
    select current_user not in ('anon', 'authenticated') as ours, public.foundation_current_client_id() as client_id,
           public.inventory_caller_sees_prices() as price
  )
  select m.id, m.item_id, m.kind, m.qty, m.location_id, m.job_id,
         case when me.ours or me.price then m.price_cents end as price_cents,
         m.reason, m.needs_review, m.by_user_id, m.at,
         m.work_order_id
  from public.inventory_moves m
  cross join me
  where me.ours or m.client_id = me.client_id;

revoke all on public.inventory_job_parts_v1, public.inventory_move_v1 from public, anon, authenticated, service_role;
grant select on public.inventory_job_parts_v1, public.inventory_move_v1 to authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. Version
-- ---------------------------------------------------------------------------------------------

update public.module_versions set version = '0.4.0', updated_at = now() where module = 'inventory';
