-- Click-through pass 3, item 2 (Derek approved 2026-12-19): drafting from another business's job
-- names the job: "That job isn't in this business." (was "That invoice isn't in this business.").
-- money_draft_from_job is the same as in 20261209700000_money_phase3.sql except that one refusal;
-- create or replace keeps its grants. Version 0.3.1.
create or replace function public.money_draft_from_job(job_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me    uuid := public.money_office_client();
  s     public.money_settings;
  j     record;
  inv   public.money_invoices;
  made  uuid;
  pos   integer := 0;
  p     record;
begin
  select * into s from public.money_settings x where x.client_id = me;
  if not public.money_settings_can_draft(s, public.money_tax_registered(me)) then
    raise exception 'Set up your labour rate and taxes first.' using errcode = '23514';
  end if;

  if not exists (select 1 from public.jobs x where x.id = money_draft_from_job.job_id and x.client_id = me) then
    raise exception 'That job isn''t in this business.' using errcode = '42501';
  end if;
  select v.id, v.number, v.customer_id, v.status, v.labour_minutes into j
  from public.jobs_job_v1 v where v.id = money_draft_from_job.job_id;
  if j.status <> 'done' then
    raise exception 'Job % isn''t done yet.', j.number using errcode = '23514';
  end if;

  select * into inv from public.money_invoices i
  where i.job_id = j.id and i.client_id = me and i.status <> 'void';
  if found then
    if inv.status = 'draft' then
      raise exception 'Job % already has a draft invoice.', j.number using errcode = '23505';
    end if;
    raise exception 'Job % already has invoice %.', j.number, inv.number using errcode = '23505';
  end if;

  begin
    insert into public.money_invoices (client_id, job_id, customer_id, created_by)
    values (me, j.id, j.customer_id, auth.uid())
    returning id into made;
  exception when unique_violation then
    -- Two drafts at once for one job: the second is refused, as above.
    raise exception 'Job % already has a draft invoice.', j.number using errcode = '23505';
  end;

  -- The labour line (the seed copies this exactly): "Labour, 3.5 h", qty = minutes / 60 (hours),
  -- unit price = the labour rate per hour.
  if coalesce(j.labour_minutes, 0) > 0 then
    pos := pos + 1;
    insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, position)
    values (me, made, 'labour', 'Labour, ' || trim_scale(round(j.labour_minutes / 60.0, 2)) || ' h',
            j.labour_minutes / 60.0, s.labour_rate_cents_per_h, pos);
  end if;

  if public.foundation_module_is_on('inventory') then
    -- inventory_job_parts_v1 (agreed with inventory 2026-12-09): one row per stock move on the
    -- job; uses that were applied are kind 'use', not needs_review, with the price that day. One
    -- line per part and price.
    for p in
      select ip.part_number, ip.name, sum(ip.qty) as qty_used, ip.price_cents
      from public.inventory_job_parts_v1 ip
      where ip.job_id = j.id and ip.kind = 'use' and not coalesce(ip.needs_review, false)
      group by ip.item_id, ip.part_number, ip.name, ip.price_cents
      having sum(ip.qty) > 0
      order by ip.part_number, ip.price_cents
    loop
      pos := pos + 1;
      insert into public.money_invoice_lines (client_id, invoice_id, kind, description, qty, unit_price_cents, part_number, position)
      values (me, made, 'part', p.name, p.qty_used, p.price_cents, p.part_number, pos);
    end loop;
  end if;

  return made;
end
$$;

update public.module_versions set version = '0.3.1', updated_at = now() where module = 'money';
