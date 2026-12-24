-- jobs, audit D6 (outside audit 2026-12-24; overseer's task 2026-12-24): a permit's cost was
-- readable without see_cost. job_permits.cost_cents sat on the permit row, and the row rule narrows
-- rows, not columns: Tom (tech, see_cost off) on the permit's work order read 18500. Costs are behind
-- see_cost since slice 5.1, so the permit cost moves to its own table, read only with see_cost, the
-- way the vendor cost was (work_order_vendor_costs, 20261221120000_jobs_vendors.sql).
--
-- Changes (add-only):
--   job_permit_costs (client data, audited): permit_id (key; goes with its permit), client_id,
--     cost_cents >= 0. Read: see_cost, and only a permit the caller may read. Changed: 'jobs' and
--     see_cost.
--   job_permits.cost_cents stays (never dropped) and is always empty: a cost written there (the seed,
--     an old screen) is moved to job_permit_costs by a trigger, which asks for see_cost when an app
--     person writes it. Existing costs are moved now.
--   jobs_save_permit (same arguments): with see_cost the cost is set, or removed when empty; without
--     see_cost an empty cost leaves it as it was and a cost given is refused ("You can't see costs.
--     Ask an admin to turn it on for you.", the vendor cost's words).
--   module_versions jobs 0.10.5
-- Money's quoted-vs-actual read job_permits.cost_cents; money is asked to read job_permit_costs
-- (jobs' note 2026-12-24).

create table public.job_permit_costs (
  permit_id   uuid primary key references public.job_permits (id) on delete cascade,
  client_id   uuid not null references public.clients (id),
  cost_cents  integer not null,
  updated_at  timestamptz not null default now(),
  constraint job_permit_costs_cost check (cost_cents >= 0)
);
create index job_permit_costs_client_id_idx on public.job_permit_costs (client_id);

select public.foundation_protect_table('public.job_permit_costs');

-- Restrictive: added to the wall, never in place of it. see_cost, and a permit the caller reads.
create policy jobs_permit_costs_who on public.job_permit_costs as restrictive for select
  to authenticated
  using (public.jobs_caller_sees_cost()
         and exists (select 1 from public.job_permits p where p.id = job_permit_costs.permit_id));

-- Changing a cost: 'jobs' and see_cost (an app person); the permit is this business's; 0 or more.
create function public.jobs_permit_costs_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  p record;
begin
  perform public.jobs_require_changer();
  if current_user in ('anon', 'authenticated') and not public.jobs_caller_sees_cost() then
    raise exception 'You can''t see costs. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  if tg_op = 'UPDATE' and new.permit_id is distinct from old.permit_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  -- Our side reads the permit: a restrictive read rule must never make "not found" a refusal here.
  select x.client_id into p from public.job_permits x where x.id = new.permit_id;
  if not found or p.client_id <> new.client_id then
    raise exception 'This record belongs to another business.' using errcode = '42501';
  end if;
  if new.cost_cents is null or new.cost_cents < 0 then
    raise exception 'The cost can''t be less than 0.' using errcode = '23514';
  end if;
  new.updated_at := now();
  return new;
end
$$;
revoke execute on function public.jobs_permit_costs_rules() from public, anon, authenticated, service_role;

create trigger jobs_rules
  before insert or update or delete on public.job_permit_costs
  for each row execute function public.jobs_permit_costs_rules();
create trigger foundation_audit
  after insert or update or delete on public.job_permit_costs
  for each row execute function public.foundation_audit();

-- A cost written on the permit row goes to job_permit_costs, and the row keeps none. Before the
-- row is written: an app person without see_cost is refused (as the cost table would); 0 or more.
create function public.jobs_permit_cost_off_row()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.cost_cents is not null then
    if current_user in ('anon', 'authenticated') and not public.jobs_caller_sees_cost() then
      raise exception 'You can''t see costs. Ask an admin to turn it on for you.' using errcode = '42501';
    end if;
    if new.cost_cents < 0 then
      raise exception 'The cost can''t be less than 0.' using errcode = '23514';
    end if;
  end if;
  return new;
end
$$;
revoke execute on function public.jobs_permit_cost_off_row() from public, anon, authenticated, service_role;

-- After the row is written (so the key exists): move the cost, then empty the column. Runs as the
-- caller: the cost table's own rules check them again.
create function public.jobs_permit_cost_move()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.cost_cents is not null then
    insert into public.job_permit_costs (permit_id, client_id, cost_cents)
    values (new.id, new.client_id, new.cost_cents)
    on conflict on constraint job_permit_costs_pkey do update set cost_cents = excluded.cost_cents;
    update public.job_permits x set cost_cents = null where x.id = new.id;
  end if;
  return null;
end
$$;
revoke execute on function public.jobs_permit_cost_move() from public, anon, authenticated, service_role;

create trigger jobs_permit_cost_off_row
  before insert or update of cost_cents on public.job_permits
  for each row execute function public.jobs_permit_cost_off_row();
create trigger jobs_permit_cost_move
  after insert or update of cost_cents on public.job_permits
  for each row when (new.cost_cents is not null) execute function public.jobs_permit_cost_move();

-- Existing costs (the seed's, anything saved since 5.4) move now.
insert into public.job_permit_costs (permit_id, client_id, cost_cents)
  select p.id, p.client_id, p.cost_cents from public.job_permits p where p.cost_cents is not null;
update public.job_permits set cost_cents = null where cost_cents is not null;

-- The Permits tab's "Save" (same arguments as 5.4). The cost: with see_cost, set (or removed when
-- empty); without, an empty cost leaves it as it was and a cost given is refused. All or nothing.
create or replace function public.jobs_save_permit(permit_id uuid, job_id uuid, kind text, issued_by text, number text,
                                                   cost_cents integer, status text, valid_from date, valid_to date,
                                                   notes text, work_order_ids uuid[])
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  saved  uuid := jobs_save_permit.permit_id;
  wanted uuid[] := array(select distinct k from unnest(coalesce(jobs_save_permit.work_order_ids, '{}')) k where k is not null);
  sees   boolean := public.jobs_caller_sees_cost();
begin
  perform public.jobs_require_changer();
  if jobs_save_permit.cost_cents is not null and not sees then
    raise exception 'You can''t see costs. Ask an admin to turn it on for you.' using errcode = '42501';
  end if;
  if jobs_save_permit.cost_cents is not null and jobs_save_permit.cost_cents < 0 then
    raise exception 'The cost can''t be less than 0.' using errcode = '23514';
  end if;
  if saved is null then
    insert into public.job_permits (job_id, kind, issued_by, number, status, valid_from, valid_to, notes)
    values (jobs_save_permit.job_id, jobs_save_permit.kind, jobs_save_permit.issued_by, jobs_save_permit.number,
            coalesce(jobs_save_permit.status, 'needed'), jobs_save_permit.valid_from,
            jobs_save_permit.valid_to, jobs_save_permit.notes)
    returning id into saved;
  else
    update public.job_permits x
    set kind = jobs_save_permit.kind, issued_by = jobs_save_permit.issued_by, number = jobs_save_permit.number,
        status = jobs_save_permit.status,
        valid_from = jobs_save_permit.valid_from, valid_to = jobs_save_permit.valid_to, notes = jobs_save_permit.notes
    where x.id = saved;
    if not found then
      raise exception 'This record belongs to another business.' using errcode = '42501';
    end if;
  end if;
  if sees then
    if jobs_save_permit.cost_cents is null then
      delete from public.job_permit_costs c where c.permit_id = saved;
    else
      insert into public.job_permit_costs (permit_id, client_id, cost_cents)
      select saved, x.client_id, jobs_save_permit.cost_cents from public.job_permits x where x.id = saved
      on conflict on constraint job_permit_costs_pkey do update set cost_cents = excluded.cost_cents;
    end if;
  end if;
  if jobs_save_permit.work_order_ids is not null then
    delete from public.job_permit_work_orders x where x.permit_id = saved and not (x.work_order_id = any (wanted));
    insert into public.job_permit_work_orders (permit_id, work_order_id)
    select saved, k from unnest(wanted) k
    where not exists (select 1 from public.job_permit_work_orders x where x.permit_id = saved and x.work_order_id = k);
  end if;
  return saved;
end
$$;

insert into public.module_versions (module, version) values ('jobs', '0.10.5')
  on conflict (module) do update set version = excluded.version, updated_at = now();
